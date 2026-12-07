import BrowserCore
import Foundation
import Observation

/// An action the person can start from any app on this Mac.
///
/// To add one, such as Quick Add, add a case here with its words, and give ``AnywhereShortcuts/perform`` its action.
/// The pane, the storage and the registration need nothing else.
public enum AnywhereShortcut: String, CaseIterable, Hashable, Sendable, Identifiable {
    case showApp = "anywhere.show-app"
    case searchItems = "anywhere.search-items"

    public var id: String { rawValue }

    /// The row's name in the Shortcuts pane.
    public var title: String {
        switch self {
        case .showApp: Words.anywhereShowApp
        case .searchItems: Words.anywhereSearchItems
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

    @ObservationIgnored private let registrar: any HotKeyRegistering
    @ObservationIgnored private let defaults: UserDefaults

    public init(registrar: any HotKeyRegistering, defaults: UserDefaults = .standard) {
        self.registrar = registrar
        self.defaults = defaults
        chosen = Self.load(from: defaults)
    }

    /// The shortcut the Mac holds for an action now, or `nil` when it has none.
    public func shortcut(for action: AnywhereShortcut) -> CommandShortcut? {
        active[action]?.shortcut
    }

    /// Whether any action has a shortcut or a choice the Mac refused.
    public var hasChanges: Bool { !chosen.isEmpty || !active.isEmpty }

    /// The action that holds `shortcut` now.
    func holder(of shortcut: CommandShortcut, excluding action: AnywhereShortcut? = nil) -> AnywhereShortcut? {
        AnywhereShortcut.allCases.first { $0 != action && active[$0]?.shortcut == shortcut }
    }

    /// Asks the Mac for each stored choice, once, when the app starts.
    ///
    /// A choice another app holds now stays stored, and the pane says so.
    public func activate() {
        for action in AnywhereShortcut.allCases {
            guard active[action] == nil, let shortcut = chosen[action] else { continue }
            register(shortcut, for: action, keepingRefused: true)
        }
    }

    /// Gives an action this shortcut, or none when `shortcut` is `nil`, and says why the Mac refused it.
    ///
    /// It does not look at other commands or actions: ask ``ShortcutStore/verdict(of:for:)`` first. A refused shortcut
    /// leaves the action with none.
    @discardableResult
    public func set(_ shortcut: CommandShortcut?, for action: AnywhereShortcut) -> HotKeyRefusal? {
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
