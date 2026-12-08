import AppKit
import BrowserCore
import BrowserDesign
import ItemLinks
import SwiftUI
import Testing

@testable import AppSettings

/// The settings window with made-up settings, in a window that is never shown.
@MainActor
struct SettingsWindowRig {
    let scratch = ScratchDefaults()
    let preferences: AppPreferences
    let window: NSWindow

    /// - Parameter pane: The pane the window opens on.
    init(pane: SettingsPane, colorScheme: ColorScheme = .light) {
        preferences = AppPreferences(defaults: scratch.defaults)
        preferences.settingsPane = pane.rawValue
        let shortcuts = ShortcutStore(
            catalog: CommandCatalog(BrowserCommand.foundation), defaults: scratch.defaults,
            registrar: FakeRegistrar())
        let view = AppSettingsView(
            preferences: preferences, shortcuts: shortcuts,
            icon: AppIconStore(defaults: scratch.defaults, surface: FakeDock()), links: OpenLinksModel(),
            updates: nil, account: AccountModel(control: FakeAccount(), defaults: scratch.defaults),
            recentlyOpened: RecentlyOpenedModel(instanceID: { nil }, defaults: scratch.defaults)
        )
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

    func remove() { scratch.remove() }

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
struct SettingsWindowTests {
    @Test func theWindowIsOneSizeInAllWithNoTitleBarOfItsOwn() throws {
        let rig = SettingsWindowRig(pane: .general)
        defer { rig.remove() }

        #expect(rig.window.frame.size == CGSize(width: Metrics.windowWidth, height: Metrics.windowHeight))
        #expect(rig.window.styleMask.contains(.fullSizeContentView))
        #expect(rig.window.titleVisibility == .hidden)
        #expect(!rig.window.styleMask.contains(.resizable), "The window has one size.")
        #expect(rig.window.title == "General", "The window is still named for its pane.")
    }

    @Test func theListOfPanesIsTheSystemsAtItsWidth() throws {
        let rig = SettingsWindowRig(pane: .appearance)
        defer { rig.remove() }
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
/// The window is not in front, so the list's selected pane is drawn as the system draws it in a window that is not key.
/// The window's own buttons and its corners are the system's, and are not drawn.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["APP_SETTINGS_RENDER_DIR"] != nil))
@MainActor struct SettingsRenderTests {
    @Test(arguments: [ColorScheme.light, .dark])
    func drawsEveryPane(colorScheme: ColorScheme) throws {
        let folder = URL(
            fileURLWithPath: try #require(ProcessInfo.processInfo.environment["APP_SETTINGS_RENDER_DIR"]))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for pane in SettingsPane.allCases {
            let rig = SettingsWindowRig(pane: pane, colorScheme: colorScheme)
            defer { rig.remove() }
            let view = try #require(rig.window.contentView)
            // The account's sizes and the app's own links are read as the pane appears.
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.3))
            view.layoutSubtreeIfNeeded()
            let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: bitmap)
            let name = "Settings-\(pane.rawValue)-\(colorScheme == .dark ? "dark" : "light").png"
            try #require(bitmap.representation(using: .png, properties: [:])).write(to: folder.appending(path: name))
        }
    }
}
