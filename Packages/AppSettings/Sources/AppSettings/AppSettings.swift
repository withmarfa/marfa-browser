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
/// It holds the app's own settings, and Account, the one pane about the Marfa the app is signed in to. Its sidebar is
/// the system's list, ``Metrics/sidebar`` wide, with no button to hide it and its icons in one quiet color. The window
/// is ``Metrics/windowWidth`` by ``Metrics/windowHeight`` in all, with no title bar of its own: each pane's head carries
/// its name. It keeps one size for every pane, so a long pane scrolls. The window reopens on the pane last used.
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
                // The icons are quiet, as the design draws them, where the system would tint each in the accent.
                .listItemTint(.monochrome)
            }
            .navigationSplitViewColumnWidth(min: Metrics.sidebar, ideal: Metrics.sidebar, max: Metrics.sidebar)
            .background(SidebarWidth(width: Metrics.sidebar))
            .toolbar(removing: .sidebarToggle)
        } detail: {
            detail
                .environment(\.settingsPaneTitle, pane.title)
                // The window is still named for its pane, for the Window menu and for assistive apps. The pane's
                // head shows the name, so the window draws no title of its own.
                .navigationTitle(pane.title)
                .toolbar(removing: .title)
                .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        }
        // The content reaches the window's top, and the system counts the title bar's height on top of the height
        // given here, so the window is `windowHeight` in all.
        .frame(width: Metrics.windowWidth, height: Metrics.windowHeight - Metrics.titleBar)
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

/// Dims the window's minimise and zoom buttons, since the settings window has one size, and lets its content reach the
/// window's top, so the window is as large as its content and no larger.
private struct FixedWindow: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { Chrome() }
    func updateNSView(_ view: NSView, context: Context) {}

    private final class Chrome: NSView {
        override func viewDidMoveToWindow() {
            guard let window else { return }
            window.styleMask.remove([.miniaturizable, .resizable])
            window.styleMask.insert(.fullSizeContentView)
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.standardWindowButton(.miniaturizeButton)?.isEnabled = false
            window.standardWindowButton(.zoomButton)?.isEnabled = false
        }
    }
}

/// Holds the system's sidebar to one width.
///
/// SwiftUI gives the split view the width as an ideal, which the system does not take for a sidebar that cannot be
/// hidden, so the split view's own item is told. It sits behind the list of panes and finds the split view above it.
private struct SidebarWidth: NSViewRepresentable {
    let width: CGFloat

    func makeNSView(context: Context) -> Finder { Finder(width: width) }

    func updateNSView(_ view: Finder, context: Context) {}

    final class Finder: NSView {
        private let width: CGFloat
        private var isSet = false

        init(width: CGFloat) {
            self.width = width
            super.init(frame: .zero)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            setWidth()
        }

        override func layout() {
            super.layout()
            setWidth()
        }

        /// Tells the split view's first item, the sidebar, its one width, once.
        private func setWidth() {
            guard !isSet else { return }
            var view: NSView? = superview
            while let current = view, !(current is NSSplitView) { view = current.superview }
            guard let split = view as? NSSplitView else { return }
            var responder: NSResponder? = split.nextResponder
            while let current = responder, !(current is NSSplitViewController) { responder = current.nextResponder }
            guard let item = (responder as? NSSplitViewController)?.splitViewItems.first else { return }
            isSet = true
            item.minimumThickness = width
            item.maximumThickness = width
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
