import AppKit
import SwiftUI
import TestSupport
import Testing

@testable import BrowserDesign

/// Where `bottomBar(_:)` puts a bar on its page, read from what is drawn in a window that is never shown.
@MainActor @Suite struct BottomBarPlaceTests {
    private let page = CGSize(width: 600, height: 300)

    /// The box of the bar's own surface on the page, in points from the page's top left.
    private func drawn(folded: Bool, panelRoom: CGFloat = 0) throws -> CGRect {
        try drawn(
            Color.clear
                .frame(width: page.width, height: page.height)
                // Inside a view of its own and under a modifier, as a page's bar is.
                .bottomBar { Player(isFolded: folded).disabled(false) }
                .environment(\.floatingPanelRoom, panelRoom))
    }

    private func drawn(_ view: some View) throws -> CGRect {
        let bitmap = try OffscreenHost(view, in: .light, size: page).bitmap()
        let scale = CGFloat(bitmap.pixelsWide) / page.width
        var left = Int.max
        var right = -1
        var top = Int.max
        var bottom = -1
        // The surface is solid; its shadow around it is faint.
        for y in 0..<bitmap.pixelsHigh {
            for x in 0..<bitmap.pixelsWide where (bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.9 {
                left = min(left, x)
                right = max(right, x)
                top = min(top, y)
                bottom = max(bottom, y)
            }
        }
        try #require(right >= 0, "No bar was drawn.")
        return CGRect(
            x: CGFloat(left) / scale, y: CGFloat(top) / scale, width: CGFloat(right - left + 1) / scale,
            height: CGFloat(bottom - top + 1) / scale)
    }

    private struct Player: View {
        let isFolded: Bool

        var body: some View {
            BottomBar(isFolded: .constant(isFolded)) {
                BarButton(.skipBack, .skipBack) {}
                BarButton(.play, .play, role: .main) {}
                BarButton(.skipForward, .skipForward) {}
            } folded: {
                BarButton(.play, .play, role: .main, iconSize: IconSize.mark) {}
            }
        }
    }

    @Test func anOpenBarSitsInTheMiddleAboveThePagesFoot() throws {
        let bar = try drawn(folded: false)
        #expect(abs(bar.midX - page.width / 2) <= 1)
        #expect(abs(page.height - bar.maxY - PartSize.bottomBarLift) <= 1)
        #expect(abs(bar.height - PartSize.bottomBar) <= 1)
    }

    @Test func aFoldedBarTucksIntoThePagesBottomTrailingCorner() throws {
        let bar = try drawn(folded: true)
        #expect(abs(page.width - bar.maxX - Spacing.step16) <= 1, "It ends \(page.width - bar.maxX) from the side.")
        #expect(abs(page.height - bar.maxY - Spacing.step16) <= 1, "It ends \(page.height - bar.maxY) from the foot.")
        #expect(abs(bar.height - PartSize.bottomBarFolded) <= 1)
    }

    @Test func aFoldedBarSitsClearOfAFloatingPanel() throws {
        let room = PartSize.panel + Spacing.step8
        let bar = try drawn(folded: true, panelRoom: room)
        #expect(abs(page.width - bar.maxX - Spacing.step16 - room) <= 1)
    }

    @Test func aPageClearOfAFloatingPanelLaysItsOpenBarOutInTheRoomThePanelLeaves() throws {
        let bar = try drawn(
            Color.clear
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .bottomBar { Player(isFolded: false).disabled(false) }
                .clearOfFloatingPanel()
                // The panel is drawn clear, so only the bar is measured.
                .floatingPanel(isShown: true) { Color.clear.frame(width: PartSize.panel) }
                .frame(width: page.width, height: page.height))
        let room = page.width - PartSize.panel - Spacing.step8
        #expect(abs(bar.midX - room / 2) <= 1, "The bar is centred at \(bar.midX), not in the \(room) left.")
    }

    @Test func anOpenBarKeepsItsPlaceUnderAFloatingPanel() throws {
        let bar = try drawn(folded: false, panelRoom: PartSize.panel + Spacing.step8)
        #expect(abs(bar.midX - page.width / 2) <= 1)
    }
}
