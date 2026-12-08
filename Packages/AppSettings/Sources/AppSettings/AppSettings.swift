import AppKit
import BrowserCore
import BrowserDesign
import ItemLinks
import SwiftUI

/// What the settings package adds beyond the foundation.
public enum AppSettings {
    /// The commands the settings package adds.
    ///
    /// It has none: the Settings command is the foundation's, and the system binds it.
    public static let commands: [BrowserCommand] = []
}

/// A pane of the settings window, in the order the sidebar lists them.
///
/// To add a pane, add a case here and its view to ``AppSettingsView/detail``.
enum SettingsPane: String, CaseIterable, Hashable {
    case general, account, appearance, editor, search, shortcuts

    var title: String {
        switch self {
        case .general: Words.general
        case .account: Words.account
        case .appearance: Words.appearance
        case .editor: Words.editor
        case .search: Words.search
        case .shortcuts: Words.shortcuts
        }
    }

    var symbol: Symbol {
        switch self {
        case .general: .gear
        case .account: .person
        case .appearance: .paintbrush
        case .editor: .edit
        case .search: .search
        case .shortcuts: .keyboard
        }
    }

    /// The pane stored under `name`, or General when there is none or the name is not a pane's.
    init(stored name: String?) {
        self = name.flatMap(Self.init(rawValue:)) ?? .general
    }
}

/// The settings window, opened with Command-comma.
///
/// It holds the app's own settings, and Account, the one pane about the Marfa the app is signed in to. Its sidebar is the system's, with no button to hide it, and
/// the window keeps one size for every pane, so a long pane scrolls. The window reopens on the pane last used.
public struct AppSettingsView: View {
    @Bindable private var preferences: AppPreferences
    private let shortcuts: ShortcutStore
    @Bindable private var icon: AppIconStore
    private let links: OpenLinksModel
    private let updates: (any UpdateControl)?
    private let account: AccountModel
    private let recentlyOpened: RecentlyOpenedModel
    @State private var pane: SettingsPane

    /// - Parameters:
    ///   - updates: The updater, or `nil` in a build that has none, which then shows no update controls.
    public init(
        preferences: AppPreferences, shortcuts: ShortcutStore, icon: AppIconStore, links: OpenLinksModel,
        updates: (any UpdateControl)?, account: AccountModel, recentlyOpened: RecentlyOpenedModel
    ) {
        self.preferences = preferences
        self.shortcuts = shortcuts
        self.icon = icon
        self.links = links
        self.updates = updates
        self.account = account
        self.recentlyOpened = recentlyOpened
        _pane = State(initialValue: SettingsPane(stored: preferences.settingsPane))
    }

    public var body: some View {
        NavigationSplitView(columnVisibility: .constant(.all)) {
            List(SettingsPane.allCases, id: \.self, selection: $pane) { pane in
                Label {
                    Text(pane.title)
                } icon: {
                    Image(symbol: pane.symbol)
                }
            }
            .navigationSplitViewColumnWidth(PartSize.sectionList)
            .toolbar(removing: .sidebarToggle)
        } detail: {
            detail
                .navigationTitle(pane.title)
        }
        .frame(width: Metrics.windowWidth, height: Metrics.windowHeight)
        .background(FixedWindow())
        .onChange(of: pane) { _, pane in preferences.settingsPane = pane.rawValue }
    }

    @ViewBuilder private var detail: some View {
        switch pane {
        case .general: GeneralPane(preferences: preferences, links: links, updates: updates)
        case .account: AccountPane(model: account, preferences: preferences)
        case .appearance: AppearancePane(preferences: preferences, icon: icon)
        case .editor: EditorPane(preferences: preferences)
        case .search: SearchPane(preferences: preferences, recentlyOpened: recentlyOpened)
        case .shortcuts: ShortcutsPane(store: shortcuts)
        }
    }
}

/// Dims the window's minimise and zoom buttons: the settings window has one size.
private struct FixedWindow: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { Chrome() }
    func updateNSView(_ view: NSView, context: Context) {}

    private final class Chrome: NSView {
        override func viewDidMoveToWindow() {
            guard let window else { return }
            window.styleMask.remove([.miniaturizable, .resizable])
            window.standardWindowButton(.miniaturizeButton)?.isEnabled = false
            window.standardWindowButton(.zoomButton)?.isEnabled = false
        }
    }
}

extension AppTheme {
    var title: String {
        switch self {
        case .system: Words.themeAuto
        case .light: Words.themeLight
        case .dark: Words.themeDark
        }
    }
}

extension ItemOpening {
    var title: String {
        switch self {
        case .fullPane: Words.fullPane
        case .besideList: Words.besideList
        case .ownWindow: Words.newWindow
        }
    }
}

extension FileCacheLimit {
    var title: String {
        switch self {
        case .automatic: Words.automatic
        case .unlimited: Words.noLimit
        case .gigabytes(let count): Words.gigabytes(count)
        }
    }
}

extension ExportInterval {
    var title: String {
        switch self {
        case .never: Words.never
        case .daily: Words.everyDay
        case .weekly: Words.everyWeek
        }
    }
}
