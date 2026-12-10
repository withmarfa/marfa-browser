import AppKit
import BrowserCore
import Foundation
import TestSupport
import Testing

@testable import ItemEditor

/// An editor that is leaving its item takes no more typing while it saves, so nothing typed then is left unsaved.
///
/// The web views here are never shown.
@MainActor
struct EditorModelLeavingTests {
    @Test func anEditorTakesNoTypingFromTheMomentItStartsToLeave() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let folder = try #require(ItemEditor.pageFolder)
        let document = FakeDocument(item())
        let model = EditorModel(
            folder: folder, document: document, unsavedText: UnsavedText(), links: NoLinks(),
            navigation: NavigationHub(), rescue: scratch.rescue, preferences: try untouchedPreferences())
        await model.start()
        let page = model.controller.webView
        page.frame = NSRect(x: 0, y: 0, width: 100, height: 100)
        #expect(page.acceptsFirstResponder)
        #expect(page.hitTest(NSPoint(x: 1, y: 1)) != nil)
        #expect(!page.registeredDraggedTypes.isEmpty)
        model.session.title = "Typed"
        document.pause = .milliseconds(300)

        let leaving = Task { await model.stop() }
        await Task.yield()

        #expect(!page.acceptsFirstResponder, "The page can no longer take the keyboard.")
        #expect(page.hitTest(NSPoint(x: 1, y: 1)) == nil, "Clicks pass the page by.")
        #expect(page.registeredDraggedTypes.isEmpty, "Nothing can be dropped into the page.")
        #expect(model.leaving, "The title field and the formatting bar are disabled.")
        await leaving.value
        #expect(document.current?.title == "Typed")
    }

    @Test func aSecondStopWaitsForTheFirstToSave() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let folder = try #require(ItemEditor.pageFolder)
        let document = FakeDocument(item())
        let model = EditorModel(
            folder: folder, document: document, unsavedText: UnsavedText(), links: NoLinks(),
            navigation: NavigationHub(), rescue: scratch.rescue, preferences: try untouchedPreferences())
        await model.start()
        model.session.title = "Typed"
        document.pause = .milliseconds(300)

        let first = Task { await model.stop() }
        #expect(await eventually { document.saves.count == 1 })
        await model.stop()

        #expect(document.current?.title == "Typed", "The second stop returns only once the text is saved.")
        await first.value
        #expect(document.saves.count == 1)
    }
}
