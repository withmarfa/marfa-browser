import AppKit
import BrowserCore
import BrowserDesign
import ItemLinks
import SwiftUI
import TestSupport
import Testing

@testable import AppSettings

/// The settings window with made-up settings, in a window that is never shown.
@MainActor
struct SettingsWindowRig {
    let scratch: ScratchDefaults
    let preferences: AppPreferences
    let account: AccountPaneModel
    let window: NSWindow

    /// - Parameters:
    ///   - pane: The pane the window opens on.
    ///   - textSize: The interface's text size in points, which Settings sets.
    ///   - showsUpdatesAndExports: Whether the window has an updater, and the open Marfa has a schedule and a last export.
    ///   - control: What the Account pane reads the open Marfa from.
    init(
        pane: SettingsPane, colorScheme: ColorScheme = .light, textSize: CGFloat = TextStyle.baseSize,
        showsUpdatesAndExports: Bool = false, control: FakeAccount = FakeAccount()
    ) throws {
        scratch = try ScratchDefaults.make("AppSettingsTests")
        preferences = AppPreferences(defaults: scratch)
        preferences.settingsPane = pane.rawValue
        preferences.interfaceTextSize = Int(textSize)
        if showsUpdatesAndExports {
            scratch.set(ExportInterval.daily.rawValue, forKey: AccountPaneModel.Key.interval)
            scratch.set(
                AccountPaneModel.bookmark(for: FileManager.default.temporaryDirectory),
                forKey: AccountPaneModel.Key.folder)
            scratch.set(
                Date(timeIntervalSince1970: 1_800_000_000), forKey: AccountPaneModel.Key.lastExport(of: "a"))
        }
        let shortcuts = ShortcutStore(
            catalog: CommandCatalog(BrowserCommand.foundation), defaults: scratch,
            registrar: FakeRegistrar())
        account = AccountPaneModel(control: control, instanceID: { "a" }, defaults: scratch)
        let view = AppSettingsView(
            preferences: preferences, shortcuts: shortcuts,
            icon: AppIconStore(defaults: scratch, surface: FakeDock()), links: OpenLinksModel(),
            updates: showsUpdatesAndExports ? FakeUpdates() : nil, account: account,
            recentlyOpened: RecentlyOpenedModel(instanceID: { nil }, defaults: scratch)
        )
        .appearance(of: preferences)
        .environment(\.colorScheme, colorScheme)
        let controller = NSHostingController(rootView: view)
        window = NSWindow(
            contentRect: .zero, styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered,
            defer: true)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: colorScheme == .dark ? .darkAqua : .aqua)
        window.contentViewController = controller
        // The Settings scene makes its window as large as its content, and again when the content changes size.
        for _ in 0..<3 {
            controller.view.layoutSubtreeIfNeeded()
            window.setContentSize(controller.view.fittingSize)
            window.layoutIfNeeded()
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        }
    }

    /// The system's split view, which holds the list of panes and the pane.
    var split: NSSplitView? {
        func find(_ view: NSView) -> NSSplitView? {
            if let split = view as? NSSplitView { return split }
            return view.subviews.lazy.compactMap(find).first
        }
        return window.contentView.flatMap(find)
    }
}

@MainActor
private final class FakeUpdates: UpdateControl {
    var canCheckForUpdates = true
    var availableVersion: String?
    var updatesAutomatically = true
    var betaVersions = false
    func checkForUpdates() {}
}

@MainActor
struct SettingsWindowTests {
    @Test func aWindowTooBigForItsScreenIsMovedOntoIt() {
        let screen = CGRect(x: 0, y: 25, width: 1440, height: 875)
        let low = CGRect(x: 570, y: 100, width: 1000, height: 600)
        #expect(WindowPlacement.moved(low, inside: screen) == CGRect(x: 440, y: 100, width: 1000, height: 600))
        let off = CGRect(x: 570, y: -400, width: 780, height: 700)
        #expect(WindowPlacement.moved(off, inside: screen).minY == 25)
        let tall = CGRect(x: 0, y: 0, width: 780, height: 999)
        #expect(WindowPlacement.moved(tall, inside: screen).maxY == screen.maxY, "The title bar stays in view.")
        let inside = CGRect(x: 100, y: 100, width: 780, height: 700)
        #expect(WindowPlacement.moved(inside, inside: screen) == inside)
    }

    @Test func theWindowIsOneSizeInAllWithNoTitleBarOfItsOwn() throws {
        let rig = try SettingsWindowRig(pane: .general)

        // A screen shorter than the window, such as a build machine's, holds it to the room it has.
        let room = WindowPlacement.room(of: rig.window.screen)
        #expect(
            rig.window.frame.size
                == CGSize(width: min(Metrics.windowWidth, room.width), height: min(Metrics.windowHeight, room.height)))
        #expect(rig.window.styleMask.contains(.fullSizeContentView))
        #expect(rig.window.titleVisibility == .hidden)
        #expect(!rig.window.styleMask.contains(.resizable), "The window has one size.")
        #expect(rig.window.title == "General", "The window is still named for its pane.")
    }

    @Test func theTitleIsSetAgainWheneverTheSystemChangesIt() throws {
        let rig = try SettingsWindowRig(pane: .appearance, textSize: 24)

        for name in [
            NSWindow.didResignKeyNotification, NSWindow.didBecomeKeyNotification, NSWindow.didUpdateNotification,
        ] {
            rig.window.titleVisibility = .visible
            rig.window.title = "Marfa Browser Settings"
            NotificationCenter.default.post(name: name, object: rig.window)
            #expect(rig.window.titleVisibility == .hidden)
            #expect(rig.window.title == "Appearance")
        }
    }

    /// The window keeps its size at every text size, so changing the size never moves it; only the list grows, to a
    /// most.
    @Test(arguments: [CGFloat(11), 16, 24]) func theWindowKeepsItsSizeAndOnlyItsListGrows(_ textSize: CGFloat) throws {
        let rig = try SettingsWindowRig(pane: .general, textSize: textSize)
        let room = NSScreen.main?.visibleFrame.size ?? CGSize(width: CGFloat.infinity, height: CGFloat.infinity)
        let sidebar = try #require(rig.split?.arrangedSubviews.first)

        #expect(rig.window.frame.width == min(Metrics.windowWidth, room.width))
        #expect(rig.window.frame.height == min(Metrics.windowHeight, room.height))
        #expect(sidebar.frame.width == min(TextScale.points(Metrics.sidebar, textSize: textSize), Metrics.sidebarMost))
    }

    @Test func theListOfPanesIsTheSystemsAtItsWidth() throws {
        let rig = try SettingsWindowRig(pane: .appearance)
        let split = try #require(rig.split, "The window holds the system's split view.")
        let sidebar = try #require(split.arrangedSubviews.first)

        #expect(sidebar.frame.width == Metrics.sidebar)
        #expect(split.arrangedSubviews.count == 2)
    }
}

