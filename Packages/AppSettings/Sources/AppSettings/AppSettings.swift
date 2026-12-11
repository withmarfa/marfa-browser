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
        case .general: Words.general.string
        case .account: Words.account.string
        case .appearance: Words.appearance.string
        case .editor: Words.editor.string
        case .search: Words.search.string
        case .shortcuts: Words.shortcuts.string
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
    private let account: AccountPaneModel
    private let recentlyOpened: RecentlyOpenedModel
    @State private var pane: SettingsPane
    @State private var room = WindowPlacement.room(of: nil)
    @Environment(\.interfaceTextSize) private var textSize

    /// - Parameters:
    ///   - updates: The updater, or `nil` in a build that has none, which then shows no update controls.
    public init(
        preferences: AppPreferences, shortcuts: ShortcutStore, icon: AppIconStore, links: OpenLinksModel,
        updates: (any UpdateControl)?, account: AccountPaneModel, recentlyOpened: RecentlyOpenedModel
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

    /// The window's size at the interface's text size, which the room on its screen limits, since each pane scrolls.
    private var windowSize: CGSize {
        CGSize(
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
                .labelStyle(SidebarLabelStyle(textSize: textSize))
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
                .toolbar(removing: .title)
                .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        }
        // The content reaches the window's top, and the system counts the title bar's height on top of the height
        // given here, so the window is `windowHeight` in all.
        .frame(width: windowSize.width, height: windowSize.height - Metrics.titleBar)
        .background(FixedWindow(title: pane.title) { room = $0 })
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

/// A pane's row in the list: the icon, a gap that follows the text size, and the name.
///
/// At the base size it is the system's own label.
private struct SidebarLabelStyle: LabelStyle {
    let textSize: CGFloat

    func makeBody(configuration: Configuration) -> some View {
        if textSize == TextStyle.baseSize {
            Label(configuration)
        } else {
            HStack(spacing: TextScale.points(Spacing.step8, textSize: textSize)) {
                configuration.icon
                configuration.title
            }
        }
    }
}

/// Where the settings window may be: no larger than its screen's visible frame, and on it.
enum WindowPlacement {
    /// The size of the visible frame of `screen`, or of the main screen, or unlimited when there is none.
    @MainActor static func room(of screen: NSScreen?) -> CGSize {
        (screen ?? NSScreen.main)?.visibleFrame.size ?? CGSize(width: CGFloat.infinity, height: CGFloat.infinity)
    }

    /// `frame` moved the least that puts it inside `visible`, with its top in view when it is taller than `visible`.
    static func moved(_ frame: CGRect, inside visible: CGRect) -> CGRect {
        var origin = frame.origin
        if frame.width >= visible.width {
            origin.x = visible.minX
        } else {
            origin.x = min(max(frame.minX, visible.minX), visible.maxX - frame.width)
        }
        if frame.height >= visible.height {
            origin.y = visible.maxY - frame.height
        } else {
            origin.y = min(max(frame.minY, visible.minY), visible.maxY - frame.height)
        }
        return CGRect(origin: origin, size: frame.size)
    }
}

/// Dims the window's minimise and zoom buttons, since the settings window has one size, and lets its content reach the
/// window's top, so the window is as large as its content and no larger.
///
/// It also names the window for its pane, for the Window menu and for assistive apps, and keeps the title from being
/// drawn: the pane's head shows the name. The name is set here and not with `navigationTitle`, because SwiftUI then
/// draws the title itself in the window's toolbar, in the interface's text size, over the head.
///
/// SwiftUI sets the window's title and its visibility again as its views update, as a pane changes and as the window
/// becomes or stops being key, so the window's own title is set again at once, after the update that changed it, and
/// on every update of the window. It keeps the window on its screen as it changes size, and tells the view how much
/// room its screen has.
private struct FixedWindow: NSViewRepresentable {
    let title: String
    let onRoom: (CGSize) -> Void

    func makeNSView(context: Context) -> Chrome { Chrome(title: title, onRoom: onRoom) }

    func updateNSView(_ view: Chrome, context: Context) {
        view.onRoom = onRoom
        view.title = title
    }

    final class Chrome: NSView {
        var onRoom: (CGSize) -> Void
        var title: String {
            didSet {
                apply()
                // SwiftUI's own update of the window follows this one, so the name is set once more after it.
                Task { @MainActor [weak self] in self?.apply() }
            }
        }
        private var observers: [any NSObjectProtocol] = []
        private var hasBeenKey = false

        init(title: String, onRoom: @escaping (CGSize) -> Void) {
            self.title = title
            self.onRoom = onRoom
            super.init(frame: .zero)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { nil }

        isolated deinit {
            observers.forEach(NotificationCenter.default.removeObserver)
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            observers.forEach(NotificationCenter.default.removeObserver)
            observers = []
            hasBeenKey = false
            guard let window else { return }
            window.styleMask.remove([.miniaturizable, .resizable])
            window.styleMask.insert(.fullSizeContentView)
            window.titlebarAppearsTransparent = true
            window.standardWindowButton(.miniaturizeButton)?.isEnabled = false
            window.standardWindowButton(.zoomButton)?.isEnabled = false
            let names: [Notification.Name] = [
                NSWindow.didUpdateNotification, NSWindow.didBecomeKeyNotification,
                NSWindow.didResignKeyNotification, NSWindow.didBecomeMainNotification,
                NSWindow.didResignMainNotification, NSWindow.didResizeNotification,
                NSWindow.didChangeScreenNotification,
            ]
            observers = names.map { name in
                NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.windowChanged(name) }
                }
            }
            apply()
            Task { @MainActor [weak self] in
                self?.reportRoom()
                self?.keepOnScreen()
            }
        }

        private func windowChanged(_ name: Notification.Name) {
            apply()
            switch name {
            case NSWindow.didResizeNotification:
                keepOnScreen()
            case NSWindow.didChangeScreenNotification:
                reportRoom()
                keepOnScreen()
            case NSWindow.didBecomeKeyNotification where !hasBeenKey:
                hasBeenKey = true
                keepOnScreen()
            default:
                break
            }
        }

        private func apply() {
            guard let window else { return }
            if window.title != title { window.title = title }
            if window.titleVisibility != .hidden { window.titleVisibility = .hidden }
        }

        private func reportRoom() {
            onRoom(WindowPlacement.room(of: window?.screen))
        }

        private func keepOnScreen() {
            guard let window, let visible = (window.screen ?? NSScreen.main)?.visibleFrame else { return }
            let frame = WindowPlacement.moved(window.frame, inside: visible)
            if frame != window.frame { window.setFrame(frame, display: true) }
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
        case .system: Words.themeAuto.string
        case .light: Words.themeLight.string
        case .dark: Words.themeDark.string
        }
    }
}

extension ItemOpening {
    var title: String {
        switch self {
        case .fullPane: Words.fullPane.string
        case .besideList: Words.besideList.string
        case .ownWindow: Words.newWindow.string
        }
    }
}

extension FileCacheLimit {
    var title: String {
        switch self {
        case .automatic: Words.automatic.string
        case .unlimited: Words.noLimit.string
        case .gigabytes(let count): Words.gigabytes(count)
        }
    }
}

extension ExportInterval {
    var title: String {
        switch self {
        case .never: Words.never.string
        case .daily: Words.everyDay.string
        case .weekly: Words.everyWeek.string
        }
    }
}
