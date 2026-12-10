import AppKit
import BrowserCore
import BrowserDesign
import SwiftUI
import TestSupport
import Testing

@testable import BrowserShell

/// Draws a new item's page (K11) to a picture with no window on the screen, beside its design, as
/// ``ShellRenderTests`` draws the other pages.
///
///     BROWSER_SHELL_RENDER_DIR=/tmp/shell swift test --disable-keychain --filter NewItemRenderTests
@Suite(.enabled(if: ProcessInfo.processInfo.environment["BROWSER_SHELL_RENDER_DIR"] != nil))
@MainActor struct NewItemRenderTests {
    @Test(arguments: [ColorScheme.light, .dark])
    func drawsANewPlant(colorScheme: ColorScheme) async throws {
        let folder = URL(
            fileURLWithPath: try #require(ProcessInfo.processInfo.environment["BROWSER_SHELL_RENDER_DIR"]))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = colorScheme == .dark ? "dark" : "light"

        let rig = try Rig(world: [.make("c", title: "Balcony", type: "core.collection")], place: .collection("c"))
        rig.backend.typeList = NewItemTests.types
        rig.backend.forms = ["app.plant": NewItemTests.plantForm]
        await rig.marfa.catalog.read()
        rig.model.sync()
        rig.model.newItem(type: "app.plant")
        let page = try #require(rig.model.sheets.newItem)
        page.appear()
        try await reach { page.form != nil }
        page.title = "Monstera on the landing"
        try write(rig, to: folder.appending(path: "K11-New-\(name).png"), in: colorScheme)

        page.set("species", to: .text("Monstera deliciosa"))
        page.text = "Turn it a quarter each week, so it grows straight."
        try write(rig, to: folder.appending(path: "K11-New-Filled-\(name).png"), in: colorScheme)
    }

    private func write(_ rig: Rig, to url: URL, in colorScheme: ColorScheme) throws {
        for textSize in RenderTextSize.all {
            let size = NSSize(width: 1440, height: 900)
            let host = NSHostingView(
                rootView: PageView(model: rig.model, homeAttention: { AnyView(EmptyView()) })
                    .frame(width: size.width, height: size.height)
                    .environment(\.colorScheme, colorScheme).environment(\.controlActiveState, .key)
                    .environment(\.locale, Locale(identifier: "en_GB")).interfaceTextSize(textSize))
            host.appearance = NSAppearance(named: colorScheme == .dark ? .darkAqua : .aqua)
            host.frame = NSRect(origin: .zero, size: size)
            let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: true)
            window.contentView = host
            host.layoutSubtreeIfNeeded()
            let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            try #require(bitmap.representation(using: .png, properties: [:])).write(
                to: RenderTextSize.url(url, at: textSize))
        }
    }

}
