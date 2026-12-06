import Foundation
import Observation

/// How the app looks: the system's, or always light or dark.
public enum AppTheme: String, Hashable, Sendable, CaseIterable {
    case system
    case light
    case dark
}

/// How much disk the copy may use for the files of items.
public enum FileCacheLimit: Hashable, Sendable {
    case unlimited
    case gigabytes(Int)

    /// The sizes the settings window offers.
    public static let choices: [FileCacheLimit] = [.gigabytes(1), .gigabytes(5), .gigabytes(20), .unlimited]

    /// The limit in bytes, or `nil` for no limit.
    public var bytes: Int64? {
        switch self {
        case .unlimited: nil
        case .gigabytes(let count): Int64(count) * 1_000_000_000
        }
    }

    fileprivate var stored: Int { if case .gigabytes(let count) = self { count } else { 0 } }

    fileprivate init(stored: Int) {
        self = stored > 0 ? .gigabytes(stored) : .unlimited
    }
}

/// The app's own settings, kept in `UserDefaults`.
///
/// The shell reads them and the settings window writes them.  A setting about a Marfa belongs to that Marfa and is not
/// here.
@MainActor
@Observable
public final class AppPreferences {
    /// The key each setting is stored under.
    public enum Key {
        public static let theme = "preferences.theme"
        public static let itemOpening = "preferences.itemOpening"
        public static let fileCacheLimit = "preferences.fileCacheLimit"
        public static let showFormattingBar = "preferences.showFormattingBar"
    }

    public static let defaultTheme = AppTheme.system
    public static let defaultItemOpening = ItemOpening.fullPane
    public static let defaultFileCacheLimit = FileCacheLimit.gigabytes(5)
    public static let defaultShowFormattingBar = true

    @ObservationIgnored private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        theme = defaults.string(forKey: Key.theme).flatMap(AppTheme.init(rawValue:)) ?? Self.defaultTheme
        itemOpening =
            defaults.string(forKey: Key.itemOpening).flatMap(ItemOpening.init(rawValue:)) ?? Self.defaultItemOpening
        fileCacheLimit =
            defaults.object(forKey: Key.fileCacheLimit) is Int
            ? FileCacheLimit(stored: defaults.integer(forKey: Key.fileCacheLimit)) : Self.defaultFileCacheLimit
        showsFormattingBar =
            defaults.object(forKey: Key.showFormattingBar) as? Bool ?? Self.defaultShowFormattingBar
    }

    public var theme: AppTheme {
        didSet { defaults.set(theme.rawValue, forKey: Key.theme) }
    }

    /// How an item opens from a list.
    public var itemOpening: ItemOpening {
        didSet { defaults.set(itemOpening.rawValue, forKey: Key.itemOpening) }
    }

    public var fileCacheLimit: FileCacheLimit {
        didSet { defaults.set(fileCacheLimit.stored, forKey: Key.fileCacheLimit) }
    }

    /// Whether the editor shows its formatting bar under the text of an item.
    public var showsFormattingBar: Bool {
        didSet { defaults.set(showsFormattingBar, forKey: Key.showFormattingBar) }
    }
}
