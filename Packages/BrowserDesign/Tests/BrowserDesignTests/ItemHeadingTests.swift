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

    /// A SwiftUI update while an input method composes leaves the composition alone, and only committed text reaches
    /// the binding.
    @Test func titleFieldKeepsComposedInput() throws {
        let title = Title("")
        let (host, editor) = try editing(title)
        editor.insertText("x", replacementRange: Self.noRange)
        editor.setMarkedText("k", selectedRange: NSRange(location: 1, length: 0), replacementRange: Self.noRange)
        #expect(title.value == "x")
        update(host, title)
        #expect(editor.hasMarkedText())
        #expect(title.value == "x")
        update(host, title)
        editor.setMarkedText("か", selectedRange: NSRange(location: 1, length: 0), replacementRange: Self.noRange)
        editor.insertText("漢", replacementRange: Self.noRange)
        let field = try #require(textField(in: host))
        #expect(field.stringValue == "x漢")
        #expect(title.value == "x漢")
    }

    /// A title that differs from the field's only in how a character is composed is a different title, and shows.
    @Test func titleFieldShowsNewBytes() throws {
        let composed = "caf\u{E9}"
        let decomposed = "cafe\u{301}"
        let title = Title(composed)
        let host = hosted(title)
        let field = try #require(textField(in: host))
        #expect(Array(field.stringValue.utf8) == Array(composed.utf8))
        title.value = decomposed
        update(host, title)
        #expect(textField(in: host) === field)
        #expect(Array(field.stringValue.utf8) == Array(decomposed.utf8))
    }

    /// Undo and redo in the field reach the binding.
    @Test func titleFieldUndoReachesBinding() throws {
        let title = Title("")
        let (_, editor) = try editing(title)
        editor.insertText("abc", replacementRange: Self.noRange)
        #expect(title.value == "abc")
        let undo = try #require(editor.undoManager)
        #expect(undo.canUndo)
        undo.undo()
        #expect(editor.string != "abc")
        #expect(title.value == editor.string)
        undo.redo()
        #expect(editor.string == "abc")
        #expect(title.value == "abc")
    }

    private static let noRange = NSRange(location: NSNotFound, length: 0)

    /// A title the tests change and read, as a page's model holds it.
    private final class Title {
        var value: String
        init(_ value: String) { self.value = value }
    }

    private func editable(_ title: Title) -> AnyView {
        AnyView(
            ItemHeading(
                title: Binding(get: { title.value }, set: { title.value = $0 }), placeholder: "Title"
            )
            .frame(width: Self.width))
    }

    /// Lays out an editable heading in a window that is never shown.
    private func hosted(_ title: Title) -> NSHostingView<AnyView> {
        let host = NSHostingView(rootView: editable(title))
        host.frame = NSRect(origin: .zero, size: host.fittingSize)
        let window = NSWindow(contentRect: host.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        return host
    }

    /// Gives the heading the title as it is now, as SwiftUI does after the binding changes.
    private func update(_ host: NSHostingView<AnyView>, _ title: Title) {
        host.rootView = editable(title)
        host.layoutSubtreeIfNeeded()
    }

    /// Lays out an editable heading and starts editing its title, returning the field editor.
    private func editing(_ title: Title) throws -> (NSHostingView<AnyView>, NSTextView) {
        let host = hosted(title)
        let field = try #require(textField(in: host))
        #expect(field.window?.makeFirstResponder(field) == true)
        let editor = try #require(field.currentEditor() as? NSTextView)
        return (host, editor)
    }

    /// A page that locks its title, as a new item's does at Add, is told where the caret was, so the page that takes
    /// its place can put it back.
    @Test func aTitleDisabledWhileItHasTheKeyboardSaysWhereItsCaretWas() throws {
        let title = Title("Lisbon in May")
        var caret: Range<Int>?
        func heading(isLocked: Bool) -> AnyView {
            AnyView(
                ItemHeading(
                    title: Binding(get: { title.value }, set: { title.value = $0 }), placeholder: "Title",
                    onLock: { caret = $0 }
                )
                .disabled(isLocked)
                .frame(width: Self.width))
        }
        let host = NSHostingView(rootView: heading(isLocked: false))
        host.frame = NSRect(origin: .zero, size: host.fittingSize)
        let window = NSWindow(contentRect: host.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        let field = try #require(textField(in: host))
        #expect(window.makeFirstResponder(field))
        let editor = try #require(field.currentEditor() as? NSTextView)
        editor.setSelectedRange(NSRange(location: 7, length: 2))
        #expect(caret == nil)

        host.rootView = heading(isLocked: true)
        host.layoutSubtreeIfNeeded()

        #expect(caret == 7..<9)
        #expect(try #require(textField(in: host)).currentEditor() == nil, "The locked field gave the keyboard up.")
        #expect(title.value == "Lisbon in May")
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
