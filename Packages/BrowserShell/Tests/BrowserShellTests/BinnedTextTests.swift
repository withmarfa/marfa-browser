import AppKit
import BrowserCore
import BrowserDesign
import Marfa
import SwiftUI
import TestSupport
import Testing

import enum Marfa.ItemState

@testable import BrowserShell

/// The title and text of an item opened in the Bin.
@MainActor
struct BinnedTextTests {
    /// Text that a trim, a normalising or a line-ending change would alter.
    private static let awkward = "\r\n  Café\u{301} plan\t\n\n- one  \r\n- two\n\n\n"

    private func read(
        _ backend: FakeBackend, type: String = "core.note", id: String = "x"
    ) async -> BinnedTextModel.State {
        let model = BinnedTextModel()
        await model.read(id, type: type, forms: backend, reader: backend)
        return model.state
    }

    @Test func theTextIsReadFromTheFieldTheTypeNamesAndKeptByteForByte() async {
        let backend = FakeBackend()
        backend.forms["core.note"] = NewItemForm(type: "core.note", bodyField: "body")
        backend.details["x"] = ItemDetail(properties: ["body": .string(Self.awkward)])

        let state = await read(backend)

        #expect(state == .text(Self.awkward))
        #expect(backend.detailAsked.map(\.properties) == [["body"]])
    }

    @Test func aTypeWhoseTextHasAnotherNameIsReadFromThat() async {
        let backend = FakeBackend()
        backend.forms["app.task"] = NewItemForm(type: "app.task", bodyField: "notes")
        backend.details["x"] = ItemDetail(properties: ["notes": .string("Call Ana"), "body": .string("not this")])

        #expect(await read(backend, type: "app.task") == .text("Call Ana"))
        #expect(backend.detailAsked.map(\.properties) == [["notes"]])
    }

    @Test func anItemWithNoTextOrNoTextFieldHasNoText() async {
        let backend = FakeBackend()
        backend.forms["core.note"] = NewItemForm(type: "core.note", bodyField: "body")
        backend.forms["app.thing"] = NewItemForm(type: "app.thing", bodyField: nil)
        backend.details["x"] = ItemDetail(properties: [:])

        #expect(await read(backend) == .text(nil))
        #expect(await read(backend, type: "app.thing") == .text(nil))
        #expect(backend.detailAsked.map(\.properties) == [["body"], []])
    }

    @Test func anItemTheCopyDoesNotHoldSaysSo() async {
        let backend = FakeBackend()
        #expect(await read(backend) == .notHere)
    }

    @Test func aReadThatFailsSaysSoAndNeverSaysTheItemIsNotHere() async {
        let failing = FakeBackend()
        failing.detailFails = true
        failing.details["x"] = ItemDetail(properties: ["body": .string("a")])
        #expect(await read(failing) == .unreadable)

        let unknownType = FakeBackend()
        unknownType.formError = FakeFailure()
        #expect(await read(unknownType) == .unreadable)
    }

    @Test func aReadThatWasCancelledChangesNothing() async {
        let backend = FakeBackend()
        backend.details["x"] = ItemDetail(properties: ["body": .string("a")])
        let model = BinnedTextModel()
        let task = Task { await model.read("x", type: "core.note", forms: backend, reader: backend) }
        task.cancel()
        await task.value
        #expect(model.state == .reading)
    }

    // MARK: The page

    private func editable(_ view: NSView) -> Bool {
        if let field = view as? NSTextField, field.isEditable { return true }
        if let text = view as? NSTextView, text.isEditable { return true }
        return view.subviews.contains(where: editable)
    }

    /// A window, never shown, holding the page of the binned item `x` whose text is `body`.
    private func page(
        _ body: String, editorsMade: (() -> Void)? = nil
    ) -> (NSHostingView<ItemPageView>, FakeBackend) {
        let backend = FakeBackend()
        backend.details["x"] = ItemDetail(properties: ["body": .string(body)])
        let source = FakeSource()
        source.world = [.make("x", title: "Lisbon in May", state: .trashed)]
        let panes = PaneProviders(editor: { _, _ in
            editorsMade?()
            return AnyView(EmptyView())
        })
        let unsaved = UnsavedText()
        let context = ItemPageContext(
            panes: panes, files: backend, reader: backend, forms: backend,
            types: TypeNames([TypeEntry(id: "core.note", label: "Note", plural: "Notes")]),
            actions: ItemPageActions(
                close: {}, restore: {}, setTier: { _ in }, setArchived: { _ in }, setFavourite: { _ in true },
                openItem: nil, copyLink: {}, openInWindow: nil, moveToBin: nil),
            editing: PanelEditing(
                backend: backend,
                properties: PropertyEditModel(
                    editing: backend, unsaved: unsaved, setAside: SetAsideChanges(editing: backend, unsaved: unsaved)),
                unsaved: unsaved),
            webPictures: .ask)
        let host = NSHostingView(
            rootView: ItemPageView(
                watcher: ItemWatcher(itemID: "x", source: source), context: context, besideList: false,
                panelShown: .constant(false), tagPickerShown: .constant(false))
        )
        host.frame = NSRect(x: 0, y: 0, width: 800, height: 600)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: true)
        window.contentView = host
        return (host, backend)
    }

    private func textView(in view: NSView) -> NSTextView? {
        if let text = view as? NSTextView { return text }
        return view.subviews.lazy.compactMap(textView(in:)).first
    }

    @Test func anItemOpenedFromTheBinReadsItsTextAndHasNoEditorOrFieldToTypeInto() async throws {
        var editorsMade = 0
        let (host, backend) = page("Four nights in Lisbon.") { editorsMade += 1 }

        // The page reads the text of the binned item, and draws it with no editor and nothing to type into.
        try await reach {
            host.layoutSubtreeIfNeeded()
            return backend.detailAsked.contains { $0.id == "x" && $0.properties == ["body"] }
        }
        try await reach {
            host.layoutSubtreeIfNeeded()
            return textView(in: host)?.string == "Four nights in Lisbon."
        }

        #expect(editorsMade == 0)
        #expect(!editable(host))
        #expect(textView(in: host)?.string == "Four nights in Lisbon.")
    }

    @Test func aTextOfThreeHundredKilobytesShowsAtOnceInATextViewThatSelectsAndCopiesItExactly() async throws {
        let body =
            Self.awkward + String(repeating: "A line of a long note, with words to wrap onto more.\n", count: 6_000)
        #expect(body.utf8.count > 300_000)
        let (host, _) = page(body)

        try await reach {
            host.layoutSubtreeIfNeeded()
            return textView(in: host)?.string.isEmpty == false
        }
        let view = try #require(textView(in: host))

        #expect(view.string.utf8.elementsEqual(body.utf8))
        #expect(view.isSelectable)
        #expect(!view.isEditable)
        view.selectAll(nil)
        let copied = (view.string as NSString).substring(with: view.selectedRange())
        #expect(copied.utf8.elementsEqual(body.utf8))
        // Only the lines that are scrolled to are laid out, so the first screen of text is drawn with no wait.
        #expect(view.visibleRect.height > 0)
    }
}
