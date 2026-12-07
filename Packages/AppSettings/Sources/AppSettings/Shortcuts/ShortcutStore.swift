import BrowserCore
import Foundation
import Observation

/// The shortcut each command has on this Mac: the person's own choice where there is one, else the command's default.
///
/// The choices stay on this Mac, in `UserDefaults`. `overrides` has the shape the menus read: an entry with a shortcut
/// is the person's choice, an entry of `nil` is a command the person gave no shortcut, and a command with no entry has
/// its default. Every change is seen at once, so the menus follow it.
@MainActor
@Observable
public final class ShortcutStore {
    /// What a shortcut would do if it were given to a command.
    public enum Verdict: Equatable {
        /// Nothing else holds it.
        case free
        /// The Mac keeps it for itself, so no command may take it.
        case reserved(purpose: String)
        /// Another command or an action that works in any app holds it now.
        case taken(by: Slot)
    }

    /// Something that can have a shortcut: a command of the menus, or an action that works in any app.
    public enum Slot: Hashable, Sendable {
        case command(BrowserCommand)
        case anywhere(AnywhereShortcut)

        public var id: String {
            switch self {
            case .command(let command): command.id
            case .anywhere(let action): action.id
            }
        }

        public var title: String {
            switch self {
            case .command(let command): command.title
            case .anywhere(let action): action.title
            }
        }
    }

    /// The key the choices are stored under.
    public static let storageKey = "shortcuts.overrides"

    /// Every command of the app.
    public let catalog: CommandCatalog
    /// The person's own choices.
    public private(set) var overrides: [String: CommandShortcut?]

    /// The actions that work in any app.
    public let anywhere: AnywhereShortcuts

    @ObservationIgnored private let defaults: UserDefaults

    public init(
        catalog: CommandCatalog, defaults: UserDefaults = .standard,
        registrar: any HotKeyRegistering = CarbonHotKeys()
    ) {
        self.catalog = catalog
        self.defaults = defaults
        anywhere = AnywhereShortcuts(registrar: registrar, defaults: defaults)
        overrides = Self.load(from: defaults)
    }

    /// The commands the Shortcuts pane offers, which are the catalog's less the ones the system binds itself and the
    /// ones nothing backs yet.
    public var commands: [BrowserCommand] {
        catalog.commands.filter {
            !ShortcutRules.fixedCommandIDs.contains($0.id) && !ShortcutRules.unbackedCommandIDs.contains($0.id)
        }
    }

    /// The offered commands under the menu each belongs in, in the order the menu bar has them.
    public var sections: [MenuSection] {
        Self.menuOrder.compactMap { menu in
            let inMenu = commands.filter { $0.menu == menu }
            return inMenu.isEmpty ? nil : MenuSection(menu: menu, commands: inMenu)
        }
    }

    /// The menus' sections with only the commands whose name or keys hold `query`, as the search field filters.
    ///
    /// An empty query keeps every command.
    public func sections(matching query: String) -> [MenuSection] {
        sections.compactMap { section in
            let kept = section.commands.filter { matches(query, title: $0.title, shortcut: shortcut(for: $0)) }
            return kept.isEmpty ? nil : MenuSection(menu: section.menu, commands: kept)
        }
    }

    /// The actions that work in any app whose name or keys hold `query`.
    public func actions(matching query: String) -> [AnywhereShortcut] {
        AnywhereShortcut.allCases.filter {
            matches(query, title: $0.title, shortcut: anywhere.shortcut(for: $0))
        }
    }

    private func matches(_ query: String, title: String, shortcut: CommandShortcut?) -> Bool {
        let wanted = query.filter { !$0.isWhitespace }
        guard !wanted.isEmpty else { return true }
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        let name = title.filter { !$0.isWhitespace }
        if name.range(of: wanted, options: options) != nil { return true }
        guard let shortcut else { return false }
        return ShortcutRules.display(shortcut).range(of: wanted, options: options) != nil
    }

    /// The commands of one menu.
    public struct MenuSection: Equatable, Identifiable {
        public let menu: MenuName
        public let commands: [BrowserCommand]
        public var id: String { menu.rawValue }

        /// The menu's name as the menu bar shows it.
        public var title: String { Words.menuTitle(menu) }
    }

    private static let menuOrder: [MenuName] = [.file, .edit, .view, .go, .window, .none]

    /// The shortcut a command has now.
    public func shortcut(for command: BrowserCommand) -> CommandShortcut? {
        if let chosen = overrides[command.id] { return chosen }
        return command.defaultShortcut
    }

    /// Whether the person has changed this command's shortcut from its default.
    public func isChanged(_ command: BrowserCommand) -> Bool {
        overrides[command.id] != nil
    }

    /// Whether any command's shortcut differs from its default.
    public var hasChanges: Bool { !overrides.isEmpty || anywhere.hasChanges }

