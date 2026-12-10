import AppKit
import BrowserCore
import BrowserDesign
import Marfa
import SwiftUI
import TestSupport
import Testing

@testable import BrowserShell

/// The window's bar stays where it is when the open item beside the list is purged from elsewhere.
///
/// The main window is made as the app makes it, with a title bar the page runs under, and never shown. An item in the
/// Bin is opened beside the list, then the Marfa's Bin and the item's listing report it gone, as they do when a purge
/// is made by the command line. The page must not ask the window for more height than it has, which pushes the desk
/// and its bar up out of the window, and the strip the bar takes at the top must not change.
@MainActor
struct ItemGoneBarTests {
    private func strip(of host: NSView, height: CGFloat) throws -> Data {
        host.layoutSubtreeIfNeeded()
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        let rows = Int((PartSize.bar * CGFloat(bitmap.pixelsHigh) / height).rounded(.down))
        let data = try #require(bitmap.bitmapData)
        return Data(bytes: data, count: rows * bitmap.bytesPerRow)
    }

    /// A pause, not a wait: lets the view's layout run for fifteen passes.
    private func settle(_ host: NSView) async throws {
        for _ in 0..<15 {
            try await Task.sleep(for: .milliseconds(20))
            host.layoutSubtreeIfNeeded()
        }
    }

    @Test(arguments: [NSSize(width: 1040, height: 700), NSSize(width: 640, height: 420)])
    func theBarStaysWhenTheOpenItemIsPurgedElsewhere(size: NSSize) async throws {
        let rig = try Rig(
            world: [.make("a", state: .trashed), .make("b", state: .trashed)], place: .bin,
            panes: PaneProviders(editor: { _, _ in AnyView(Color.clear) }))
        rig.preferences.itemOpening = .besideList
        rig.model.sync()
        rig.model.open("a")
        let host = NSHostingView(
            rootView: ShellWindow(model: rig.model, homeAttention: { AnyView(EmptyView()) })
                .environment(\.controlActiveState, .key))
        host.appearance = NSAppearance(named: .aqua)
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: true)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.contentView = host
        window.setContentSize(size)
        try await settle(host)
        let before = try strip(of: host, height: host.bounds.height)

        rig.source.world.removeAll { $0.id == "a" }
        rig.source.itemListing("a")?.rows = []
        rig.source.placed.last?.listing.rows = rig.source.world
        try await settle(host)

        #expect(rig.model.page.watcher?.status == .missing)
        #expect(
            host.fittingSize.height <= host.bounds.height,
            "The page asks for \(host.fittingSize.height) points in a window \(host.bounds.height) high.")
        #expect(try strip(of: host, height: host.bounds.height) == before, "The bar moved or changed.")
    }
}
