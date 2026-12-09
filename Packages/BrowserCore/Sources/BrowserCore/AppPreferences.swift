import Foundation
import Observation

/// How the app looks: the system's, or always light or dark.
public enum AppTheme: String, Hashable, Sendable, CaseIterable {
    case system
    case light
    case dark
}

/// How much disk the copy may use for the files of items opened from the Marfa.
public enum FileCacheLimit: Hashable, Sendable {
    /// As much as the copy judges right for the volume it is on.
    case automatic
    case unlimited
    case gigabytes(Int)

    /// The sizes the settings window offers.
    public static let choices: [FileCacheLimit] = [
        .automatic, .gigabytes(1), .gigabytes(5), .gigabytes(20), .unlimited,
    ]

    fileprivate var stored: Int {
        switch self {
        case .automatic: -1
        case .unlimited: 0
        case .gigabytes(let count): count
        }
    }

    fileprivate init(stored: Int) {
        self =
            switch stored {
            case ..<0: .automatic
            case 0: .unlimited
            default: .gigabytes(stored)
            }
    }
}

/// Where a new main window opens.
public enum StartingPlace: String, Hashable, Sendable, CaseIterable {
    /// The start page.
    case home
    /// The last place a main window showed.
    case whereYouLeftOff
    /// Every item.
    case items

    /// The place a new window opens on.
    ///
    /// - Parameter lastPlace: The last place a main window showed, or `nil` when none has been stored yet, which opens
    ///   on Home.
    public func place(lastPlace: Place?) -> Place {
        switch self {
        case .home: .home
        case .whereYouLeftOff: lastPlace ?? .home
        case .items: .allItems
        }
    }
}

/// A color as sRGB components from 0 to 1, for a choice that the settings window keeps and the design draws.
public struct ColourValue: Hashable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double

    public init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    /// The color as the six hexadecimal digits it is stored as.
    var stored: String {
        func byte(_ component: Double) -> Int { Int((min(max(component, 0), 1) * 255).rounded()) }
        return String(format: "%02x%02x%02x", byte(red), byte(green), byte(blue))
    }

    init?(stored: String) {
        guard stored.count == 6, let value = UInt32(stored, radix: 16) else { return nil }
        self.init(
            red: Double((value >> 16) & 0xFF) / 255, green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255)
    }
}

/// The window's tint: the Mac's own gray, one of five, or a color of the person's own.
public enum TintChoice: Hashable, Sendable {
    case system, sky, navy, sand, sage, rose
    case custom(ColourValue)

    /// The tints with a name, in the order the settings window shows them.
    public static let presets: [TintChoice] = [.system, .sky, .navy, .sand, .sage, .rose]

    fileprivate var stored: String {
        switch self {
        case .system: "system"
        case .sky: "sky"
        case .navy: "navy"
        case .sand: "sand"
        case .sage: "sage"
        case .rose: "rose"
        case .custom(let value): "custom:\(value.stored)"
        }
    }

    fileprivate init?(stored: String) {
        if let preset = Self.presets.first(where: { $0.stored == stored }) {
            self = preset
        } else if stored.hasPrefix("custom:"), let value = ColourValue(stored: String(stored.dropFirst(7))) {
            self = .custom(value)
        } else {
            return nil
        }
    }
}

/// The app's accent color: the Mac's own, one of the Mac's seven, or a color of the person's own.
public enum AccentChoice: Hashable, Sendable {
    /// The accent in System Settings.
    case system
    case purple, pink, red, orange, yellow, green, graphite
    case custom(ColourValue)

    /// The accents with a name, in the order the settings window shows them.
    public static let presets: [AccentChoice] = [.system, .purple, .pink, .red, .orange, .yellow, .green, .graphite]

    fileprivate var stored: String {
        switch self {
        case .system: "system"
        case .purple: "purple"
        case .pink: "pink"
        case .red: "red"
        case .orange: "orange"
        case .yellow: "yellow"
        case .green: "green"
        case .graphite: "graphite"
        case .custom(let value): "custom:\(value.stored)"
        }
    }

