import BrowserCore
import Foundation
import Testing

@testable import ItemEditor

/// One rule for text the Marfa does not hold: every check reads the same list, and only an answer that named the text and
/// its file acknowledges it.
@MainActor
struct EditorUnkeptTextTests {
    private static let refusal = "Your Marfa won’t take this change."

    private static func model(
        _ document: any ItemDocument, _ unsaved: UnsavedText, _ rescue: TextRescue, _ told: EditorClosingTests.Told
    ) throws -> EditorModel {
        EditorModel(
            folder: try #require(ItemEditor.pageFolder), document: document, unsavedText: unsaved, links: NoLinks(),
            navigation: NavigationHub(), rescue: rescue, reports: told.reporting)
    }

    /// A session whose body the Marfa refused, with its file written.
    private static func refused(
        _ unsaved: UnsavedText, _ scratch: Scratch, document: FakeDocument = FakeDocument(item())
    ) async -> EditorSession {
        document.answer = .refused(refusal)
        let editor = session(document, unsavedText: unsaved, rescue: scratch.rescue)
        await editor.start()
        editor.bodyEdited("Refused text")
        await editor.save()
        return editor
    }

    // MARK: Closing

    @Test func aFileWrittenWhileTheDialogIsUpIsNamedInTheReportAfterTheClose() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item())
        document.answer = .refused(Self.refusal)
        let unsaved = UnsavedText()
        let told = EditorClosingTests.Told()
        let model = try Self.model(document, unsaved, scratch.rescue, told)
        await model.start()
        model.session.title = "Refused"
        await model.session.save()
        model.session.title = "Refused, then more"
        let question = try #require(model.session.closeQuestion, "The window asks before it closes.")
        #expect(question.files.isEmpty, "No file holds the text as it is now.")

        // The pause saves while the dialog is up, and writes the file the dialog did not name.
        await model.session.save()
        model.session.closeConfirmed(question)
        await model.close()

        let file = try #require(scratch.files.first)
        let report = try #require(told.reports.first, "The person is told where the file is.")
        #expect(report.files == [file])
        #expect(report.failures.first?.reason.contains(file.path) == true)
    }

    @Test func closeAcknowledgesWhatTheDialogShowedSoTheCloseReportsNothing() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item())
        document.answer = .refused(Self.refusal)
        let unsaved = UnsavedText()
        let told = EditorClosingTests.Told()
        let model = try Self.model(document, unsaved, scratch.rescue, told)
        await model.start()
        model.session.bodyEdited("Refused text")
        await model.session.save()
        let question = try #require(model.session.closeQuestion)
        #expect(question.files == scratch.files)
        #expect(question.message.contains(try #require(scratch.files.first).path))

        model.session.closeConfirmed(question)
        #expect(!model.session.hasTextNotKept)
        await model.close()

        #expect(told.reports.isEmpty)
        #expect(await unsaved.flushAll().canProceed)
        #expect(scratch.texts == ["Refused text"])
    }

    @Test func textInNoFileIsNeverAcknowledged() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item())
        document.answer = .refused(Self.refusal)
        let unsaved = UnsavedText()
        let editor = session(document, unsavedText: unsaved, rescue: scratch.blocked)
        await editor.start()
        editor.bodyEdited("Nowhere to keep it")
        await editor.save()

        let question = try #require(editor.closeQuestion)
        editor.closeConfirmed(question)
        unsaved.wentAhead()
        for notice in editor.notices { editor.dismiss(notice) }

        #expect(editor.hasTextNotKept)
        #expect(!(await unsaved.flushAll().canProceed))
    }

    // MARK: Quitting

    @Test func aQuitListsRefusedTextUntilThePersonGoesAheadAnyway() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let unsaved = UnsavedText()
        let editor = await Self.refused(unsaved, scratch)
        let file = try #require(scratch.files.first)

        let quit = await unsaved.flushAll()
        #expect(quit.failures.map(\.name) == ["Text in “Plan”"], "It names the item and the field.")
        let reason = try #require(quit.failures.first?.reason)
        #expect(reason.contains(Self.refusal))
        #expect(reason.contains(file.path))

        // Don't Quit changes nothing.
        #expect(editor.hasTextNotKept)
        #expect(await unsaved.flushAll().failures.map(\.name) == ["Text in “Plan”"])

        unsaved.wentAhead()
        #expect(!editor.hasTextNotKept, "After Quit Anyway, no window asks again.")
        #expect(await unsaved.flushAll().canProceed)
    }

    @Test func textThatChangesAfterItWasAcknowledgedIsAskedAboutAgain() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let unsaved = UnsavedText()
        let editor = await Self.refused(unsaved, scratch)
        _ = await unsaved.flushAll()
        unsaved.wentAhead()
        #expect(!editor.hasTextNotKept)

        editor.bodyEdited("Refused text, and more")

        #expect(editor.hasTextNotKept)
        #expect(!(await unsaved.flushAll().canProceed))
    }

    @Test func aRenamedItemIsNamedByItsNewTitle() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let unsaved = UnsavedText()
        let editor = await Self.refused(unsaved, scratch)

        editor.title = "Plan for Monday"

        let quit = await unsaved.flushAll()
        #expect(quit.failures.map(\.name).contains("Text in “Plan for Monday”"))
    }

    @Test func aQuitDuringASaveWaitsForItsAnswer() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item())
        document.answer = .refused(Self.refusal)
        document.pause = .milliseconds(300)
        let unsaved = UnsavedText()
        let editor = session(document, unsavedText: unsaved, rescue: scratch.rescue)
        await editor.start()
        editor.bodyEdited("Typed")
        let saving = Task { await editor.save() }
        #expect(await eventually { document.saves.count == 1 })

        let quit = await unsaved.flushAll()

        await saving.value
        #expect(document.saves.count == 1, "The quit sends nothing the save already sent.")
        let file = try #require(scratch.files.first)
        #expect(quit.failures.first?.reason.contains(file.path) == true)
    }

    @Test func twoEditorsOnOneItemAreEachAcknowledgedOnTheirOwn() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item())
        let unsaved = UnsavedText()
        let first = await Self.refused(unsaved, scratch, document: document)
        let second = session(document, unsavedText: unsaved, rescue: scratch.rescue)
        await second.start()
        second.bodyEdited("Typed in the second window")
        await second.save()
        #expect(first.hasTextNotKept && second.hasTextNotKept)

        first.closeConfirmed(try #require(first.closeQuestion))

        #expect(!first.hasTextNotKept)
        #expect(second.hasTextNotKept)
        let quit = await unsaved.flushAll()
        #expect(quit.failures.count == 1)
        #expect(quit.failures.first?.reason.contains("Typed in the second window") == false)
        #expect(quit.failures.first?.reason.contains(Self.refusal) == true)
    }

    // MARK: Notices

    @Test func dismissingANoticeAcknowledgesTheTextItNames() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let unsaved = UnsavedText()
        let editor = await Self.refused(unsaved, scratch)
        let notice = try #require(editor.notices.first { $0.kind == .refused })
        #expect(notice.file == scratch.files.first)

        editor.dismiss(notice)

        #expect(!editor.hasTextNotKept)
        #expect(await unsaved.flushAll().canProceed)
    }

    @Test func aNoticeThatOnlyShowsAcknowledgesNothing() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let unsaved = UnsavedText()
        let editor = await Self.refused(unsaved, scratch)
        #expect(!editor.notices.isEmpty)

        #expect(editor.hasTextNotKept)
        #expect(!(await unsaved.flushAll().canProceed))
    }

    @Test func textFiledWhileTheItemIsOpenIsListedByAQuitUntilItsNoticeIsDismissed() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let unsaved = UnsavedText()
        let editor = session(FakeDocument(item()), unsavedText: unsaved, rescue: scratch.rescue)
        await editor.start()
        editor.keepRefusedText("Typed into a folded section")
        let file = try #require(scratch.files.first)

        let quit = await unsaved.flushAll()
        #expect(quit.failures.map(\.name) == ["Text in “Plan”"], "The quit and the window agree.")
        #expect(quit.failures.first?.reason.contains(file.path) == true)

        editor.dismiss(try #require(editor.notices.first))
        #expect(!editor.hasTextNotKept)
        #expect(await unsaved.flushAll().canProceed)
    }

    @Test func textHeldForACopyIsListedByAQuitUntilItsNoticeIsDismissed() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item(body: "Old"))
        let unsaved = UnsavedText()
        let editor = session(document, unsavedText: unsaved, rescue: scratch.rescue)
        await editor.start()
        document.change(body: "Theirs", tell: false)
        document.pause = .milliseconds(300)
        editor.bodyEdited("Mine")
        let saving = Task { await editor.save() }
        #expect(await eventually { document.saves.count == 1 })
        editor.bodyEdited("Mine and more")
        await saving.value
        await editor.save()
        try #require(editor.holdsTextOfACopy)
        let file = try #require(scratch.files.first)

        let quit = await unsaved.flushAll()
        #expect(quit.failures.first?.reason.contains(file.path) == true)
        #expect(quit.failures.first?.reason.contains("saved your earlier text as a copy") == true)

        editor.dismiss(try #require(editor.notices.first { $0.kind == .keptAsCopy("copy-1") }))
        #expect(!editor.hasTextNotKept)
        #expect(await unsaved.flushAll().canProceed)
    }

    // MARK: Reports

    @Test func aReportAfterTheWindowClosedNeverSaysTheTextIsStillThere() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item())
        document.answer = .failure
        let unsaved = UnsavedText()
        let told = EditorClosingTests.Told()
        let model = try Self.model(document, unsaved, scratch.rescue, told)
        await model.start()
        model.session.bodyEdited("Typed")
        await model.session.save()
        #expect(model.session.notices.first?.message.contains("Your text stays here.") == true)

        await model.close()

        let reason = try #require(told.reports.first?.failures.first?.reason)
        #expect(reason.contains("The connection dropped."))
        #expect(!reason.contains("stays here"))
        #expect(!reason.contains("kept here"))
        #expect(reason.contains(try #require(scratch.files.first).path))
    }

    @Test func aPageThatFailedWhileLeavingIsReportedWithTheItemAndTheFile() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item(title: "Groceries"))
        document.answer = .refused(Self.refusal)
        let unsaved = UnsavedText()
        let editor = session(document, unsavedText: unsaved, rescue: scratch.rescue)
        let page = FakePage()
        await editor.start()
        editor.attach(page)
        editor.bodyEdited("Typed text")
        page.held = .failed("The page did not answer.")

        await editor.stop()
        editor.detach(page)

        let quit = await unsaved.flushAll()
        let file = try #require(scratch.files.first)
        #expect(quit.failures.map(\.name) == ["Text in “Groceries”"])
        let reason = try #require(quit.failures.first?.reason)
        #expect(reason.contains("The page did not answer."))
        #expect(reason.contains(file.path))
    }

    @Test func aPageThatNeverAnswersHoldsNoCloseAndAQuitGivesUpOnIt() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let unsaved = UnsavedText(timeout: .milliseconds(200))
        let editor = session(FakeDocument(item()), unsavedText: unsaved, rescue: scratch.rescue)
        let page = SilentPage()
        await editor.start()
        editor.attach(page)
        editor.bodyEdited("Typed")

        #expect(!editor.hasTextNotKept, "Whether a close asks never waits for the page.")
        let quit = await unsaved.flushAll()

        #expect(quit.failures.map(\.name) == ["Text in “Plan”"])
        #expect(quit.failures.first?.reason == "It did not finish saving in time.")
    }

    // MARK: The Bin

    @Test func textTypedWhileTheItemWasInTheBinIsSavedWhenItIsPutBack() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item())
        let presence = ReportingDocument(document)
        let unsaved = UnsavedText()
        let editor = session(presence, unsavedText: unsaved, rescue: scratch.rescue)
        await editor.start()
        document.delete()
        presence.report(.gone)
        #expect(await eventually { editor.phase == .gone })
        editor.bodyEdited("Typed while in the Bin")
        await editor.save()
        #expect(scratch.texts == ["Typed while in the Bin"])
        #expect(editor.hasTextNotKept)

        document.putBack()
        presence.report(.here)

        #expect(await eventually { document.current?.body == "Typed while in the Bin" })
        #expect(await eventually { scratch.files.isEmpty }, "The file is let go once the text is saved.")
        #expect(editor.notices.isEmpty, "No notice still says the item was deleted.")
        #expect(!editor.hasTextNotKept)
        #expect(await unsaved.flushAll().canProceed)
    }
}

/// A page that never answers when asked for its text.
@MainActor
final class SilentPage: EditorPageDriving {
    func show(_ markdown: String) -> Int { 1 }

    func handOver() async -> PageHandOver {
        try? await Task.sleep(for: .seconds(3600))
        return .nothing
    }
}
