import BrowserCore
import Foundation
import Observation

/// An action the person can start from any app on this Mac.
///
/// To add one, add a case here with its words, and give ``AnywhereShortcuts/perform`` its action. The pane, the storage
/// and the registration need nothing else.
public enum AnywhereShortcut: String, CaseIterable, Hashable, Sendable, Identifiable {
    case showApp = "anywhere.show-app"
    case searchItems = "anywhere.search-items"
    case quickAdd = "anywhere.quick-add"

    public var id: String { rawValue }

    /// The row's name in the Shortcuts pane.
    public var title: String {
        switch self {
        case .showApp: Words.anywhereShowApp
        case .searchItems: Words.anywhereSearchItems
        case .quickAdd: Words.anywhereQuickAdd
        }
    }
}

/// Why the Mac could not give a shortcut to an action that works in any app.
public enum HotKeyRefusal: Error, Equatable, Sendable {
    /// Another app holds the shortcut.
    case heldByAnotherApp
    /// The Mac keeps the shortcut for one of its own commands.
    case keptByTheMac
    /// The shortcut cannot be registered, for instance because no key on the keyboard types it.
    case unavailable
    /// A command of the menus holds the shortcut, which the app found when it started.
    case heldByACommand
}

/// A registered shortcut, for taking it back.
public struct HotKeyToken: Hashable, Sendable {
    let value: UInt32

    public init(_ value: UInt32) {
        self.value = value
    }
}

/// Registers shortcuts that work in any app, which is the one place the app asks the Mac for them.
///
/// ``CarbonHotKeys`` does it for the app. A test gives its own, so it never registers a real key.
@MainActor
public protocol HotKeyRegistering: AnyObject {
    /// Asks the Mac for `shortcut`, and calls `handler` on each press.
    func register(_ shortcut: CommandShortcut, handler: @escaping @MainActor () -> Void) throws(HotKeyRefusal)
        -> HotKeyToken

    /// Gives `token`'s shortcut back to the Mac.
    func unregister(_ token: HotKeyToken)

    /// Throws what the Mac would refuse of `shortcut` whatever another app holds: a key no key types, or one the Mac keeps
    /// for itself. It registers nothing.
    func check(_ shortcut: CommandShortcut) throws(HotKeyRefusal)

    /// Gives every registered shortcut back to the Mac for now, so a press reaches the app in front, until ``resume()``.
    func suspend()

    /// Asks the Mac again for what ``suspend()`` gave back, and answers why the Mac no longer gives a token's shortcut,
    /// for instance because another app took it meanwhile.
    func resume() -> [HotKeyToken: HotKeyRefusal]

    /// Called once the registrar has asked the Mac again for each shortcut after the keyboard layout changed, with why
    /// the Mac no longer gives a token's shortcut, such as a character the new layout does not type. It is called with
    /// no shortcut held too, from the first registration asked for, and never while suspended.
    var layoutChanged: (@MainActor ([HotKeyToken: HotKeyRefusal]) -> Void)? { get set }
}

/// The shortcuts that work in any app while Marfa Browser is open: each one is off until the person sets it.
///
/// The choices stay on this Mac, in `UserDefaults`. A choice the Mac refuses is not kept as a shortcut but is not
/// forgotten either when the refusal was at launch: another app may have let it go by the next one.
@MainActor
@Observable
public final class AnywhereShortcuts {
    /// The key the choices are stored under.
    public static let storageKey = "shortcuts.anywhere"

    /// What each action does, set by the app that composes everything.
    @ObservationIgnored public var perform: @MainActor (AnywhereShortcut) -> Void = { _ in }

    /// The shortcuts the Mac has accepted.
    private var active: [AnywhereShortcut: (shortcut: CommandShortcut, token: HotKeyToken)] = [:]
    /// Why the Mac refused an action's shortcut, until the person sets another.
    public private(set) var refusals: [AnywhereShortcut: HotKeyRefusal] = [:]
    /// What the person chose, whether or not the Mac accepted it yet.
    private var chosen: [AnywhereShortcut: CommandShortcut]
    private var isSuspended = false
    /// Whether a command of the menus holds a shortcut, set when the app starts; `nil` until then.
    @ObservationIgnored private var heldByCommand: ((CommandShortcut) -> Bool)?