    /// The shortcut a slot has now.
    public func shortcut(for slot: Slot) -> CommandShortcut? {
        switch slot {
        case .command(let command): shortcut(for: command)
        case .anywhere(let action): anywhere.shortcut(for: action)
        }
    }

    /// What giving `shortcut` to `command` would do.
    public func verdict(of shortcut: CommandShortcut, for command: BrowserCommand) -> Verdict {
        verdict(of: shortcut, for: .command(command))
    }

    /// What giving `shortcut` to `slot` would do.
    ///
    /// An action that works in any app takes the key from the menus even in this app, so it counts against commands
    /// as a command counts against it.
    public func verdict(of shortcut: CommandShortcut, for slot: Slot) -> Verdict {
        if let reserved = ReservedShortcut.holding(shortcut) { return .reserved(purpose: reserved.purpose) }
        if let holder = catalog.commands.first(where: {
            Slot.command($0) != slot && self.shortcut(for: $0) == shortcut
        }) {
            return .taken(by: .command(holder))
        }
        var own: AnywhereShortcut?
        if case .anywhere(let action) = slot { own = action }
        if let holder = anywhere.holder(of: shortcut, excluding: own) { return .taken(by: .anywhere(holder)) }
        return .free
    }

    /// Gives `command` this shortcut, or none when `shortcut` is `nil`.
    ///
    /// It does not look at other commands: ask ``verdict(of:for:)`` first. A shortcut that is the command's default is
    /// kept as no choice at all, so a later default of the app's own reaches the person.
    public func set(_ shortcut: CommandShortcut?, for command: BrowserCommand) {
        if shortcut == command.defaultShortcut {
            overrides[command.id] = nil
        } else {
            overrides[command.id] = .some(shortcut)
        }
        save()
        anywhere.retryChoices()
    }

    /// Gives `shortcut` to `command` and takes it from the command that holds it, which is left with none.
    public func replace(_ shortcut: CommandShortcut, on command: BrowserCommand, takingFrom holder: BrowserCommand) {
        set(nil, for: holder)
        set(shortcut, for: command)
    }

    /// Gives `shortcut` to a slot and takes it from the slot that holds it, which is left with none.
    ///
    /// When the Mac refuses it for an action that works in any app, the holder gets its shortcut back.
    @discardableResult
    func replace(_ shortcut: CommandShortcut, on slot: Slot, takingFrom holder: Slot) -> HotKeyRefusal? {
        let before = choice(of: holder)
        assign(nil, to: holder)
        let refusal = assign(shortcut, to: slot)
        if refusal != nil { restore(before, to: holder) }
        return refusal
    }

    /// What a slot's holder had chosen, even when the Mac did not accept it at launch.
    private func choice(of slot: Slot) -> CommandShortcut? {
        switch slot {
        case .command(let command): shortcut(for: command)
        case .anywhere(let action): anywhere.choice(for: action)
        }
    }

    /// Gives a slot back what it had, keeping an action's choice that the Mac refuses.
    private func restore(_ shortcut: CommandShortcut?, to slot: Slot) {
        switch slot {
        case .command(let command): set(shortcut, for: command)
        case .anywhere(let action): anywhere.restore(shortcut, for: action)
        }
    }

    /// Gives a slot this shortcut, or none, and says why the Mac refused it for an action that works in any app.
    @discardableResult
    func assign(_ shortcut: CommandShortcut?, to slot: Slot) -> HotKeyRefusal? {
        switch slot {
        case .command(let command):
            set(shortcut, for: command)
            return nil
        case .anywhere(let action):
            return anywhere.set(shortcut, for: action)
        }
    }

    /// Asks the Mac for the shortcuts of the actions that work in any app, once, when the app starts.
    ///
    /// An action whose choice a command now holds is left out and says so in its row.
    public func activateAnywhere() {
        anywhere.activate { [weak self] shortcut in
            guard let self else { return false }
            return catalog.commands.contains { self.shortcut(for: $0) == shortcut }
        }
    }

    /// Gives every command its default shortcut back, and every action that works in any app none.
    public func restoreDefaults() {
        overrides = [:]
        save()
        anywhere.restoreDefaults()
    }

    // MARK: Storage

    private static func load(from defaults: UserDefaults) -> [String: CommandShortcut?] {
        guard let data = defaults.data(forKey: storageKey),
            let stored = try? JSONDecoder().decode([String: StoredShortcut].self, from: data)
        else { return [:] }
        var loaded: [String: CommandShortcut?] = [:]
        for (id, entry) in stored {
            if entry.key == nil {
                loaded[id] = .some(nil)
            } else if let shortcut = entry.shortcut {
                loaded[id] = .some(shortcut)
            }
        }
        return loaded
    }

    private func save() {
        let stored = overrides.mapValues { StoredShortcut($0) }
        guard let data = try? JSONEncoder().encode(stored) else { return }
        defaults.set(data, forKey: Self.storageKey)
    }
}