    fileprivate init?(stored: String) {
        if let preset = Self.presets.first(where: { $0.stored == stored }) {
            self = preset
        } else if stored.hasPrefix("custom:"), let value = ColourValue(stored: String(stored.dropFirst(7))) {
            self = .custom(value)
        } else {
            return nil
        }
    }
}

/// How the floating parts are drawn: solid or Liquid Glass.
public enum InterfaceStyleChoice: String, Hashable, Sendable, CaseIterable {
    case classic, glass
}

/// The window's bar: the app's own, drawn on the desk, or the system's toolbar over the page.
public enum ToolbarStyleChoice: String, Hashable, Sendable, CaseIterable {
    case standard, native
}

/// Whether a type's icon is drawn in its family's color or in gray.
public enum TypeIconChoice: String, Hashable, Sendable, CaseIterable {
    case colour, grey
}

/// The color an item's highlighted text is drawn in: one of the six colors Marfa's highlights name, or the accent.
///
/// It changes only how a highlight is drawn, never the item's text.
public enum HighlightChoice: String, Hashable, Sendable, CaseIterable {
    case yellow, blue, green, pink, orange, purple
    /// The app's accent color.
    case accent
}

/// Whether the app's own menus show each command's symbol beside its name, or draw their items as the Mac does.
public enum MenuStyleChoice: String, Hashable, Sendable, CaseIterable {
    case withIcons
    /// The Mac's own way, which on macOS 27 shows a menu item's name without its symbol.
    case mac
}

/// Whether a saved web page loads its pictures from the websites they are on.
///
/// A saved page's own copy of a file always loads, and nothing else on the network ever does.
public enum WebPictureLoading: String, Hashable, Sendable, CaseIterable {
    /// The pictures wait, and the page offers to load them for that page.
    case ask
    case always
    case never
}

/// How wide the column of an item's text is while it is read and edited.
///
/// The design says how many points each is.
public enum EditorPageWidth: String, Hashable, Sendable, CaseIterable {
    case narrow, standard, wide
}

/// The order the palette lists the items it finds in.
///
/// Only ``bestMatch`` changes anything now: a working copy's search ranks its hits and takes no other order
/// (withmarfa/marfa-swift#711). The other two are kept so Settings can offer them, and the palette lists the best
/// match first whichever is chosen until the package can order by date.
public enum SearchOrder: String, Hashable, Sendable, CaseIterable {
    case bestMatch, newestFirst, oldestFirst

    /// Whether the palette can list its results in this order now, which Settings offers.
    public var isAvailable: Bool { self == .bestMatch }
}

/// Where the palette looks for items.
public enum SearchScope: String, Hashable, Sendable, CaseIterable {
    /// Both tiers.
    case libraryAndFeed
    /// Only the items kept in the library.
    case library
}

/// The app's own settings, kept in `UserDefaults`.
///
/// The shell reads them and the settings window writes them. A setting that is part of a Marfa belongs to that Marfa
/// and is not here. What this Mac remembers about one, such as the last place a window showed, is kept under its
/// instance ID.
@MainActor
@Observable
public final class AppPreferences {
    /// The key each setting is stored under.
    public enum Key {
        public static let theme = "preferences.theme"
        public static let itemOpening = "preferences.itemOpening"
        public static let fileCacheLimit = "preferences.fileCacheLimit"
        public static let showFormattingBar = "preferences.showFormattingBar"
        public static let startingPlace = "preferences.startingPlace"
        /// The key of the last place shown in one Marfa, kept per Marfa because a place names that Marfa's own things.
        public static func lastPlace(_ instanceID: String) -> String { "preferences.lastPlace.\(instanceID)" }
        public static let settingsPane = "preferences.settingsPane"
        public static let windowTint = "preferences.windowTint"
        public static let accent = "preferences.accent"
        public static let interfaceStyle = "preferences.interfaceStyle"
        public static let toolbarStyle = "preferences.toolbarStyle"
        public static let typeIconStyle = "preferences.typeIconStyle"
        public static let highlight = "preferences.highlight"
        public static let menuStyle = "preferences.menuStyle"
        public static let interfaceTextSize = "preferences.interfaceTextSize"
        public static let webPictures = "preferences.webPictures"
        public static let editorFont = "preferences.editorFont"
        public static let editorCodeFont = "preferences.editorCodeFont"
        public static let editorTextSize = "preferences.editorTextSize"
        public static let editorPageWidth = "preferences.editorPageWidth"
        public static let checksSpelling = "preferences.checksSpelling"
        public static let usesSmartQuotes = "preferences.usesSmartQuotes"
        public static let continuesLists = "preferences.continuesLists"
        public static let searchOrder = "preferences.searchOrder"
        public static let searchScope = "preferences.searchScope"
        public static let showsMatchingLine = "preferences.showsMatchingLine"
        public static let showsRecentlyOpened = "preferences.showsRecentlyOpened"
    }

