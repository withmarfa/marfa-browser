import AppKit
import BrowserCore
import BrowserDesign
import Foundation
import ItemLinks
import SwiftUI
import Testing

@testable import AppSettings

/// Draws each pane of the settings window to a picture, in light and dark, with no window on the screen, so a change
/// to a shared row can be checked against the panes as they were.
///
/// It runs only when `APP_SETTINGS_RENDER_DIR` names a folder to write to:
///
///     APP_SETTINGS_RENDER_DIR=/tmp/settings swift test --disable-keychain --filter SettingsRenderTests
@Suite(.enabled(if: ProcessInfo.processInfo.environment["APP_SETTINGS_RENDER_DIR"] != nil))
@MainActor struct SettingsRenderTests {
    @Test(arguments: [ColorScheme.light, .dark])
    func drawsEveryPane(colorScheme: ColorScheme) async throws {
        let folder = URL(
            fileURLWithPath: try #require(ProcessInfo.processInfo.environment["APP_SETTINGS_RENDER_DIR"]))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let scratch = ScratchDefaults()
        defer { scratch.remove() }
        let preferences = AppPreferences(defaults: scratch.defaults)
        let account = AccountModel(control: FakeAccount(), defaults: scratch.defaults)
        await account.refresh()
        let recent = RecentlyOpenedModel(instanceID: { "a" }, defaults: scratch.defaults)
        recent.refresh()
        let store = ShortcutStore(
            catalog: CommandCatalog(BrowserCommand.foundation), defaults: scratch.defaults,
            registrar: FakeRegistrar())
        let panes: [(String, AnyView)] = [
            ("general", AnyView(GeneralPane(preferences: preferences, links: OpenLinksModel(), updates: nil))),
            ("account", AnyView(AccountPane(model: account, preferences: preferences))),
            (
                "appearance",
                AnyView(AppearancePane(preferences: preferences, icon: AppIconStore(defaults: scratch.defaults)))
            ),
            ("editor", AnyView(EditorPane(preferences: preferences))),
            ("search", AnyView(SearchPane(preferences: preferences, recentlyOpened: recent))),
            ("shortcuts", AnyView(ShortcutsPane(store: store))),
        ]
        let name = colorScheme == .dark ? "dark" : "light"
        for (pane, view) in panes {
            try write(
                view.frame(width: Metrics.windowWidth - PartSize.sectionList, height: Metrics.windowHeight),
                to: folder.appending(path: "settings-\(pane)-\(name).png"), in: colorScheme)
        }
    }

    private func write(_ view: some View, to url: URL, in colorScheme: ColorScheme) throws {
        let host = NSHostingView(
            rootView: view.background(DesignColor.sheet).environment(\.colorScheme, colorScheme)
                .environment(\.controlActiveState, .key).environment(\.locale, Locale(identifier: "en_GB")))
        host.appearance = NSAppearance(named: colorScheme == .dark ? .darkAqua : .aqua)
        host.frame = NSRect(origin: .zero, size: host.fittingSize)
        // A window that is never ordered onto the screen, so that the system's own controls draw.
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: true)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        try #require(bitmap.representation(using: .png, properties: [:])).write(to: url)
    }
}
