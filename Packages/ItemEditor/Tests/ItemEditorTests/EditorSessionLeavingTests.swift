import BrowserCore
import Foundation
import Testing

@testable import ItemEditor

/// Leaving an item, by showing another, closing its window or signing out, never loses its text or leaves the person
/// without a word about where it went.
@MainActor
struct EditorSessionLeavingTests {
    @Test func textTypedWhileLeavingAnItemIsSavedBeforeTheEditorGoes() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item(title: "Plan", body: "Old"))
        let unsaved = UnsavedText()
        let editor = session(document, unsavedText: unsaved, rescue: scratch.rescue)
        await editor.start()
        editor.bodyEdited("Typed body")
        document.pause = .milliseconds(400)

        let leaving = Task { await editor.stop() }
        #expect(await eventually { document.saves.count == 1 })
        // The old editor is still on screen while its last save is out.
        editor.title = "Typed title"
        await leaving.value

        #expect(document.current?.body == "Typed body")
        #expect(document.current?.title == "Typed title", "Text typed while leaving is saved too.")
        #expect(scratch.files.isEmpty)
        #expect(unsaved.count == 0)
    }

    @Test func textThatReachesTheSessionAfterItStoppedStaysRegisteredUntilItIsSaved() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item(title: "Plan", body: "Old"))
        let unsaved = UnsavedText()
        let editor = session(document, unsavedText: unsaved, rescue: scratch.rescue)
        await editor.start()
        await editor.stop()
        #expect(unsaved.count == 0)

        // A report the page sent before it was let go.
        editor.bodyEdited("Arrived late")

        #expect(unsaved.count == 1)
        #expect(await unsaved.flushAll().canProceed)
        #expect(document.current?.body == "Arrived late")
        #expect(unsaved.count == 0)
    }

    @Test func flushingOnePartLeavesTheOtherPartsPendingSaveInPlace() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item(title: "Plan", body: "Old"))
        let editor = EditorSession(document: document, rescue: scratch.rescue, saveDelay: .milliseconds(50))
        await editor.start()

        editor.title = "Renamed"
        #expect(await editor.flush(.body) == .nothingToSave)

        #expect(await eventually { document.current?.title == "Renamed" }, "The title still saves on its pause.")
    }

    @Test func leavingAnItemWhoseTextCouldNotBeSavedKeepsItInAFileAndSaysWhereOnTheNextQuit() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item())
        document.answer = .failure
        let unsaved = UnsavedText()
        let editor = session(document, unsavedText: unsaved, rescue: scratch.rescue)
        await editor.start()
        editor.title = "Typed title"
        editor.bodyEdited("Typed body")

        await editor.stop()

        #expect(scratch.texts == ["Typed body", "Typed title"])
        #expect(unsaved.count == 2, "No one has told the person where the text is yet.")
        let report = await unsaved.flushAll()
        #expect(report.failures.map(\.name) == ["Text", "Title"])
        for (failure, file) in zip(report.failures, scratch.files) {
            #expect(failure.reason.contains(file.path), "The report says where the text is.")
        }
        #expect(await unsaved.flushAll().canProceed, "Once told, the person is not held up again.")
        #expect(unsaved.count == 0)
        #expect(scratch.texts == ["Typed body", "Typed title"])
    }

    @Test func aRefusalFoundWhileLeavingIsReportedOnceWithItsFileAndThenLetsTheQuitGo() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item())
        document.answer = .refused("Your Marfa won’t take this change.")
        let unsaved = UnsavedText()
        let editor = session(document, unsavedText: unsaved, rescue: scratch.rescue)
        await editor.start()
        editor.bodyEdited("Typed body")

        await editor.stop()

        #expect(scratch.texts == ["Typed body"])
        #expect(unsaved.count == 1)
        let report = await unsaved.flushAll()
        let file = try #require(scratch.files.first)
        #expect(report.failures.map(\.name) == ["Text"])
        #expect(report.failures.first?.reason.contains("Your Marfa won’t take this change.") == true)
        #expect(report.failures.first?.reason.contains(file.path) == true)
        #expect(await unsaved.flushAll().canProceed)
        #expect(unsaved.count == 0)
        #expect(scratch.texts == ["Typed body"])
    }

    @Test func aRefusalTheEditorAlreadyReportedLetsItGoAtOnce() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item())
        document.answer = .refused("Your Marfa won’t take this change.")
        let unsaved = UnsavedText()
        let editor = session(document, unsavedText: unsaved, rescue: scratch.rescue)
        await editor.start()
        editor.bodyEdited("Typed body")
        #expect(!(await unsaved.flushAll().canProceed), "A window close reports the refusal.")

        await editor.stop()

        #expect(unsaved.count == 0)
        #expect(scratch.texts == ["Typed body"])
    }

    @Test func aPageThatCannotHandItsTextOverWhileLeavingIsReportedOnTheNextQuit() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item())
        let unsaved = UnsavedText()
        let editor = session(document, unsavedText: unsaved, rescue: scratch.rescue)
        let page = FakePage()
        await editor.start()
        editor.attach(page)
        editor.bodyEdited("Typed text")
        page.held = .failed("The page did not answer.")

        await editor.stop()
        editor.detach(page)

        #expect(scratch.texts == ["Typed text"])
        let report = await unsaved.flushAll()
        #expect(report.failures.map(\.name) == ["Text"])
        #expect(report.failures.first?.reason.contains("The page did not answer.") == true)
        #expect(await unsaved.flushAll().canProceed)
        #expect(unsaved.count == 0)
    }

    @Test func leavingAnItemWhoseTextCouldNotBeSavedOrKeptStaysRegisteredSoAQuitStillAsks() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item())
        document.answer = .failure
        let unsaved = UnsavedText()
        do {
            let editor = session(document, unsavedText: unsaved, rescue: scratch.blocked)
            await editor.start()
            editor.bodyEdited("Typed body")
            await editor.stop()
        }

        #expect(unsaved.count == 1, "The body is still registered, though its editor is gone.")
        let report = await unsaved.flushAll()
        #expect(report.failures.map(\.name) == ["Text"])

        document.answer = .server
        #expect(await unsaved.flushAll().canProceed)
        #expect(document.current?.body == "Typed body")
        #expect(unsaved.count == 0)
    }
}