    @ObservationIgnored private let registrar: any HotKeyRegistering
    @ObservationIgnored private let defaults: UserDefaults

    public init(registrar: any HotKeyRegistering, defaults: UserDefaults = .standard) {
        self.registrar = registrar
        self.defaults = defaults
        chosen = Self.load(from: defaults)
        registrar.layoutChanged = { [weak self] lost in self?.layoutChanged(lost) }
    }

    /// The shortcut the Mac holds for an action now, or `nil` when it has none.
    public func shortcut(for action: AnywhereShortcut) -> CommandShortcut? {
        active[action]?.shortcut
    }

    /// Whether any action has a shortcut or a choice the Mac refused.
    public var hasChanges: Bool { !chosen.isEmpty || !active.isEmpty }

    /// The action that holds `shortcut` now, or whose choice the Mac refused when the app started: the choice is still
    /// the person's, so no other action or command may take it.
    func holder(of shortcut: CommandShortcut, excluding action: AnywhereShortcut? = nil) -> AnywhereShortcut? {
        AnywhereShortcut.allCases.first { $0 != action && chosen[$0] == shortcut }
    }

    /// Asks the Mac for each stored choice when the app starts.
    ///
    /// A choice another app holds now stays stored, and the pane says so. So does one a command of the menus holds,
    /// which `heldByCommand` answers: it is not registered, so a press would act twice. ``retryChoices()`` asks again.
    public func activate(heldByCommand: @escaping (CommandShortcut) -> Bool = { _ in false }) {
        self.heldByCommand = heldByCommand
        retryChoices()
    }

    /// Asks the Mac again for each stored choice it does not hold, such as one lost on ``resume()`` or skipped because
    /// a command held it, and clears a refusal that no longer stands.
    ///
    /// It waits for ``resume()`` while a field records, and for ``activate(heldByCommand:)`` before the app starts.
    public func retryChoices(excluding skipped: Set<AnywhereShortcut> = []) {
        guard let heldByCommand, !isSuspended else { return }
        for action in AnywhereShortcut.allCases {
            guard active[action] == nil, !skipped.contains(action), let shortcut = chosen[action] else { continue }
            if heldByCommand(shortcut) {
                refusals[action] = .heldByACommand
                continue
            }
            register(shortcut, for: action, keepingRefused: true)
        }
    }

    /// Takes every shortcut back from the Mac for now, so a field that records can see the keys.
    ///
    /// The Mac would otherwise act on a press of one of these shortcuts before any field read it.
    public func suspend() {
        guard !isSuspended else { return }
        isSuspended = true
        registrar.suspend()
    }

    /// Asks the Mac for the shortcuts ``suspend()`` took back.
    ///
    /// One the Mac no longer gives stays chosen and shows the same line as one refused at launch, and the next resume
    /// or a change to a command's shortcut asks for it again.
    public func resume() {
        guard isSuspended else { return }
        isSuspended = false
        retryChoices(excluding: lose(registrar.resume()))
    }

    /// The keyboard layout changed, and the registrar asked the Mac again for each shortcut by the key that types it
    /// now: one the new layout cannot type shows the line of a shortcut refused at launch, and a choice no key typed
    /// before is asked for again.
    private func layoutChanged(_ refused: [HotKeyToken: HotKeyRefusal]) {
        retryChoices(excluding: lose(refused))
    }

    /// Takes each token the Mac no longer gives off the actions that held it, keeping the choice and why, and answers
    /// which actions lost one.
    private func lose(_ refused: [HotKeyToken: HotKeyRefusal]) -> Set<AnywhereShortcut> {
        var lost: Set<AnywhereShortcut> = []
        for (token, refusal) in refused {
            guard let action = active.first(where: { $0.value.token == token })?.key else { continue }
            active[action] = nil
            refusals[action] = refusal
            lost.insert(action)
        }
        return lost
    }

