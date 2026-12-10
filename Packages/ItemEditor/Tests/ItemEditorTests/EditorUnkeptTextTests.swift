import BrowserCore
import Foundation
import TestSupport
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
            navigation: NavigationHub(), rescue: rescue, preferences: try untouchedPreferences(),
            reports: told.reporting)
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
        #expect(model.session.hasTextNotKept, "The window asks before it closes.")

        // The pause saves while the dialog is up, and writes a file the dialog never names.
        await model.session.save()
        await model.close()

        let file = try #require(scratch.files.first)
        let report = try #require(told.reports.first, "The person is told where the file is.")
        #expect(report.files == [file])
        #expect(
            report.failures.first?.reason.contains(file.path) == true, "The report names the file: \(report.failures)")
    }

    @Test func closeAcknowledgesNothingSoTheReportAfterTheCloseNamesTheFile() async throws {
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
        let file = try #require(scratch.files.first)
        #expect(model.session.hasTextNotKept)
        #expect(!EditorSession.closeMessage.contains("/"), "The dialog names no file: it cannot redraw while it shows.")

        await model.close()

        let report = try #require(told.reports.first, "The report says where the text went.")
        #expect(report.files == [file])
        #expect(report.failures.first?.reason.contains(file.path) == true)
        #expect(await unsaved.flushAll(reportShown: true).canProceed, "Once told, the next quit does not ask.")
        #expect(scratch.texts == ["Refused text"])
    }

    @Test func afterDontQuitTheReportAfterTheCloseStillNamesTheFile() async throws {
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
        let file = try #require(scratch.files.first)
        unsaved.quitStarted()
        #expect(!(await unsaved.flushAll(reportShown: true).canProceed), "The quit's alert lists the text.")
        unsaved.quitStopped()

        await model.close()

        let report = try #require(told.reports.first, "Don't Quit acknowledged nothing.")
        #expect(report.files == [file])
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

        _ = await unsaved.flushAll(reportShown: true)
        unsaved.wentAhead()
        for notice in editor.notices { editor.dismiss(notice) }

        #expect(editor.hasTextNotKept)
        #expect(!(await unsaved.flushAll(reportShown: true).canProceed))
    }

    // MARK: Quitting

    @Test func aQuitListsRefusedTextUntilThePersonGoesAheadAnyway() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let unsaved = UnsavedText()
        let editor = await Self.refused(unsaved, scratch)
        let file = try #require(scratch.files.first)

        let quit = await unsaved.flushAll(reportShown: true)
        #expect(quit.failures.map(\.name) == ["Text in “Plan”"], "It names the item and the field.")
        let reason = try #require(quit.failures.first?.reason)
        #expect(reason.contains(Self.refusal))
        #expect(reason.contains(file.path))

        // Don't Quit changes nothing.
        #expect(editor.hasTextNotKept)
        #expect(await unsaved.flushAll(reportShown: true).failures.map(\.name) == ["Text in “Plan”"])

        unsaved.wentAhead()
        #expect(!editor.hasTextNotKept, "After Quit Anyway, no window asks again.")
        let afterwards = await unsaved.flushAll(reportShown: true)
        #expect(afterwards.canProceed, "The next quit does not ask: \(afterwards.failures)")
    }

    @Test func textThatChangesAfterItWasAcknowledgedIsAskedAboutAgain() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let unsaved = UnsavedText()
        let editor = await Self.refused(unsaved, scratch)
        _ = await unsaved.flushAll(reportShown: true)
        unsaved.wentAhead()
        #expect(!editor.hasTextNotKept)

        editor.bodyEdited("Refused text, and more")

        #expect(editor.hasTextNotKept)
        #expect(!(await unsaved.flushAll(reportShown: true).canProceed))
    }

    @Test func aRenamedItemIsNamedByItsNewTitle() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let unsaved = UnsavedText()
        let editor = await Self.refused(unsaved, scratch)

        editor.title = "Plan for Monday"

        let quit = await unsaved.flushAll(reportShown: true)
        #expect(quit.failures.map(\.name).contains("Text in “Plan for Monday”"))
    }

    @Test func aQuitDuringASaveWaitsForItsAnswer() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item())
        document.answer = .refused(Self.refusal)
        let held = Gate()
        document.answerGate = held
        let unsaved = UnsavedText()
        let editor = session(document, unsavedText: unsaved, rescue: scratch.rescue)
        await editor.start()
        editor.bodyEdited("Typed")
        let saving = Task { await editor.save() }
        #expect(await eventually { document.saves.count == 1 })

        let quitting = Task { await unsaved.flushAll(reportShown: true) }
        try await reach { editor.waiting.contains(.flush) }
        held.open()
        let quit = await quitting.value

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

        for notice in first.notices { first.dismiss(notice) }

        #expect(!first.hasTextNotKept)
        #expect(second.hasTextNotKept)
        let quit = await unsaved.flushAll(reportShown: true)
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
        #expect(await unsaved.flushAll(reportShown: true).canProceed)
    }

    @Test func aNoticeThatOnlyShowsAcknowledgesNothing() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let unsaved = UnsavedText()
        let editor = await Self.refused(unsaved, scratch)
        #expect(!editor.notices.isEmpty)

        #expect(editor.hasTextNotKept)
        #expect(!(await unsaved.flushAll(reportShown: true).canProceed))
    }

    @Test func textFiledWhileTheItemIsOpenIsListedByAQuitUntilItsNoticeIsDismissed() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let unsaved = UnsavedText()
        let editor = session(FakeDocument(item()), unsavedText: unsaved, rescue: scratch.rescue)
        await editor.start()
        editor.keepRefusedText("Typed into a folded section")
        let file = try #require(scratch.files.first)

        let quit = await unsaved.flushAll(reportShown: true)
        #expect(quit.failures.map(\.name) == ["Text in “Plan”"], "The quit and the window agree.")
        #expect(quit.failures.first?.reason.contains(file.path) == true)

        editor.dismiss(try #require(editor.notices.first))
        #expect(!editor.hasTextNotKept)
        #expect(await unsaved.flushAll(reportShown: true).canProceed)
    }

    @Test func textHeldForACopyIsListedByAQuitUntilItsNoticeIsDismissed() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item(body: "Old"))
        let unsaved = UnsavedText()
        let editor = session(document, unsavedText: unsaved, rescue: scratch.rescue)
        await editor.start()
        document.change(body: "Theirs", tell: false)
        let held = Gate()
        document.answerGate = held
        editor.bodyEdited("Mine")
        let saving = Task { await editor.save() }
        #expect(await eventually { document.saves.count == 1 })
        editor.bodyEdited("Mine and more")
        held.open()
        await saving.value
        await editor.save()
        try #require(editor.holdsTextOfACopy)
        let file = try #require(scratch.files.first)

        let quit = await unsaved.flushAll(reportShown: true)
        #expect(quit.failures.first?.reason.contains(file.path) == true)
        #expect(quit.failures.first?.reason.contains("saved your earlier text as a copy") == true)

        editor.dismiss(try #require(editor.notices.first { $0.kind == .keptAsCopy("copy-1") }))
        #expect(!editor.hasTextNotKept)
        #expect(await unsaved.flushAll(reportShown: true).canProceed)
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

        let quit = await unsaved.flushAll(reportShown: true)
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
        let quit = await unsaved.flushAll(reportShown: true)

        #expect(quit.failures.map(\.name) == ["Text in “Plan”"])
        #expect(quit.failures.first?.reason == "It did not finish saving in time.")
    }

    @Test(.timeLimit(.minutes(1)))
    func aFlushThatAnswersAfterTheTimeLimitHasToldThePersonNothing() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let unsaved = UnsavedText(timeout: .milliseconds(200))
        let document = FakeDocument(item())
        document.answer = .refused(Self.refusal)
        let editor = session(document, unsavedText: unsaved, rescue: scratch.rescue)
        let page = FakePage()
        page.hold()
        await editor.start()
        editor.attach(page)
        editor.bodyEdited("Refused text")
        await editor.save()
        let file = try #require(scratch.files.first)

        let quit = await unsaved.flushAll(reportShown: true)
        #expect(quit.failures.map(\.reason) == ["It did not finish saving in time."], "The quit never named the file.")
        // The session's own answer, naming the file, comes after the quit gave up on it. Stopping saves behind that
        // answer's save, so it waits for the answer.
        await page.release()
        await editor.stop()
        editor.detach(page)

        #expect(unsaved.count > 0, "The text the person was never told of stays registered.")
        let report = try #require(await editor.reportAfterClosing(), "A report names the file.")
        #expect(report.files == [file])
        #expect(report.failures.first?.reason.contains(file.path) == true)
    }

    @Test(.timeLimit(.minutes(1)))
    func quitAnywayAfterAFlushThatAnsweredLateAcknowledgesNothing() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let unsaved = UnsavedText(timeout: .milliseconds(200))
        let document = FakeDocument(item())
        document.answer = .refused(Self.refusal)
        let editor = session(document, unsavedText: unsaved, rescue: scratch.rescue)
        let page = FakePage()
        page.hold()
        await editor.start()
        editor.attach(page)
        editor.bodyEdited("Refused text")
        await editor.save()

        unsaved.quitStarted()
        #expect(
            await unsaved.flushAll(reportShown: true).failures.map(\.reason) == ["It did not finish saving in time."])
        // The answer naming the file lands after the quit gave up on it, before the person goes ahead. A save waits
        // behind that answer's save.
        await page.release()
        await editor.save()
        unsaved.wentAhead()

        #expect(editor.hasTextNotKept, "The quit's alert never named the file, so going ahead acknowledged nothing.")
        editor.detach(page)
    }

    /// The first quit's flush answers within the list's patience, and the second quit's answer is held until it ends.
    ///
    /// The first answer comes on the main actor, which the tests running beside it can hold for a while on a slow
    /// machine, so the patience is long enough for that and short enough not to make the second wait long.
    @Test(.timeLimit(.minutes(3)))
    func quitAnywayAcknowledgesOnlyWhatThisQuitNamedNotAnEarlierOne() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let unsaved = UnsavedText(timeout: .seconds(2))
        let document = FakeDocument(item())
        document.answer = .refused(Self.refusal)
        let editor = session(document, unsavedText: unsaved, rescue: scratch.rescue)
        let page = FakePage()
        await editor.start()
        editor.attach(page)
        editor.bodyEdited("Refused text")
        await editor.save()
        let file = try #require(scratch.files.first)

        unsaved.quitStarted()
        #expect(
            await unsaved.flushAll(reportShown: true).failures.first?.reason.contains(file.path) == true,
            "The first quit names it.")
        unsaved.quitStopped()
        page.hold()
        unsaved.quitStarted()
        #expect(
            await unsaved.flushAll(reportShown: true).failures.map(\.reason) == ["It did not finish saving in time."])
        unsaved.wentAhead()

        #expect(editor.hasTextNotKept, "Only the first quit's alert, which the person did not go ahead from, named it.")
        await page.release()
        await editor.stop()
        editor.detach(page)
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
        presence.report(.inBin)
        #expect(await eventually { editor.phase == .inBin })
        let bin = try #require(editor.notices.first)
        #expect(bin.kind == .inBin && editor.notices.count == 1)
        #expect(bin.file == nil && bin.unsent == nil, "Nothing was typed yet.")
        #expect(editor.canEdit, "What was open stays open.")

        editor.bodyEdited("Typed while in the Bin")
        await editor.save()
        #expect(document.saves.isEmpty, "Nothing is sent to an item in the Bin.")
        #expect(scratch.texts == ["Typed while in the Bin"])
        #expect(editor.hasTextNotKept)
        let held = try #require(editor.notices.first)
        #expect(held.id == bin.id, "The one notice says where the text is now.")
        #expect(held.kind == .inBin && editor.notices.count == 1)
        #expect(held.file == scratch.files.first)
        #expect(held.unsent == DocumentEdit(body: "Typed while in the Bin"))
        #expect(!held.canTryAgain, "Trying again cannot save to an item in the Bin.")
        #expect(held.message.contains("in the Bin") && !held.message.contains("deleted"))
        #expect(held.message.contains("restored"))
        let reason = try #require(editor.unkeptText.first?.reason)
        #expect(reason.contains("in the Bin") && reason.contains("restored") && !reason.contains("deleted"))

        document.putBack()
        presence.report(.here)

        #expect(await eventually { document.current?.body == "Typed while in the Bin" })
        #expect(await eventually { scratch.files.isEmpty }, "The file is let go once the text is saved.")
        #expect(editor.notices.isEmpty, "No notice still says the item is in the Bin.")
        #expect(!editor.hasTextNotKept)
        #expect(await unsaved.flushAll(reportShown: true).canProceed)
    }

    @Test func aFlushOfAnItemInTheBinSaysTheTextSavesOnRestore() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item())
        let presence = ReportingDocument(document)
        let editor = session(presence, rescue: scratch.rescue)
        await editor.start()
        document.delete()
        presence.report(.inBin)
        #expect(await eventually { editor.phase == .inBin })
        editor.bodyEdited("Typed while in the Bin")

        guard case .failed(let reason) = await editor.flush(.body) else {
            Issue.record("The flush kept text that an item in the Bin does not hold.")
            return
        }
        let file = try #require(scratch.files.first)
        #expect(reason.contains("in the Bin") && reason.contains(file.path) && !reason.contains("deleted"))
        #expect(document.saves.isEmpty)
    }

    @Test func anItemDeletedForGoodWhileInTheBinTakesTheBinNoticeDown() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item())
        let presence = ReportingDocument(document)
        let editor = session(presence, rescue: scratch.rescue)
        await editor.start()
        document.delete()
        presence.report(.inBin)
        #expect(await eventually { editor.phase == .inBin })

        presence.report(.gone)

        #expect(await eventually { editor.phase == .gone })
        #expect(editor.notices.map(\.kind) == [.deleted])
    }

    @Test func textTypedIntoAnItemDeletedForGoodIsReportedInAFileAfterTheEditorCloses() async throws {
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

        editor.bodyEdited("Typed after the purge")
        await editor.stop()
        let report = try #require(await editor.reportAfterClosing(), "A report names the file.")

        let file = try #require(scratch.files.first)
        #expect(scratch.texts == ["Typed after the purge"])
        #expect(report.files == [file])
        let reason = try #require(report.failures.first?.reason)
        #expect(reason.contains(file.path), "The report names the file that holds the text.")
        #expect(!reason.contains("stays here"), "The editor has gone, so nothing says the text is still there.")
    }

    @Test func aTitleAndTextTypedInTheBinHaveANoticeAndAFileEach() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item())
        let presence = ReportingDocument(document)
        let editor = session(presence, unsavedText: UnsavedText(), rescue: scratch.rescue)
        await editor.start()
        document.delete()
        presence.report(.inBin)
        #expect(await eventually { editor.phase == .inBin })

        editor.title = "Typed title"
        editor.bodyEdited("Typed text")
        await editor.save()

        #expect(document.saves.isEmpty)
        #expect(scratch.texts == ["Typed text", "Typed title"])
        let bin = editor.notices.filter { $0.kind == .inBin }
        #expect(bin.count == 2, "Each part's text is in a file of its own, so each has a notice of its own.")
        let title = try #require(bin.first { $0.part == .title })
        let body = try #require(bin.first { $0.part == .body })
        #expect(title.unsent == DocumentEdit(title: "Typed title"))
        #expect(body.unsent == DocumentEdit(body: "Typed text"))
        #expect(try String(contentsOf: #require(title.file), encoding: .utf8) == "Typed title")
        #expect(try String(contentsOf: #require(body.file), encoding: .utf8) == "Typed text")
        #expect(title.message.contains("your title") && body.message.contains("your text"))

        editor.dismiss(body)
        #expect(editor.hasTextNotKept, "Dismissing the text's notice leaves the title's text unanswered.")
        editor.dismiss(title)
        #expect(!editor.hasTextNotKept)
    }

    @Test func aTitleAndTextHeldForACopyHaveANoticeAndAFileEach() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item(title: "Plan", body: "Old"))
        document.titlePolicy = .keepBothCopies
        let editor = session(document, unsavedText: UnsavedText(), rescue: scratch.rescue)
        await editor.start()
        document.change(title: "Their plan", body: "Theirs", tell: false)
        let held = Gate()
        document.answerGate = held
        editor.title = "My plan"
        editor.bodyEdited("Mine")
        let saving = Task { await editor.save() }
        #expect(await eventually { document.saves.count == 1 })
        editor.title = "My plan, more"
        editor.bodyEdited("Mine and more")
        held.open()
        await saving.value
        await editor.save()
        try #require(document.copies["copy-1"] == DocumentEdit(title: "My plan", body: "Mine"))

        let copy = editor.notices.filter { $0.kind == .keptAsCopy("copy-1") }
        #expect(copy.count == 2, "Each part's text is in a file of its own, so each has a notice of its own.")
        let title = try #require(copy.first { $0.part == .title })
        let body = try #require(copy.first { $0.part == .body })
        #expect(title.unsent == DocumentEdit(title: "My plan, more"))
        #expect(body.unsent == DocumentEdit(body: "Mine and more"))
        #expect(try String(contentsOf: #require(title.file), encoding: .utf8) == "My plan, more")
        #expect(try String(contentsOf: #require(body.file), encoding: .utf8) == "Mine and more")
        #expect(title.message != body.message)

        editor.dismiss(body)
        #expect(editor.hasTextNotKept, "Dismissing the text's notice leaves the title's text unanswered.")
        editor.dismiss(title)
        #expect(!editor.hasTextNotKept)
    }

    @Test func closingAnItemInTheBinAsksThePageForItsTextOnce() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item())
        let presence = ReportingDocument(document)
        let editor = session(presence, unsavedText: UnsavedText(), rescue: scratch.rescue)
        let page = FakePage()
        await editor.start()
        editor.attach(page)
        document.delete()
        presence.report(.inBin)
        #expect(await eventually { editor.phase == .inBin })
        editor.bodyEdited("Typed in the Bin")

        await editor.stop()

        #expect(page.handOvers == 1, "Nothing can be sent to an item in the Bin, so leaving asks the page once.")
        #expect(scratch.texts == ["Typed in the Bin"])
        #expect(document.saves.isEmpty)
    }

    @Test func anItemMovedToTheBinBeforeItOpensSaysItIsInTheBinAndOpensOnRestore() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item(body: "In the Bin"))
        document.delete()
        let presence = ReportingDocument(document, presence: .inBin)
        let editor = session(presence, rescue: scratch.rescue)
        await editor.start()

        #expect(await eventually { editor.phase == .inBin }, "The item is in the Bin, not deleted.")
        #expect(!editor.canEdit)
        #expect(editor.notices.isEmpty)

        document.putBack()
        presence.report(.here)

        #expect(await eventually { editor.phase == .ready && editor.canEdit })
        #expect(editor.body == "In the Bin")
    }

    @Test func aRefusalOfASaveOutWhenTheItemWentToTheBinOffersNoTryAgain() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item())
        let presence = ReportingDocument(document)
        let editor = session(presence, rescue: scratch.rescue)
        await editor.start()
        document.answer = .refused("Your Marfa won’t take this change.")
        let held = Gate()
        document.answerGate = held
        editor.bodyEdited("A")
        let saving = Task { await editor.save() }
        #expect(await eventually { document.saves.count == 1 })
        document.delete()
        presence.report(.inBin)
        try await reach { editor.waiting.contains(.presence) }
        held.open()
        await saving.value
        #expect(await eventually { editor.phase == .inBin })

        let refused = try #require(editor.notices.first { $0.kind == .refused })
        #expect(!editor.offersTryAgain(refused), "Nothing can be sent to an item in the Bin.")

        document.putBack()
        document.answer = .server
        presence.report(.here)
        #expect(await eventually { document.current?.body == "A" }, "The text is saved once the item is restored.")
        #expect(await eventually { editor.notices.isEmpty })
    }

    @Test func anItemMovedToTheBinWhileItsFirstReadIsOutOpensOnlyOnRestore() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item(body: "Read before the Bin"))
        let presence = ReportingDocument(document, presence: .inBin)
        let gate = Gate()
        document.readGate = gate
        let editor = session(presence, rescue: scratch.rescue)
        let starting = Task { await editor.start() }
        #expect(await eventually { editor.phase == .inBin })

        gate.open()
        await starting.value

        #expect(editor.phase == .inBin, "A read that started before the Bin does not open the item.")
        #expect(!editor.canEdit)

        document.change(body: "Restored", tell: false)
        presence.report(.here)

        #expect(await eventually { editor.phase == .ready && editor.canEdit })
        #expect(editor.body == "Restored")
    }

    @Test func anItemMovedToTheBinWhileItsFirstReadIsOutStaysInTheBinWhenThatReadFails() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item(body: "Read before the Bin"))
        let presence = ReportingDocument(document, presence: .inBin)
        let gate = Gate()
        document.readGate = gate
        document.readFailure = CocoaError(.fileReadUnknown)
        let editor = session(presence, rescue: scratch.rescue)
        let starting = Task { await editor.start() }
        #expect(await eventually { editor.phase == .inBin })

        gate.open()
        await starting.value

        #expect(editor.phase == .inBin, "A read that started before the Bin and failed says nothing of the Bin.")
        #expect(!editor.canEdit)

        document.readFailure = nil
        document.change(body: "Restored", tell: false)
        presence.report(.here)

        #expect(await eventually { editor.phase == .ready && editor.canEdit })
        #expect(editor.body == "Restored")
    }

    @Test func aRefusalOfAnItemDeletedForGoodOffersNoTryAgain() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item())
        let presence = ReportingDocument(document)
        let editor = session(presence, rescue: scratch.rescue)
        await editor.start()
        document.answer = .refused("Your Marfa won’t take this change.")
        editor.bodyEdited("A")
        await editor.save()
        let refused = try #require(editor.notices.first { $0.kind == .refused })
        try #require(editor.offersTryAgain(refused))

        document.delete()
        presence.report(.gone)
        #expect(await eventually { editor.phase == .gone })

        #expect(!editor.offersTryAgain(refused), "Nothing can be saved to an item deleted for good.")
    }

    @Test func aDismissedBinNoticeStaysGoneUntilItsTextChanges() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item())
        let presence = ReportingDocument(document)
        let editor = session(presence, unsavedText: UnsavedText(), rescue: scratch.rescue)
        await editor.start()
        document.delete()
        presence.report(.inBin)
        #expect(await eventually { editor.phase == .inBin })
        editor.title = "Typed title"
        await editor.save()
        let title = try #require(editor.notices.first { $0.kind == .inBin && $0.part == .title })
        editor.dismiss(title)

        editor.bodyEdited("Typed text")
        await editor.save()

        let bin = editor.notices.filter { $0.kind == .inBin }
        #expect(bin.map(\.part) == [.body], "The title's notice stays dismissed, and the text has its own.")

        editor.title = "Typed title, more"
        await editor.save()
        #expect(
            editor.notices.contains { $0.kind == .inBin && $0.part == .title },
            "A title changed since its notice was dismissed needs a new answer.")
    }

    @Test func aDismissedCopyNoticeStaysGoneUntilItsTextChanges() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item(title: "Plan", body: "Old"))
        document.titlePolicy = .keepBothCopies
        let editor = session(document, unsavedText: UnsavedText(), rescue: scratch.rescue)
        await editor.start()
        document.change(title: "Their plan", body: "Theirs", tell: false)
        let held = Gate()
        document.answerGate = held
        editor.title = "My plan"
        editor.bodyEdited("Mine")
        let saving = Task { await editor.save() }
        #expect(await eventually { document.saves.count == 1 })
        editor.title = "My plan, more"
        editor.bodyEdited("Mine and more")
        held.open()
        await saving.value
        await editor.save()
        let title = try #require(editor.notices.first { $0.kind == .keptAsCopy("copy-1") && $0.part == .title })
        try #require(editor.notices.contains { $0.kind == .keptAsCopy("copy-1") && $0.part == .body })
        editor.dismiss(title)

        editor.bodyEdited("Mine and more again")
        await editor.save()

        let copy = editor.notices.filter { $0.kind == .keptAsCopy("copy-1") }
        #expect(copy.map(\.part) == [.body], "The title's notice stays dismissed, and the text's follows its new text.")
        #expect(copy.first?.unsent == DocumentEdit(body: "Mine and more again"))
    }
}

/// A page that never answers when asked for its text.
@MainActor
final class SilentPage: EditorPageDriving {
    func show(_ markdown: String) -> Int { 1 }

    func handOver() async -> PageHandOver<HandedOverText> {
        try? await Task.sleep(for: .seconds(3600))
        return .nothing
    }
}
