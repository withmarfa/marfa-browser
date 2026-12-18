import AppKit
import SwiftUI
import TestSupport
import Testing

@testable import BrowserDesign

/// A page's head, and a row of Your Marfa's tables, draw their commands as a command is drawn anywhere else: the same
/// fill at rest, and in a head at the large size.
@MainActor
struct PageHeadTests {
    private static let width: CGFloat = 400

    @Test(arguments: [ColorScheme.light, .dark])
    func aHeadsCommandIsFilledAsABareOne(in scheme: ColorScheme) throws {
        let bare = try capsule(of: CommandButton(action: {}) { Text(verbatim: "New") }, in: scheme)
        let marfa = try capsule(
            of: MarfaHead(Text(verbatim: "Types")) { CommandButton(action: {}) { Text(verbatim: "New") } }, in: scheme)
        let page = try capsule(
            of: PageTitle(Text(verbatim: "Bin")) { CommandButton(action: {}) { Text(verbatim: "New") } }, in: scheme)
        #expect(marfa.fill == bare.fill)
        #expect(page.fill == bare.fill)
    }

    /// A row's words take the text colour, and its buttons do not: a bordered button built on that colour looks pressed.
    @Test(arguments: [ColorScheme.light, .dark])
    func aRowsButtonIsFilledAsABareOne(in scheme: ColorScheme) throws {
        struct Row: Identifiable {
            let id = "a"
        }
        let small = { CommandButton(isSmall: true, action: {}, label: { Text(verbatim: "Run Now") }) }
        let bare = try capsule(of: small(), in: scheme)
        let table = OwnerTable(
            nameTitle: Text(verbatim: "Job"), columns: [], rows: [Row()], selection: .constant(nil),
            actionRoom: .reserved(PartSize.tableActions), showsActionsAlways: true,
            title: { _ in Text(verbatim: "Audit") }, cell: { _, _ in EmptyView() }, actions: { _ in small() })
        #expect(try capsule(of: table, in: scheme).fill == bare.fill)
    }

    @Test func aHeadsCommandIsLargeAndEndsOnItsEdge() throws {
        let small = CommandButton(isSmall: true, action: {}, label: { Text(verbatim: "New") })
        let marfa = try capsule(of: MarfaHead(Text(verbatim: "Types")) { small }, in: .light)
        let page = try capsule(of: PageTitle(Text(verbatim: "Bin")) { small }, in: .light)
        #expect(abs(marfa.frame.height - 28) <= 1)
        #expect(abs(page.frame.height - 28) <= 1)
        #expect(abs(marfa.frame.maxX - (Self.width - Spacing.textEdge)) <= 1)
        #expect(abs(page.frame.maxX - Self.width) <= 1)
    }

    /// The head ends at its last line, so the page's section gap is the only room between it and the first section.
    @Test func aHeadKeepsNoRoomUnderItsLastLine() {
        func height(_ view: some View) -> CGFloat {
            NSHostingView(rootView: view.frame(width: Self.width)).fittingSize.height
        }
        let head = height(MarfaHead(Text(verbatim: "Types")) { EmptyView() })
        let title = height(PageTitle(Text(verbatim: "Types"), bottomSpace: 0))
        #expect(head == title)
    }

    /// The commonest colour that is not the page's, and the points it covers.
    private func capsule(of view: some View, in scheme: ColorScheme) throws -> (fill: UInt32, frame: CGRect) {
        let bitmap = try OffscreenHost(
            view.frame(width: Self.width).background(DesignColor.sheet), in: scheme
        ).bitmap()
        let scale = CGFloat(bitmap.pixelsWide) / Self.width
        func rgb(_ x: Int, _ y: Int) -> UInt32 {
            guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { return 0 }
            let parts = [color.redComponent, color.greenComponent, color.blueComponent]
            return parts.reduce(0) { $0 << 8 | UInt32(($1 * 255).rounded()) }
        }
        let page = rgb(0, 0)
        var counts: [UInt32: Int] = [:]
        for y in 0..<bitmap.pixelsHigh {
            for x in 0..<bitmap.pixelsWide {
                let color = rgb(x, y)
                if color != page { counts[color, default: 0] += 1 }
            }
        }
        let fill = try #require(counts.max { $0.value < $1.value }?.key, "Nothing was drawn.")
        var box = (left: Int.max, right: -1, top: Int.max, bottom: -1)
        for y in 0..<bitmap.pixelsHigh {
            for x in 0..<bitmap.pixelsWide where rgb(x, y) == fill {
                box = (min(box.left, x), max(box.right, x), min(box.top, y), max(box.bottom, y))
            }
        }
        return (
            fill,
            CGRect(
                x: CGFloat(box.left) / scale, y: CGFloat(box.top) / scale,
                width: CGFloat(box.right - box.left + 1) / scale, height: CGFloat(box.bottom - box.top + 1) / scale)
        )
    }
}