    /// What the person chose for an action, whether or not the Mac holds it now.
    func choice(for action: AnywhereShortcut) -> CommandShortcut? { chosen[action] }

    /// Gives an action back a choice it had, for the same reason a launch does: when the Mac refuses it now, the choice
    /// stays and the pane says why.
    func restore(_ shortcut: CommandShortcut?, for action: AnywhereShortcut) {
        guard let shortcut else {
            set(nil, for: action)
            return
        }
        release(action)
        refusals[action] = nil
        chosen[action] = shortcut
        save()
        register(shortcut, for: action, keepingRefused: true)
    }

    /// Gives an action this shortcut, or none when `shortcut` is `nil`, and says why the Mac refused it.
    ///
    /// It does not look at other commands or actions: ask ``ShortcutStore/verdict(of:for:)`` first. A shortcut the Mac
    /// keeps or no key types leaves the action as it was. One another app holds leaves the action with none.
    @discardableResult
    public func set(_ shortcut: CommandShortcut?, for action: AnywhereShortcut) -> HotKeyRefusal? {
        if let shortcut {
            do { try registrar.check(shortcut) } catch { return error }
        }
        release(action)
        refusals[action] = nil
        guard let shortcut else {
            chosen[action] = nil
            save()
            return nil
        }
        return register(shortcut, for: action, keepingRefused: false)
    }

    /// Takes every shortcut back from the Mac and forgets each choice.
    public func restoreDefaults() {
        for action in AnywhereShortcut.allCases { release(action) }
        chosen = [:]
        refusals = [:]
        save()
    }

    @discardableResult
    private func register(
        _ shortcut: CommandShortcut, for action: AnywhereShortcut, keepingRefused: Bool
    ) -> HotKeyRefusal? {
        do {
            let token = try registrar.register(shortcut) { [weak self] in self?.perform(action) }
            active[action] = (shortcut, token)
            chosen[action] = shortcut
            refusals[action] = nil
            save()
            return nil
        } catch {
            refusals[action] = error
            if !keepingRefused {
                chosen[action] = nil
                save()
            }
            return error
        }
    }

    private func release(_ action: AnywhereShortcut) {
        guard let held = active.removeValue(forKey: action) else { return }
        registrar.unregister(held.token)
    }

    // MARK: Storage

    private static func load(from defaults: UserDefaults) -> [AnywhereShortcut: CommandShortcut] {
        guard let data = defaults.data(forKey: storageKey),
            let stored = try? JSONDecoder().decode([String: StoredShortcut].self, from: data)
        else { return [:] }
        var loaded: [AnywhereShortcut: CommandShortcut] = [:]
        for (id, entry) in stored {
            guard let action = AnywhereShortcut(rawValue: id), let shortcut = entry.shortcut else { continue }
            loaded[action] = shortcut
        }
        return loaded
    }

    private func save() {
        let stored = Dictionary(uniqueKeysWithValues: chosen.map { ($0.key.rawValue, StoredShortcut($0.value)) })
        guard let data = try? JSONEncoder().encode(stored) else { return }
        defaults.set(data, forKey: Self.storageKey)
    }
}

/// A shortcut as it is kept in `UserDefaults`.
struct StoredShortcut: Codable {
    var key: String?
    var modifiers: Int

    init(_ shortcut: CommandShortcut?) {
        key = shortcut.map { String($0.key) }
        modifiers = shortcut?.modifiers.rawValue ?? 0
    }

    /// The shortcut, or `nil` for none or for a key that is not one character.
    var shortcut: CommandShortcut? {
        guard let key, key.count == 1, let character = key.first else { return nil }
        return CommandShortcut(character, CommandModifiers(rawValue: modifiers))
    }
}
