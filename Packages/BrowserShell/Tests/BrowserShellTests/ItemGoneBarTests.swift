import AppKit
import BrowserCore
import BrowserDesign
import SwiftUI
import Testing

import enum Marfa.Completeness

@testable import BrowserShell

/// The window's bar stays where it is in every state of the item page.
///
/// Each state is drawn in a window that is made and never shown, and the strip the bar takes at the top is compared
/// with the strip of the same window showing an item that is there. Opening an item is a step of the history, so the
/// bar of a window with an item open is not that of the list.
@MainActor
struct ItemGoneBarTests {
    private enum State: CaseIterable {
        case present, inBin, gone, notHereYet
    }

    private func strip(_ state: State, size: NSSize) async throws -> Data {
        let id = "a"
        let world: [ItemRow] =
            switch state {
            case .present: [.make(id)]
            case .inBin: [.make(id, state: .trashed)]
            case .gone, .notHereYet: [.make("other")]
            }
        let rig = Rig(world: world, place: .allItems, panes: PaneProviders(editor: { _, _ in AnyView(Color.clear) }))
        rig.model.sync()
        rig.model.open(id)
        if state == .notHereYet { rig.source.itemListing(id)?.completeness = .partial }
        let host = NSHostingView(
            rootView: GlassEffectContainer { PageView(model: rig.model, homeAttention: { AnyView(EmptyView()) }) }
                .frame(width: size.width, height: size.height)
                .environment(\.controlActiveState, .key))
        host.appearance = NSAppearance(named: .aqua)
        host.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: true)
        window.contentView = host
        for _ in 0..<10 {
            try await Task.sleep(for: .milliseconds(20))
            host.layoutSubtreeIfNeeded()
        }
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        let rows = Int((PartSize.bar * CGFloat(bitmap.pixelsHigh) / size.height).rounded(.down))
        let data = try #require(bitmap.bitmapData)
        return Data(bytes: data, count: rows * bitmap.bytesPerRow)
    }

    @Test(arguments: [NSSize(width: 1040, height: 700), NSSize(width: 640, height: 420)])
    func theBarStaysAtTheTopOfTheWindowWhateverTheItemPageSays(size: NSSize) async throws {
        let there = try await strip(.present, size: size)
        for state in State.allCases {
            let other = try await strip(state, size: size)
            #expect(other == there, "The bar moved or changed while the item page was \(state).")
        }
    }
}
