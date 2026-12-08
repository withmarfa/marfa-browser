import AppKit
import SwiftUI
import Testing

@testable import BrowserDesign

/// Lays the heading out in a window that is never shown, and measures its title field at a fixed width.
@MainActor struct ItemHeadingTests {
    private static let twoLines = "048 Every open issue looked at and the queue made clear, and then some more words"
    private static let width: CGFloat = 640

    /// The field shows every line it is sized for, wherever the page puts it: SwiftUI snaps a frame to the pixels.
    @Test(arguments: [0, 0.25, 0.5, 0.75, 1.25])
    func titleFieldFitsEveryLine(offset: CGFloat) throws {
        let host = layOut(heading(Self.twoLines), above: offset)
        let field = try #require(textField(in: host))
        let cell = try #require(field.cell)
        let needed = cell.cellSize(forBounds: NSRect(x: 0, y: 0, width: field.bounds.width, height: 10_000)).height
        #expect(field.frame.height >= needed)
        #expect(field.frame.height < needed + 1)
    }

    /// A second line adds one line to the heading, so nothing blank sits between the title and the line under it.
    @Test func titleFieldAddsOnlyTheLinesItShows() throws {
        let one = layOut(heading("Lisbon in May"), above: 0.5).fittingSize.height
        let two = layOut(heading(Self.twoLines), above: 0.5).fittingSize.height
        let four = layOut(heading(String(repeating: Self.twoLines + " ", count: 3)), above: 0.5).fittingSize.height
        let five = layOut(heading(String(repeating: Self.twoLines + " ", count: 4)), above: 0.5).fittingSize.height
        #expect(two - one == TextStyle.largeTitle.linePoints, "\(one) \(two) \(four) \(five)")
        #expect(four - one == 3 * TextStyle.largeTitle.linePoints)
        #expect(five == four)
    }

    /// The field grows as the title wraps while the person types.
    @Test func titleFieldGrowsWithItsTitle() throws {
        let host = layOut(heading("Lisbon"), above: 0)
        let short = try #require(textField(in: host)).frame.height
        host.rootView = AnyView(VStack(spacing: 0) { heading(Self.twoLines) }.frame(width: Self.width))
        host.layoutSubtreeIfNeeded()
        let field = try #require(textField(in: host))
        #expect(field.frame.height == short + TextStyle.largeTitle.linePoints, "\(short) \(field.frame)")
        #expect(field.stringValue == Self.twoLines)
    }

    /// The read-only title wraps to every line it needs, with nothing blank under it.
    @Test func readOnlyTitleWraps() {
        let one = layOut(ItemHeading(Text(verbatim: "Lisbon in May"), line: Text(verbatim: "Recorded")), above: 0.5)
        let two = layOut(ItemHeading(Text(verbatim: Self.twoLines), line: Text(verbatim: "Recorded")), above: 0.5)
        let added = two.fittingSize.height - one.fittingSize.height
        #expect(abs(added - TextStyle.largeTitle.linePoints) <= 1)
    }

    private func heading(_ title: String) -> ItemHeading<EmptyView> {
        ItemHeading(title: .constant(title), placeholder: "Title", line: Text(verbatim: "Edited today at 09:14"))
    }

    private func layOut(_ view: some View, above offset: CGFloat) -> NSHostingView<AnyView> {
        let host = NSHostingView(
            rootView: AnyView(
                VStack(spacing: 0) {
                    Color.clear.frame(height: offset)
                    view
                }
                .frame(width: Self.width)))
        host.frame = NSRect(origin: .zero, size: host.fittingSize)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: true)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        return host
    }

    private func textField(in view: NSView) -> NSTextField? {
        if let field = view as? NSTextField { return field }
        return view.subviews.lazy.compactMap { textField(in: $0) }.first
    }
}
