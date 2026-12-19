import AppKit
import BrowserCore
import SwiftUI
import TestSupport
import Testing

@testable import BrowserShell

/// An item page that opens while the window itself holds the keyboard gives it to the page, so the menu bar acts on
/// the window before a click in it.
@MainActor struct ItemPageKeyboardTests {
    @MainActor @Observable final class Shown {
        var isOpen = false
    }

    struct Host: View {
        let shown: Shown

        var body: some View {
            if shown.isOpen {
                ItemPageHarness.make(title: "Reading log", type: "core.table", table: TablePage(columns: [], rows: []))
            } else {
                Color.clear
            }
        }
    }

    @Test func aPageTakesTheKeyboardTheWindowHolds() async throws {
        let shown = Shown()
        let tree = AccessibilityTree(Host(shown: shown), size: CGSize(width: 800, height: 600))
        defer { tree.close() }
        let window = try #require(tree.window)
        window.makeFirstResponder(nil)
        #expect(window.firstResponder === window)
        shown.isOpen = true
        try await tree.settle(until: { window.firstResponder === tree.host })
    }
}
