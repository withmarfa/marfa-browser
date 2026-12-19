import AppKit
import SwiftUI
import TestSupport
import Testing

@testable import BrowserDesign

/// Where a ``Desk`` puts its sheets, read from the frames they are laid out in, in a window that is never shown.
@MainActor @Suite struct DeskTests {
    private let size = CGSize(width: 800, height: 400)

    /// The page's leading edge on the desk, with the column before it shown or hidden.
    private func pageEdge(columnHidden: Bool, bar: WindowBar) -> CGFloat {
        let edge = EdgeBox()
        let desk = Desk {
            PageSheet(width: columnHidden ? nil : 200, isHidden: columnHidden) { Color.clear }
            PageSheet {
                Color.clear.onGeometryChange(for: CGFloat.self, of: { $0.frame(in: .named("desk")).minX }) {
                    edge.x = $0
                }
            }
        }
        .coordinateSpace(.named("desk"))
        .environment(\.windowBar, bar)
        OffscreenHost(desk, in: .light, size: size).layout()
        return edge.x
    }

    @Test func aPageBesideAHiddenListStandsWhereAPageAloneDoes() {
        #expect(pageEdge(columnHidden: true, bar: .standard) == Spacing.sheetInset)
        #expect(pageEdge(columnHidden: true, bar: .native) == 0)
    }

    @Test func aPageBesideAShownListStandsOneSpacingFromIt() {
        #expect(pageEdge(columnHidden: false, bar: .standard) == Spacing.sheetInset * 2 + 200)
        #expect(pageEdge(columnHidden: false, bar: .native) == Spacing.hairline + 200)
    }

    private final class EdgeBox {
        var x: CGFloat = -1
    }
}
