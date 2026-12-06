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
        /// Another command holds it now.
        case taken(by: BrowserCommand)
    }

    /// The key the choices are stored under.
    public static let storageKey = "shortcuts.overrides"

    /// Every command of the app.
    public let catalog: CommandCatalog
    /// The person's own choices.
    public private(set) var overrides: [String: CommandShortcut?]

    @ObservationIgnored private let defaults: UserDefaults

    public init(catalog: CommandCatalog, defaults: UserDefaults = .standard) {
        self.catalog = catalog
        self.defaults = defaults
        overrides = Self.load(from: defaults)
    }

    /// The commands the Shortcuts pane offers, which are the catalog's less the ones the system binds itself.
    public var commands: [BrowserCommand] {
        catalog.commands.filter { !ShortcutRules.fixedCommandIDs.contains($0.id) }
    }

    /// The offered commands under the menu each belongs in, in the order the menu bar has them.
    public var sections: [MenuSection] {
        Self.menuOrder.compactMap { menu in
            let inMenu = commands.filter { $0.menu == menu }
            return inMenu.isEmpty ? nil : MenuSection(menu: menu, commands: inMenu)
        }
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
    public var hasChanges: Bool { !overrides.isEmpty }

    /// What giving `shortcut` to `command` would do.
    public func verdict(of shortcut: CommandShortcut, for command: BrowserCommand) -> Verdict {
        if let reserved = ReservedShortcut.holding(shortcut) { return .reserved(purpose: reserved.purpose) }
        if let holder = catalog.commands.first(where: { $0.id != command.id && self.shortcut(for: $0) == shortcut }) {
            return .taken(by: holder)
        }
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
    }

    /// Gives `shortcut` to `command` and takes it from the command that holds it, which is left with none.
    public func replace(_ shortcut: CommandShortcut, on command: BrowserCommand, takingFrom holder: BrowserCommand) {
        set(nil, for: holder)
        set(shortcut, for: command)
    }

    /// Gives `command` its default shortcut back.
    public func restoreDefault(for command: BrowserCommand) {
        overrides[command.id] = nil
        save()
    }

    /// Gives every command its default shortcut back.
    public func restoreDefaults() {
        overrides = [:]
        save()
    }

    // MARK: Storage

    private struct Stored: Codable {
        var key: String?
        var modifiers: Int
    }

    private static func load(from defaults: UserDefaults) -> [String: CommandShortcut?] {
        guard let data = defaults.data(forKey: storageKey),
            let stored = try? JSONDecoder().decode([String: Stored].self, from: data)
        else { return [:] }
        var loaded: [String: CommandShortcut?] = [:]
        for (id, entry) in stored {
            guard let key = entry.key else {
                loaded[id] = .some(nil)
                continue
            }
            guard key.count == 1, let character = key.first else { continue }
            loaded[id] = .some(CommandShortcut(character, CommandModifiers(rawValue: entry.modifiers)))
        }
        return loaded
    }

    private func save() {
        let stored = overrides.mapValues { shortcut in
            Stored(key: shortcut.map { String($0.key) }, modifiers: shortcut?.modifiers.rawValue ?? 0)
        }
        guard let data = try? JSONEncoder().encode(stored) else { return }
        defaults.set(data, forKey: Self.storageKey)
    }
}
