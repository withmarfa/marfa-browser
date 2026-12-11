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
        let held = Gate()
        document.answerGate = held

        let leaving = Task { await model.stop() }
        try await reach { document.saves.count == 1 }

        #expect(!page.acceptsFirstResponder, "The page can no longer take the keyboard.")
        #expect(page.hitTest(NSPoint(x: 1, y: 1)) == nil, "Clicks pass the page by.")
        #expect(page.registeredDraggedTypes.isEmpty, "Nothing can be dropped into the page.")
        #expect(model.leaving, "The title field and the formatting bar are disabled.")
        held.open()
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
        let held = Gate()
        document.answerGate = held

        let first = Task { await model.stop() }
        try await reach { document.saves.count == 1 }
        var started = false
        var returned = false
        let second = Task {
            started = true
            await model.stop()
            returned = true
        }
        // The second stop runs to its wait in the turn that sets `started`.
        try await reach { started }
        #expect(!returned, "The second stop waits while the first save is out.")

        held.open()
        await second.value
        #expect(returned)
        await first.value
        #expect(document.current?.title == "Typed")
        #expect(document.saves.count == 1)
    }

    @Test func aPictureThatComesAsTheEditorLeavesIsRefusedAndThePasteTellsOfItsEarlierPicturesWithTheirEmbeds()
        async throws
    {
        let scratch = Scratch()
        defer { scratch.remove() }
        let told = EditorClosingTests.Told()
        let model = EditorModel(
            folder: try #require(ItemEditor.pageFolder), document: FakeDocument(item()), unsavedText: UnsavedText(),
            links: NoLinks(), navigation: NavigationHub(), rescue: scratch.rescue,
            preferences: try untouchedPreferences(), reports: told.reporting)
        await model.start()
        await model.stop()

        let answer = await model.importPicture(
            Data("x".utf8), mimeType: "image/png", name: "b.png",
            earlier: [PlacedPicture(reference: "a.png", alt: "a [1].png")])
        #expect(answer["refused"] as? Bool == true)
        await told.reporting.answered()
        #expect(told.reports.count == 1)
        let report = try #require(told.reports.first)
        #expect(sameBytes(report.text, "![a \\[1\\].png](a.png)"))
        #expect(report.failures.map(\.reason) == [EditorPictures.closedFirst(1)])
    }
}