    /// The stored name that means the Mac's own font: the system font for text, SF Mono for code.
    public nonisolated static let systemFont = "system"
    /// The sizes, in points, that an item's text can be set in.
    public static let editorTextSizes = [12, 13, 14, 15, 16, 17, 18, 20, 22, 24]
    /// The sizes, in points, that the app's own words can be set in, which every text style follows in proportion.
    public static let interfaceTextSizes = Array(11...24)

    public static let defaultTheme = AppTheme.system
    public static let defaultItemOpening = ItemOpening.fullPane
    public static let defaultFileCacheLimit = FileCacheLimit.automatic
    public static let defaultShowFormattingBar = true
    public static let defaultStartingPlace = StartingPlace.home
    public static let defaultWindowTint = TintChoice.sky
    public static let defaultAccent = AccentChoice.system
    public static let defaultInterfaceStyle = InterfaceStyleChoice.classic
    public static let defaultToolbarStyle = ToolbarStyleChoice.standard
    public static let defaultTypeIconStyle = TypeIconChoice.colour
    public static let defaultHighlight = HighlightChoice.yellow
    public static let defaultMenuStyle = MenuStyleChoice.withIcons
    public static let defaultInterfaceTextSize = 13
    public static let defaultWebPictures = WebPictureLoading.ask
    public static let defaultEditorFont = systemFont
    public static let defaultEditorCodeFont = systemFont
    public static let defaultEditorTextSize = 15
    public static let defaultEditorPageWidth = EditorPageWidth.standard
    public static let defaultChecksSpelling = true
    public static let defaultUsesSmartQuotes = false
    public static let defaultContinuesLists = true
    public static let defaultSearchOrder = SearchOrder.bestMatch
    public static let defaultSearchScope = SearchScope.libraryAndFeed
    public static let defaultShowsMatchingLine = true
    public static let defaultShowsRecentlyOpened = true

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
        startingPlace =
            defaults.string(forKey: Key.startingPlace).flatMap(StartingPlace.init(rawValue:))
            ?? Self.defaultStartingPlace
        settingsPane = defaults.string(forKey: Key.settingsPane)
        windowTint =
            defaults.string(forKey: Key.windowTint).flatMap(TintChoice.init(stored:)) ?? Self.defaultWindowTint
        accent = defaults.string(forKey: Key.accent).flatMap(AccentChoice.init(stored:)) ?? Self.defaultAccent
        interfaceStyle =
            defaults.string(forKey: Key.interfaceStyle).flatMap(InterfaceStyleChoice.init(rawValue:))
            ?? Self.defaultInterfaceStyle
        toolbarStyle =
            defaults.string(forKey: Key.toolbarStyle).flatMap(ToolbarStyleChoice.init(rawValue:))
            ?? Self.defaultToolbarStyle
        typeIconStyle =
            defaults.string(forKey: Key.typeIconStyle).flatMap(TypeIconChoice.init(rawValue:))
            ?? Self.defaultTypeIconStyle
        highlight =
            defaults.string(forKey: Key.highlight).flatMap(HighlightChoice.init(rawValue:)) ?? Self.defaultHighlight
        menuStyle =
            defaults.string(forKey: Key.menuStyle).flatMap(MenuStyleChoice.init(rawValue:)) ?? Self.defaultMenuStyle
        interfaceTextSize =
            (defaults.object(forKey: Key.interfaceTextSize) as? Int).flatMap {
                Self.interfaceTextSizes.contains($0) ? $0 : nil
            } ?? Self.defaultInterfaceTextSize
        webPictures =
            defaults.string(forKey: Key.webPictures).flatMap(WebPictureLoading.init(rawValue:))
            ?? Self.defaultWebPictures
        editorFont = Self.familyName(defaults.string(forKey: Key.editorFont)) ?? Self.defaultEditorFont
        editorCodeFont = Self.familyName(defaults.string(forKey: Key.editorCodeFont)) ?? Self.defaultEditorCodeFont
        editorTextSize =
            (defaults.object(forKey: Key.editorTextSize) as? Int).flatMap {
                Self.editorTextSizes.contains($0) ? $0 : nil
            } ?? Self.defaultEditorTextSize
        editorPageWidth =
            defaults.string(forKey: Key.editorPageWidth).flatMap(EditorPageWidth.init(rawValue:))
            ?? Self.defaultEditorPageWidth
        checksSpelling = defaults.object(forKey: Key.checksSpelling) as? Bool ?? Self.defaultChecksSpelling
        usesSmartQuotes = defaults.object(forKey: Key.usesSmartQuotes) as? Bool ?? Self.defaultUsesSmartQuotes
        continuesLists = defaults.object(forKey: Key.continuesLists) as? Bool ?? Self.defaultContinuesLists
        searchOrder =
            defaults.string(forKey: Key.searchOrder).flatMap(SearchOrder.init(rawValue:)) ?? Self.defaultSearchOrder
        searchScope =
            defaults.string(forKey: Key.searchScope).flatMap(SearchScope.init(rawValue:)) ?? Self.defaultSearchScope
        showsMatchingLine = defaults.object(forKey: Key.showsMatchingLine) as? Bool ?? Self.defaultShowsMatchingLine
        showsRecentlyOpened =
            defaults.object(forKey: Key.showsRecentlyOpened) as? Bool ?? Self.defaultShowsRecentlyOpened
    }

    /// A stored font name with its surrounding space removed, or `nil` when none is stored or it is blank.
    private static func familyName(_ stored: String?) -> String? {
        guard let name = stored?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { return nil }
        return name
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

    /// Where a new main window opens.
    public var startingPlace: StartingPlace {
        didSet { defaults.set(startingPlace.rawValue, forKey: Key.startingPlace) }
    }

    /// The last place a window showed in a Marfa, which Where You Left Off opens on, or `nil` before one is kept.
    ///
    /// A tag, a collection, a view or a type belongs to one Marfa, so each Marfa keeps its own.
    public func lastPlace(in instanceID: String) -> Place? {
        defaults.data(forKey: Key.lastPlace(instanceID)).flatMap { try? JSONDecoder().decode(Place.self, from: $0) }
    }

    public func setLastPlace(_ place: Place?, in instanceID: String) {
        defaults.set(place.flatMap { try? JSONEncoder().encode($0) }, forKey: Key.lastPlace(instanceID))
    }

    /// The pane the settings window was last on, by the name its package gives it, or `nil` before one is stored.
    public var settingsPane: String? {
        didSet { defaults.set(settingsPane, forKey: Key.settingsPane) }
    }

    public var windowTint: TintChoice {
        didSet { defaults.set(windowTint.stored, forKey: Key.windowTint) }
    }

    public var accent: AccentChoice {
        didSet { defaults.set(accent.stored, forKey: Key.accent) }
    }

    public var interfaceStyle: InterfaceStyleChoice {
        didSet { defaults.set(interfaceStyle.rawValue, forKey: Key.interfaceStyle) }
    }

    /// The bar of every main window, which changes in the windows that are open.
    public var toolbarStyle: ToolbarStyleChoice {
        didSet { defaults.set(toolbarStyle.rawValue, forKey: Key.toolbarStyle) }
    }

    public var typeIconStyle: TypeIconChoice {
        didSet { defaults.set(typeIconStyle.rawValue, forKey: Key.typeIconStyle) }
    }

    /// The color an item's highlighted text is drawn in.
    public var highlight: HighlightChoice {
        didSet { defaults.set(highlight.rawValue, forKey: Key.highlight) }
    }

    /// Whether the app's own menus show a symbol beside each command.
    public var menuStyle: MenuStyleChoice {
        didSet { defaults.set(menuStyle.rawValue, forKey: Key.menuStyle) }
    }

    /// The size of the app's own body text, in points, which every text style of the interface follows in proportion.
    ///
    /// One of ``interfaceTextSizes``. An item's text has its own size, ``editorTextSize``.
    public var interfaceTextSize: Int {
        didSet { defaults.set(interfaceTextSize, forKey: Key.interfaceTextSize) }
    }

    /// Whether a saved web page loads its pictures from the websites they are on.
    public var webPictures: WebPictureLoading {
        didSet { defaults.set(webPictures.rawValue, forKey: Key.webPictures) }
    }

    /// The font family of an item's text, or ``systemFont``.
    ///
    /// The name is kept as chosen, even when the family is no longer on this Mac. The editor must check it against the
    /// families installed now (one that is missing falls back to ``systemFont``) before it writes any CSS, quote and
    /// escape the family, and map ``systemFont`` to `-apple-system` for text and to `ui-monospace` for code, each with a
    /// generic fallback (`sans-serif`, `monospace`).
    public var editorFont: String {
        didSet { defaults.set(editorFont, forKey: Key.editorFont) }
    }

    /// The monospaced font family of code in an item's text, or ``systemFont``, which is SF Mono.
    public var editorCodeFont: String {
        didSet { defaults.set(editorCodeFont, forKey: Key.editorCodeFont) }
    }

    /// The size of an item's text, in points.
    ///
    /// One of ``editorTextSizes``.
    public var editorTextSize: Int {
        didSet { defaults.set(editorTextSize, forKey: Key.editorTextSize) }
    }

    public var editorPageWidth: EditorPageWidth {
        didSet { defaults.set(editorPageWidth.rawValue, forKey: Key.editorPageWidth) }
    }

    /// Whether the editor checks spelling while a person types.
    public var checksSpelling: Bool {
        didSet { defaults.set(checksSpelling, forKey: Key.checksSpelling) }
    }

    /// Whether the editor turns straight quotes and double hyphens into curly quotes and dashes as a person types.
    public var usesSmartQuotes: Bool {
        didSet { defaults.set(usesSmartQuotes, forKey: Key.usesSmartQuotes) }
    }

    /// Whether Return in a list starts the next entry.
    public var continuesLists: Bool {
        didSet { defaults.set(continuesLists, forKey: Key.continuesLists) }
    }

    /// The order the palette lists the items it finds in.
    ///
    /// Only ``SearchOrder/bestMatch`` changes anything yet.
    public var searchOrder: SearchOrder {
        didSet { defaults.set(searchOrder.rawValue, forKey: Key.searchOrder) }
    }

    /// Where the palette looks for items.
    public var searchScope: SearchScope {
        didSet { defaults.set(searchScope.rawValue, forKey: Key.searchScope) }
    }

    /// Whether a result in the palette shows the line of its text that matched.
    public var showsMatchingLine: Bool {
        didSet { defaults.set(showsMatchingLine, forKey: Key.showsMatchingLine) }
    }

    /// Whether the palette lists the items opened most recently before anything is typed.
    public var showsRecentlyOpened: Bool {
        didSet { defaults.set(showsRecentlyOpened, forKey: Key.showsRecentlyOpened) }
    }

    /// The place a new main window of a Marfa opens on, from the person's choice.
    public func startPlace(in instanceID: String) -> Place {
        startingPlace.place(lastPlace: lastPlace(in: instanceID))
    }
}
