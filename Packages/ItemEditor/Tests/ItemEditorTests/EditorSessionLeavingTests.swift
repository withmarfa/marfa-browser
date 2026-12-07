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

    @Test func textThatReachesTheSessionAfterItStoppedIsKeptInAFileAndReportedOnce() async throws {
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
        let report = await unsaved.flushAll()
        let file = try #require(scratch.files.first)
        #expect(report.failures.map(\.name) == ["Text in “Plan”"])
        #expect(report.failures.first?.reason.contains(file.path) == true)
        #expect(document.saves.isEmpty, "A stopped session sends nothing.")
        #expect(scratch.texts == ["Arrived late"])
        #expect(await unsaved.flushAll().canProceed)
        #expect(unsaved.count == 0)
    }

    @Test func aFieldLeftRegisteredAfterItsEditorClosedNeverSendsOverANewerSave() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item(title: "Plan", body: "Old"))
        let unsaved = UnsavedText()
        let first = session(document, unsavedText: unsaved, rescue: scratch.rescue)
        await first.start()
        first.title = "First try"
        document.answer = .failure
        await first.stop()
        #expect(unsaved.count == 1)

        document.answer = .server
        let again = session(document, unsavedText: unsaved, rescue: scratch.rescue)
        await again.start()
        again.title = "Newer title"
        await again.save()
        #expect(document.current?.title == "Newer title")
        let savesBefore = document.saves.count

        let report = await unsaved.flushAll()

        #expect(document.saves.count == savesBefore, "The closed editor sends nothing.")
        #expect(document.current?.title == "Newer title")
        #expect(report.failures.map(\.name) == ["Title in “First try”"])
        let file = try #require(scratch.files.first)
        #expect(report.failures.first?.reason.contains(file.path) == true)
        #expect(scratch.texts == ["First try"])
        #expect(await unsaved.flushAll().canProceed)
        #expect(scratch.texts == ["First try"])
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
        #expect(report.failures.map(\.name) == ["Text in “Typed title”", "Title in “Typed title”"])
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
        #expect(report.failures.map(\.name) == ["Text in “Plan”"])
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
        #expect(!(await unsaved.flushAll().canProceed), "A quit reports the refusal.")

        await editor.stop()

        #expect(unsaved.count == 0)
        #expect(scratch.texts == ["Typed body"])
    }

    @Test func textHeldForACopyThatLeavingPutsInANewFileIsNamedOnTheNextQuit() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item(body: "Old"))
        let unsaved = UnsavedText()
        let editor = session(document, unsavedText: unsaved, rescue: scratch.rescue)
        await editor.start()
        document.change(body: "Written elsewhere", tell: false)
        document.pause = .milliseconds(300)
        editor.bodyEdited("Mine")
        let saving = Task { await editor.save() }
        #expect(await eventually { document.saves.count == 1 })
        editor.bodyEdited("Mine and more")
        await saving.value
        await editor.save()
        let shownFile = try #require(editor.notices.first { $0.kind == .keptAsCopy("copy-1") }?.file)
        #expect(!(await unsaved.flushAll().canProceed), "A notice that only shows acknowledges nothing.")

        // Typed and left within the pause, so the notice that names the newer file closes with the editor.
        editor.bodyEdited("Mine and more, then gone")
        await editor.stop()

        #expect(document.saves.count == 1)
        #expect(scratch.texts == ["Mine and more, then gone"])
        let file = try #require(scratch.files.first)
        #expect(file != shownFile)
        #expect(unsaved.count == 1, "No one has told the person where the newer file is yet.")
        let report = await unsaved.flushAll()
        #expect(report.failures.map(\.name) == ["Text in “Plan”"])
        #expect(report.failures.first?.reason.contains(file.path) == true)
        #expect(report.failures.first?.reason.contains("saved your earlier text as a copy") == true)
        #expect(await unsaved.flushAll().canProceed)
        #expect(unsaved.count == 0)
        #expect(scratch.texts == ["Mine and more, then gone"])
    }

    @Test func aLateReportTheMarfaRefusesWhileLeavingIsNamedOnTheNextQuit() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item(body: "Old"))
        let unsaved = UnsavedText()
        let editor = session(document, unsavedText: unsaved, rescue: scratch.rescue)
        let page = FakePage()
        await editor.start()
        editor.attach(page)
        let typedOn = page.generation
        document.change(body: "Theirs")
        #expect(await eventually { page.shown.last == "Theirs" })
        document.answer = .refused("Your Marfa won’t take this change.")

        // The page reported text typed before it showed the change, and the person left at once.
        editor.bodyEdited("Old and mine", generation: typedOn)
        await editor.stop()
        editor.detach(page)

        #expect(scratch.texts == ["Old and mine"])
        #expect(unsaved.count == 1, "No one has told the person where the late text is yet.")
        let report = await unsaved.flushAll()
        let file = try #require(scratch.files.first)
        #expect(report.failures.map(\.name) == ["Text in “Plan”"])
        #expect(report.failures.first?.reason.contains("Your Marfa won’t take this change.") == true)
        #expect(report.failures.first?.reason.contains(file.path) == true)
        #expect(await unsaved.flushAll().canProceed)
        #expect(unsaved.count == 0)
        #expect(document.current?.body == "Theirs")
    }

    @Test func aPageThatCannotHandItsTextOverWhileLeavingSavesTheTextHeldAndIsReportedOnTheNextQuit() async throws {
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

        #expect(document.current?.body == "Typed text", "The text the session already holds is saved.")
        #expect(page.handOvers == 1, "Leaving asks a page that failed only once.")
        #expect(scratch.files.isEmpty, "Saved text needs no file.")
        let report = await unsaved.flushAll()
        #expect(report.failures.map(\.name) == ["Text in “Plan”"])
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
        #expect(await unsaved.flushAll().failures.map(\.name) == ["Text in “Plan”"])
        #expect(
            await unsaved.flushAll().failures.map(\.name) == ["Text in “Plan”"], "It asks until the text is in a file.")

        try FileManager.default.removeItem(at: scratch.directory.appending(path: "a file"))
        let report = await unsaved.flushAll()
        #expect(report.failures.map(\.name) == ["Text in “Plan”"])
        let folder = scratch.directory.appending(path: "a file").appending(path: "Unsaved Text")
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        #expect(names.count == 1)
        let file = folder.appending(path: try #require(names.first))
        #expect(try String(contentsOf: file, encoding: .utf8) == "Typed body")
        #expect(report.failures.first?.reason.contains(file.path) == true)
        #expect(await unsaved.flushAll().canProceed)
        #expect(document.current?.body == "Old")
        #expect(unsaved.count == 0)
    }
}
