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
/// its name. It keeps one size for every pane, so a long pane scrolls. The window and its list grow with the interface's
/// text size, up to the room the screen has. The window reopens on the pane last used.
public struct AppSettingsView: View {
    @Bindable private var preferences: AppPreferences
    private let shortcuts: ShortcutStore
    @Bindable private var icon: AppIconStore
    private let links: OpenLinksModel
    private let updates: (any UpdateControl)?
    private let account: AccountModel
    private let recentlyOpened: RecentlyOpenedModel
    @State private var pane: SettingsPane
    @Environment(\.interfaceTextSize) private var textSize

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

    /// The window's size at the interface's text size, which the screen's room limits, since each pane scrolls.
    private var windowSize: CGSize {
        let room = NSScreen.main?.visibleFrame.size ?? CGSize(width: CGFloat.infinity, height: CGFloat.infinity)
        return CGSize(
            width: min(TextScale.points(Metrics.windowWidth, textSize: textSize), room.width),
            height: min(TextScale.points(Metrics.windowHeight, textSize: textSize), room.height))
    }

    public var body: some View {
        let sidebar = TextScale.points(Metrics.sidebar, textSize: textSize)
        NavigationSplitView(columnVisibility: .constant(.all)) {
            List(SettingsPane.allCases, id: \.self, selection: $pane) { pane in
                Label {
                    Text(pane.title)
                } icon: {
                    Image(symbol: pane.symbol)
                }
                // The system's list sets its own font and row height, so a size other than the base one sets both.
                .controlFont()
                .frame(
                    minHeight: textSize == TextStyle.baseSize
                        ? nil : TextScale.points(RowHeight.sidebar, textSize: textSize)
                )
                // The icons are quiet, as the design draws them, where the system would tint each in the accent.
                .listItemTint(.monochrome)
            }
            .navigationSplitViewColumnWidth(min: sidebar, ideal: sidebar, max: sidebar)
            .background(SidebarWidth(width: sidebar))
            .toolbar(removing: .sidebarToggle)
        } detail: {
            detail
                .environment(\.settingsPaneTitle, pane.title)
                .interfaceControlSize()
                .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        }
        // The content reaches the window's top, and the system counts the title bar's height on top of the height
        // given here, so the window is `windowHeight` in all.
        .frame(width: windowSize.width, height: windowSize.height - Metrics.titleBar)
        .background(FixedWindow(title: pane.title))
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
///
/// It also names the window for its pane, for the Window menu and for assistive apps, and keeps the title from being
/// drawn: the pane's head shows the name. The name is set here and not with `navigationTitle`, because SwiftUI then
/// draws the title itself in the window's toolbar, in the interface's text size, over the head.
private struct FixedWindow: NSViewRepresentable {
    let title: String

    func makeNSView(context: Context) -> Chrome { Chrome(title: title) }

    func updateNSView(_ view: Chrome, context: Context) {
        view.title = title
    }

    final class Chrome: NSView {
        var title: String {
            didSet { apply() }
        }
        private var observers: [any NSObjectProtocol] = []

        init(title: String) {
            self.title = title
            super.init(frame: .zero)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            observers.forEach(NotificationCenter.default.removeObserver)
            observers = []
            guard let window else { return }
            window.styleMask.remove([.miniaturizable, .resizable])
            window.styleMask.insert(.fullSizeContentView)
            window.titlebarAppearsTransparent = true
            window.standardWindowButton(.miniaturizeButton)?.isEnabled = false
            window.standardWindowButton(.zoomButton)?.isEnabled = false
            // The system lays the title bar out again when the window becomes or stops being the key or main window,
            // so the title stays hidden through each change.
            let names: [Notification.Name] = [
                NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification,
                NSWindow.didBecomeMainNotification, NSWindow.didResignMainNotification,
            ]
            observers = names.map { name in
                NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.apply() }
                }
            }
            apply()
        }

        private func apply() {
            guard let window else { return }
            window.title = title
            window.titleVisibility = .hidden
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

    func updateNSView(_ view: Finder, context: Context) {
        view.width = width
    }

    final class Finder: NSView {
        /// The sidebar's width, which follows the interface's text size.
        var width: CGFloat {
            didSet { if width != oldValue { setWidth() } }
        }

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

        /// Tells the split view's first item, the sidebar, its one width.
        private func setWidth() {
            var view: NSView? = superview
            while let current = view, !(current is NSSplitView) { view = current.superview }
            guard let split = view as? NSSplitView else { return }
            var responder: NSResponder? = split.nextResponder
            while let current = responder, !(current is NSSplitViewController) { responder = current.nextResponder }
            guard let item = (responder as? NSSplitViewController)?.splitViewItems.first else { return }
            guard item.minimumThickness != width || item.maximumThickness != width else { return }
            // The thickness is set in the order that never leaves the minimum above the maximum.
            if width > item.maximumThickness {
                item.maximumThickness = width
                item.minimumThickness = width
            } else {
                item.minimumThickness = width
                item.maximumThickness = width
            }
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