/// Draws every pane of the settings window to pictures, with no window on the screen, to set beside the design.
///
/// It runs only when `APP_SETTINGS_RENDER_DIR` names a folder to write to:
///
///     APP_SETTINGS_RENDER_DIR=/tmp/settings swift test --disable-keychain --filter SettingsRenderTests
///
/// Each pane is drawn at the interface's text size of 13 points, and again at 11 and 24, the least and the most Settings
/// allows, so a frame that holds text and does not follow the size shows. A name ends in its size, such as
/// `Settings-general-light-24pt.png`.
///
/// The window is not in front, so the list's selected pane is drawn as the system draws it in a window that is not key.
/// The window's corners are the system's, and are not drawn.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["APP_SETTINGS_RENDER_DIR"] != nil))
@MainActor struct SettingsRenderTests {
    @Test(arguments: [ColorScheme.light, .dark], [11, TextStyle.baseSize, 24])
    func drawsEveryPane(colorScheme: ColorScheme, textSize: CGFloat) throws {
        let folder = URL(
            fileURLWithPath: try #require(ProcessInfo.processInfo.environment["APP_SETTINGS_RENDER_DIR"]))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for pane in SettingsPane.allCases {
            let rig = try SettingsWindowRig(
                pane: pane, colorScheme: colorScheme, textSize: textSize, showsUpdatesAndExports: true)
            // The window's own frame, so the title bar's buttons and any title it draws show.
            let view = try #require(rig.window.contentView?.superview)
            // The account's sizes and the app's own links are read as the pane appears.
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.3))
            view.layoutSubtreeIfNeeded()
            let size = textSize == TextStyle.baseSize ? "" : "-\(Int(textSize))pt"
            let name = "Settings-\(pane.rawValue)-\(colorScheme == .dark ? "dark" : "light")\(size).png"
            try OffscreenRender.png(OffscreenRender.bitmap(of: view)).write(to: folder.appending(path: name))
        }
        try drawWholeAccountPane("whole", colorScheme: colorScheme, textSize: textSize, folder: folder)
        for (name, change) in Self.downloads {
            let control = FakeAccount()
            if var account = control.account {
                change(&account)
                control.account = account
            }
            try drawWholeAccountPane(
                "download-\(name)", control: control, colorScheme: colorScheme, textSize: textSize, folder: folder)
        }
    }

    /// The states of Download Again that the ordinary pane does not show.
    private static let downloads: [(name: String, change: (inout AccountState) -> Void)] = {
        let fill = CatchUp(have: 1_200, expected: 4_812)
        let cantReach = "Your Marfa can’t be reached. Check your connection, then try again."
        return [
            ("starting", { $0.download = .running }),
            ("running", { ($0.download, $0.fill, $0.isFilling) = (.running, fill, true) }),
            ("failed", { $0.download = .failed(cantReach) }),
            ("starts-over", { ($0.download, $0.fill, $0.isFilling) = (.startsOver, fill, true) }),
            ("filling", { ($0.fill, $0.isFilling) = (CatchUp(have: 1_200, expected: nil), true) }),
            ("unreachable", { $0.reach = .unreachable }),
        ]
    }()

    /// The window is one height, so the Account pane's last rows are drawn from the pane itself, as tall as it is.
    private func drawWholeAccountPane(
        _ name: String, control: FakeAccount = FakeAccount(), colorScheme: ColorScheme, textSize: CGFloat, folder: URL
    ) throws {
        let rig = try SettingsWindowRig(
            pane: .account, colorScheme: colorScheme, textSize: textSize, showsUpdatesAndExports: true,
            control: control)
        let paneWidth =
            Metrics.windowWidth - min(TextScale.points(Metrics.sidebar, textSize: textSize), Metrics.sidebarMost)
        let pane = AccountPane(model: rig.account, preferences: rig.preferences)
            .appearance(of: rig.preferences)
            .environment(\.colorScheme, colorScheme)
            .frame(width: paneWidth, height: 1100)
        let host = NSHostingView(rootView: pane)
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: paneWidth, height: 1100),
            styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: colorScheme == .dark ? .darkAqua : .aqua)
        window.contentView = host
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.3))
        host.layoutSubtreeIfNeeded()
        let size = textSize == TextStyle.baseSize ? "" : "-\(Int(textSize))pt"
        let name = "Settings-account-\(name)-\(colorScheme == .dark ? "dark" : "light")\(size).png"
        try OffscreenRender.png(OffscreenRender.bitmap(of: host)).write(to: folder.appending(path: name))
    }
}
