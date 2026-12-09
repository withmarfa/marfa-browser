import AppKit
import BrowserCore
import BrowserDesign
import SwiftUI
import Testing

import enum Marfa.ItemState

@testable import BrowserShell

/// Draws an item's own window with a made-up item, with no window on the screen.
///
/// It runs only when `BROWSER_SHELL_ITEM_RENDER_DIR` names a folder to write to.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["BROWSER_SHELL_ITEM_RENDER_DIR"] != nil))
@MainActor struct ItemWindowRenderTests {
    @Test(arguments: [ColorScheme.light, .dark])
    func drawsTheWindowOfAnItemInTheBin(colorScheme: ColorScheme) async throws {
        let folder = URL(
            fileURLWithPath: try #require(ProcessInfo.processInfo.environment["BROWSER_SHELL_ITEM_RENDER_DIR"]))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let rig = Rig(world: [.make("a", title: "Lisbon in May", state: .trashed)])
        rig.backend.detail = ItemDetail(properties: ["body": .string("Four nights in Lisbon, 14 to 18 May.")])
        let window = ItemWindowView(
            value: ItemWindowValue(instanceID: rig.backend.instanceID, itemID: "a"), services: rig.model.services,
            backend: rig.backend, setAside: rig.model.setAside, bringBrowserForward: {}
        )
        .frame(width: 760, height: 520)
        .environment(\.colorScheme, colorScheme).environment(\.controlActiveState, .key)
        .environment(\.locale, Locale(identifier: "en_GB"))
        for textSize in RenderTextSize.all {
            let host = NSHostingView(rootView: window.interfaceTextSize(textSize))
            host.appearance = NSAppearance(named: colorScheme == .dark ? .darkAqua : .aqua)
            host.frame = NSRect(x: 0, y: 0, width: 760, height: 520)
            let offscreen = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: true)
            offscreen.contentView = host
            for _ in 0..<15 {
                try await Task.sleep(for: .milliseconds(100))
                host.layoutSubtreeIfNeeded()
            }
            let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            let name = "item-window-bin-\(colorScheme == .dark ? "dark" : "light").png"
            try #require(bitmap.representation(using: .png, properties: [:])).write(
                to: RenderTextSize.url(folder.appending(path: name), at: textSize))
        }
    }
}
