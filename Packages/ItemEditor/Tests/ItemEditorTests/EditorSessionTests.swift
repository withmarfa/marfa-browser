import BrowserCore
import Foundation
import Marfa
import TestSupport
import Testing

@testable import ItemEditor

@MainActor
struct EditorSessionTests {
    @Test func theCoresWordsForACopyThatIsFillingAreNeverShownToThePerson() {
        let core = "the working copy is not whole: wait for the hydration under way to complete, or hydrate again"
        let words = EditorSession.words(for: MarfaError.hydrationIncomplete(message: core))
        #expect(words == ErrorWords.copyUpdating)
        #expect(!words.contains("hydrat"))
    }

    // MARK: Quit, switch, sign-out

    @Test func aQuitSavesTextTypedInTheTitleAndTheBody() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item(body: "Old"))
        let unsaved = UnsavedText()
        let editor = session(document, unsavedText: unsaved, rescue: scratch.rescue)
        await editor.start()
        #expect(unsaved.count == 2, "The title and the body each register with UnsavedText.")

        editor.title = "New plan"
        editor.bodyEdited("New body")
        let report = await unsaved.flushAll(reportShown: true)

        #expect(report.canProceed)
        #expect(document.saves == [.init(edit: DocumentEdit(title: "New plan", body: "New body"), readAt: 1)])
        #expect(document.current?.title == "New plan")
        #expect(document.current?.body == "New body")
        await editor.stop()
        #expect(unsaved.count == 0)
    }

    @Test func aTitleTypedAloneSurvivesAQuit() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item())
        let unsaved = UnsavedText()
        let editor = session(document, unsavedText: unsaved, rescue: scratch.rescue)
        await editor.start()
        editor.title = "Renamed"

        let report = await unsaved.flushAll(reportShown: true)

        #expect(report.canProceed)
        #expect(document.saves == [.init(edit: DocumentEdit(title: "Renamed"), readAt: 1)])
    }

    @Test func aTitleTypedBeforeTheTypeSaidItHasNoTitleGoesToAFileAndIsNeverSent() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item(title: "", body: "Old"))
        let editor = session(document, rescue: scratch.rescue)
        await editor.start()
        // The data layer knew the type first, and refused the title and the text in one edit.
        document.answer = .refused("This item’s type has no title, so the change wasn’t saved.")
        editor.title = "Typed title"
        editor.bodyEdited("New body")
        await editor.save()
        document.answer = .server

        var untitled = item(title: "", body: "Old")
        untitled.hasTitleField = false
        document.send(untitled)

        #expect(await eventually { !editor.hasTitleField })
        #expect(editor.title == "")
        #expect(scratch.texts.contains { sameBytes($0, "Typed title") })
        // The text refused with the title goes again at the next pause, with no Try Again.
        await editor.save()
        #expect(
            document.saves == [
                .init(edit: DocumentEdit(title: "Typed title", body: "New body"), readAt: 1),
                .init(edit: DocumentEdit(body: "New body"), readAt: 1),
            ])
        #expect(editor.notices.map(\.kind) == [.keptInFile])
        #expect(editor.notices.first?.message.contains("A copy of your title is in") == true)
        guard case .failed(let reason) = await editor.flush(.title) else {
            Issue.record("A flush of the title did not name the title in its file.")
            return
        }
        #expect(reason.contains("A copy of your title is in"))
        #expect(await editor.flush(.body) == .nothingToSave)
    }

    @Test func switchingItemsSavesWhatWasTyped() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item())
        let editor = session(document, rescue: scratch.rescue)
        await editor.start()
        editor.bodyEdited("Typed just before switching")

        await editor.stop()

        #expect(document.current?.body == "Typed just before switching")
    }

    // MARK: The title, typed in the page

    /// A session with a page that draws the title's field, opened on `document`.
    private func withTitlePage(
        _ document: FakeDocument, unsavedText: UnsavedText? = nil, rescue: TextRescue
    ) async -> (EditorSession, TitlePage) {
        let editor = session(document, unsavedText: unsavedText, rescue: rescue)
        let page = TitlePage()
        page.session = editor
        await editor.start()
        editor.attach(page)
        return (editor, page)
    }

    @Test func aTitleTypedInThePageIsRegisteredAndSavedOnAQuit() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item())
        let unsaved = UnsavedText()
        let (editor, page) = await withTitlePage(document, unsavedText: unsaved, rescue: scratch.rescue)
        #expect(unsaved.count == 2, "The title is still one of the two fields registered with UnsavedText.")
        #expect(page.field == "Plan")

        page.type("Renamed in the page")
        page.tell()
        #expect(editor.title == "Renamed in the page")
        let report = await unsaved.flushAll(reportShown: true)

        #expect(report.canProceed)
        #expect(document.saves == [.init(edit: DocumentEdit(title: "Renamed in the page"), readAt: 1)])
    }

    /// The page tells the session of each change at once, but for a moment a change is still on its way.
    @Test(arguments: ["a quit or a sign-out", "a flush of the title", "a close"])
    func aTitleTypedInThePageAndNotYetHandedOverIsKept(by leaving: String) async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item())
        let unsaved = UnsavedText()
        let (editor, page) = await withTitlePage(document, unsavedText: unsaved, rescue: scratch.rescue)
        page.type("Typed a moment ago")
        #expect(editor.title == "Plan", "The session has not heard of the typing yet.")

        switch leaving {
        case "a quit or a sign-out": #expect(await unsaved.flushAll(reportShown: true).canProceed)
        case "a flush of the title": #expect(await editor.flush(.title) == .kept)
        default: await editor.stop()
        }

        #expect(document.current?.title == "Typed a moment ago")
        #expect(document.saves == [.init(edit: DocumentEdit(title: "Typed a moment ago"), readAt: 1)])
        #expect(scratch.files.isEmpty)
    }

    @Test func aTitleShownInThePageAndLeftAloneIsNeverSaved() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item(title: "Plan\r\nwith a line  "))
        let unsaved = UnsavedText()
        let (editor, page) = await withTitlePage(document, unsavedText: unsaved, rescue: scratch.rescue)
        #expect(page.field.utf8.elementsEqual("Plan\r\nwith a line  ".utf8))

        #expect(await unsaved.flushAll(reportShown: true).canProceed)
        await editor.stop()

        #expect(page.titleHandOvers > 0, "The page was asked, and had nothing.")
        #expect(document.saves.isEmpty)
        #expect(scratch.files.isEmpty)
    }

    @Test func aTitleReachesTheMarfaByteForByteAsThePageGaveIt() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        // A CRLF and a CR the person did not touch, an "é" in two characters, and trailing spaces.
        let typed = "One\r\ntXwo\rCafe\u{301}  "
        let document = FakeDocument(item(title: "One\r\ntwo\rCafe\u{301}  "))
        let (editor, page) = await withTitlePage(document, rescue: scratch.rescue)

        page.type(typed)
        page.tell()
        await editor.save()

        #expect(document.current?.title?.utf8.elementsEqual(typed.utf8) == true)
        // The same title with the "é" as one character is a different title, and is saved too.
        page.type("One\r\ntXwo\rCaf\u{e9}  ")
        page.tell()
        await editor.save()
        #expect(document.saves.count == 2)
        #expect(document.current?.title?.utf8.elementsEqual("One\r\ntXwo\rCaf\u{e9}  ".utf8) == true)
    }

    @Test func aChangeElsewhereNeverReplacesATitleStillOnItsWayFromThePage() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item(title: "Plan"))
        let (editor, page) = await withTitlePage(document, rescue: scratch.rescue)
        page.type("Mine, half typed")
        #expect(editor.title == "Plan", "The session has not heard of the typing yet.")

        document.change(title: "Theirs")

        #expect(await eventually { editor.notices.map(\.kind) == [.changedElsewhere] })
        #expect(page.field == "Mine, half typed", "The page keeps what the person is typing.")
        #expect(editor.title == "Mine, half typed")
        #expect(page.set == ["Plan"], "The session never set the field over the typing.")
        // The typing is saved on the version it was typed on, so the Marfa decides between the two.
        await editor.save()
        #expect(document.saves == [.init(edit: DocumentEdit(title: "Mine, half typed"), readAt: 1)])
    }

    @Test func aChangeElsewhereWhileTheTitleIsNotTypedInShowsInThePage() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item(title: "Plan"))
        let (editor, page) = await withTitlePage(document, rescue: scratch.rescue)

        document.change(title: "Renamed elsewhere")

        #expect(await eventually { editor.title == "Renamed elsewhere" })
        #expect(page.field == "Renamed elsewhere")
        #expect(page.offered == ["Renamed elsewhere"])
        #expect(editor.notices.isEmpty)
        // What is typed next builds on the title that was shown.
        page.type("Renamed elsewhere, then here")
        page.tell()
        await editor.save()
        #expect(document.saves == [.init(edit: DocumentEdit(title: "Renamed elsewhere, then here"), readAt: 2)])
    }

    /// A save asked for while the page answers an offered title runs once that update ends, and the body it sends is
    /// not replaced while the save waits in the Marfa's queue.
    @Test func aSaveAskedForWhileThePageAnswersForTheTitleRunsAfterItAndKeepsTheBody() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item(title: "Plan", body: "Old"))
        document.answer = .queued
        let (editor, page) = await withTitlePage(document, rescue: scratch.rescue)
        var saving: Task<Void, Never>?
        page.whileOffered = {
            page.whileOffered = nil
            editor.bodyEdited("Mine")
            // The save is a job, so it waits for the update that offers the title, and is not awaited here.
            saving = Task { await editor.save() }
        }

        document.change(title: "Renamed elsewhere", body: "Theirs")

        #expect(await eventually { page.offered == ["Renamed elsewhere"] && saving != nil })
        await saving?.value
        #expect(document.saves.count == 1)
        try await reach { document.handledUpdates >= 1 }
        #expect(editor.body == "Mine", "Nothing is replaced while a save of this editor waits in the queue.")
    }

    /// Typing over an offered title before the session hears the page took it stays, and is saved after the update.
    ///
    /// The page took the offered title, and before its answer reached the session the person typed over it, asked for
    /// a save and typed again. The save waits for the update, the session keeps the typing it heard of over the
    /// offered title, and the field keeps the rest, which is saved once it reaches the session.
    @Test func typingOverAnOfferedTitleBeforeThePageAnswersStaysAndIsSaved() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item(title: "Plan"))
        let (editor, page) = await withTitlePage(document, rescue: scratch.rescue)
        var saving: Task<Void, Never>?
        page.whenShown = {
            page.whenShown = nil
            page.type("Theirs, mine")
            page.tell()
            // The save is a job, so it waits for the update that offers the title, and is not awaited here.
            saving = Task { await editor.save() }
            page.type("Theirs, mine, more")
        }

        document.change(title: "Theirs")

        #expect(await eventually { saving != nil })
        await saving?.value
        // The page's report of the last typing, on its way while the page answered, reaches the session.
        page.tell()
        #expect(await eventually { editor.title == "Theirs, mine, more" })
        #expect(page.field == "Theirs, mine, more", "The field keeps what the person is typing.")
        #expect(page.set == ["Plan"], "Only the first showing set the field outright.")
        await editor.save()
        #expect(document.current?.title == "Theirs, mine, more")
    }

    @Test func anOfferThePageDidNotAnswerIsMadeAgain() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item(title: "Plan"))
        let (editor, page) = await withTitlePage(document, rescue: scratch.rescue)
        page.unansweredOffers = 1

        document.change(title: "Renamed elsewhere")

        #expect(await eventually { page.offered == ["Renamed elsewhere"] })
        #expect(editor.title == "Plan", "The session holds no title the page may not show.")
        #expect(page.field == "Plan")
        #expect(await eventually { page.field == "Renamed elsewhere" && editor.title == "Renamed elsewhere" })
        #expect(page.offered == ["Renamed elsewhere", "Renamed elsewhere"])
        #expect(document.saves.isEmpty)
    }

    @Test func aTitleAnInputMethodIsComposingIsLeftUntilItIsDone() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item(title: "Plan"))
        let (editor, page) = await withTitlePage(document, rescue: scratch.rescue)
        page.isComposing = true

        document.change(title: "Renamed elsewhere")

        #expect(await eventually { page.offered == ["Renamed elsewhere"] })
        #expect(page.field == "Plan")
        #expect(editor.title == "Plan")
        // The composition ends with nothing typed, and the title from elsewhere shows.
        page.isComposing = false
        #expect(await eventually { page.field == "Renamed elsewhere" && editor.title == "Renamed elsewhere" })
        #expect(document.saves.isEmpty)
    }

    @Test func aPageThatCannotHandItsTitleOverSavesTheTitleHeldAndSaysSo() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item())
        let unsaved = UnsavedText()
        let (editor, page) = await withTitlePage(document, unsavedText: unsaved, rescue: scratch.rescue)
        page.type("Typed title")
        page.tell()
        #expect(editor.title == "Typed title")
        page.titleHandOver = .failed("The page did not answer.")

        let report = await unsaved.flushAll(reportShown: true)

        #expect(!report.canProceed)
        #expect(report.failures.count == 1)
        #expect(report.failures.first?.name.contains("Title") == true)
        #expect(report.failures.first?.reason.contains("The page did not answer.") == true)
        #expect(document.current?.title == "Typed title")
        #expect(scratch.files.isEmpty)
    }

    @Test func textTheBodyHoldsThatTheSessionWasNeverToldIsSavedOnAQuit() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item())
        let unsaved = UnsavedText()
        let editor = session(document, unsavedText: unsaved, rescue: scratch.rescue)
        let page = FakePage()
        await editor.start()
        editor.attach(page)
        page.held = .text(HandedOverText(markdown: "Typed and not yet reported", generation: page.generation))

        let report = await unsaved.flushAll(reportShown: true)

        #expect(report.canProceed)
        #expect(document.current?.body == "Typed and not yet reported")
    }

    @Test func aPageThatCannotHandItsTextOverSavesTheTextHeldAndSaysSo() async throws {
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

        let report = await unsaved.flushAll(reportShown: true)

        #expect(!report.canProceed)
        #expect(report.failures.first?.reason.contains("The page did not answer.") == true)
        #expect(document.current?.body == "Typed text")
        #expect(scratch.files.isEmpty)
    }

    @Test func aPageThatCannotHandItsTextOverKeepsTheTextHeldInAFileWhenItsSaveFails() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item())
        document.answer = .failure
        let unsaved = UnsavedText()
        let editor = session(document, unsavedText: unsaved, rescue: scratch.rescue)
        let page = FakePage()
        await editor.start()
        editor.attach(page)
        editor.bodyEdited("Typed text")
        page.held = .failed("The page did not answer.")

        let report = await unsaved.flushAll(reportShown: true)

        let reason = try #require(report.failures.first?.reason)
        #expect(reason.contains("The page did not answer."))
        #expect(scratch.texts == ["Typed text"])
        #expect(reason.contains(try #require(scratch.files.first).path))
    }

    // MARK: Saves that are not kept

    @Test func aRefusedSaveKeepsTheTextTellsThePersonAndCanBeTriedAgain() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item())
        document.answer = .refused("Your Marfa won’t take this change.")
        let unsaved = UnsavedText()
        let editor = session(document, unsavedText: unsaved, rescue: scratch.rescue)
        await editor.start()
        editor.bodyEdited("Text the Marfa refuses")

        let first = await unsaved.flushAll(reportShown: true)
        #expect(first.failures.map(\.name) == ["Text in “Plan”"])
        #expect(first.failures.first?.reason.contains("Your Marfa won’t take this change.") == true)
        #expect(editor.body == "Text the Marfa refuses")
        let notice = try #require(editor.notices.first)
        #expect(notice.kind == .refused)
        #expect(notice.canTryAgain)
        #expect(editor.unsentText(of: notice) == "Text the Marfa refuses")
        #expect(scratch.texts == ["Text the Marfa refuses"])

        // Don't Quit changes nothing, so a later quit asks again, until the person chooses Quit Anyway.
        let second = await unsaved.flushAll(reportShown: true)
        #expect(!second.canProceed)
        unsaved.wentAhead()
        #expect(await unsaved.flushAll(reportShown: true).canProceed)
        #expect(document.saves.count == 1, "Refused text is not sent again until it changes or the person asks.")

        document.answer = .server
        await editor.tryAgain()
        #expect(document.current?.body == "Text the Marfa refuses")
        #expect(editor.notices.isEmpty)
        #expect(scratch.texts.isEmpty, "Once the text is saved, the file the session wrote for it goes.")
    }

    @Test func aSaveThatCannotReachTheCopyKeepsTheText() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item())
        document.answer = .failure
        let editor = session(document, rescue: scratch.rescue)
        await editor.start()
        editor.title = "Typed title"

        let outcome = await editor.flush(.title)

        guard case .failed(let reason) = outcome else {
            Issue.record("The flush was \(outcome).")
            return
        }
        #expect(reason.contains("The connection dropped."))
        #expect(editor.title == "Typed title")
        #expect(editor.notices.first?.kind == .couldNotKeep)
        #expect(scratch.texts == ["Typed title"])
    }

    @Test func aSaveHeldForSizeSaysWhyKeepsTheTextAndSendsOnceItIsShorter() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item(body: ""))
        document.sizeLimit = 250_000
        let editor = session(document, rescue: scratch.rescue)
        await editor.start()

        let atTheLimit = String(repeating: "a", count: 250_000)
        editor.bodyEdited(atTheLimit)
        await editor.save()
        #expect(document.saves.last?.edit.body?.count == 250_000, "A body of 250,000 characters is sent.")
        #expect(editor.notices.isEmpty)

        let over = atTheLimit + "b"
        editor.bodyEdited(over)
        await editor.save()
        let notice = try #require(editor.notices.first)
        #expect(notice.kind == .held)
        #expect(notice.reason == .stated("The text is too large to send. Shorten it to save it."))
        #expect(editor.body.count == 250_001, "The text stays where it was typed.")
        #expect(document.current?.body?.count == 250_000)

        await editor.save()
        #expect(document.saves.count == 2, "Held text is not sent again until it changes.")

        editor.bodyEdited(String(over.dropLast(1_000)))
        await editor.save()
        #expect(document.current?.body?.count == 249_001, "Shortened text is sent.")
        #expect(editor.notices.isEmpty)
    }

    @Test func aBlockedWriteKeepsItsNoticeAndTextUntilTheFinalAnswer() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item())
        document.answer = .held("Your Marfa hasn’t answered yet.")
        let editor = session(document, rescue: scratch.rescue)
        await editor.start()
        editor.bodyEdited("Text in a blocked write")
        await editor.save()
        #expect(editor.notices.map(\.kind) == [.held])

        // The final answer is a refusal: the notice changes, the text stays.
        let edit = DocumentEdit(body: "Text in a blocked write")
        document.settle(
            SaveSettlement(edit: edit, outcome: .refused(UnsentEdit(edit: edit, reason: "Your Marfa refused it."))))
        #expect(await eventually { editor.notices.map(\.kind) == [.refused] })
        #expect(editor.body == "Text in a blocked write")
        #expect(editor.unsentText(of: try #require(editor.notices.first)) == "Text in a blocked write")
        #expect(scratch.texts == ["Text in a blocked write"])
    }

    // MARK: Queued saves

    @Test func textTypedWhileASaveIsQueuedGoesToTheQueueAtOnceOnTheVersionBothWereReadAt() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item())
        document.answer = .queued
        let unsaved = UnsavedText()
        let editor = session(document, unsavedText: unsaved, rescue: scratch.rescue)
        await editor.start()

        editor.bodyEdited("First")
        #expect(await unsaved.flushAll(reportShown: true).canProceed, "Text queued in the working copy is durable.")
        editor.bodyEdited("Second")
        await editor.save()

        // The core moves the second edit onto the version the first makes, once the first is accepted
        // (`queue-and-verdicts/edit-on-answer`), so it waits in the queue and never only in memory.
        #expect(
            document.saves == [
                .init(edit: DocumentEdit(body: "First"), readAt: 1),
                .init(edit: DocumentEdit(body: "Second"), readAt: 1),
            ])
        #expect(await editor.flush(.body) == .kept)

        document.settle(SaveSettlement(edit: DocumentEdit(body: "First"), outcome: .saved(version: 2)))
        document.settle(SaveSettlement(edit: DocumentEdit(body: "Second"), outcome: .saved(version: 3)))
        document.answer = .server
        document.change(body: "Second", tell: false)
        document.change(body: "Second", tell: false)
        try await reach { document.handledSettlements >= 2 }
        editor.bodyEdited("Third")
        await editor.save()
        #expect(document.saves.last == .init(edit: DocumentEdit(body: "Third"), readAt: 3))
        #expect(document.copies.isEmpty)
        #expect(scratch.texts.isEmpty)
    }

    @Test func aQuitDoesNotWaitForeverOnAnUnansweredQueuedSave() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item())
        document.answer = .queued
        let editor = session(document, rescue: scratch.rescue)
        await editor.start()
        editor.bodyEdited("First")
        await editor.save()
        editor.bodyEdited("Second")

        let outcome = await editor.flush(.body)

        #expect(outcome == .kept)
        #expect(document.saves.map(\.edit.body) == ["First", "Second"])
    }

    @Test func theMarfaShowingASaveAtOnceIsNotTakenForAChangeElsewhere() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item())
        let editor = session(document, rescue: scratch.rescue)
        let page = FakePage()
        await editor.start()
        editor.attach(page)
        let shown = page.shown.count
        editor.bodyEdited("Mine")

        await editor.save()
        try await reach { document.handledUpdates >= 1 }

        #expect(editor.body == "Mine")
        #expect(editor.notices.isEmpty)
        #expect(page.shown.count == shown, "The page is not given its own text back.")
    }

    // MARK: Conflicts and other windows

    @Test func aConflictKeptAsACopyKeepsBothTextsAndTellsThePerson() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item(body: "Old"))
        let editor = session(document, rescue: scratch.rescue)
        await editor.start()
        document.change(body: "Written elsewhere", tell: false)
        editor.bodyEdited("Mine")

        let outcome = await editor.flush(.body)

        #expect(outcome == .kept)
        #expect(document.current?.body == "Written elsewhere")
        #expect(document.copies["copy-1"]?.body == "Mine", "The person’s text is in the copy.")
        #expect(editor.notices.map(\.kind) == [.keptAsCopy("copy-1")])
        #expect(editor.body == "Written elsewhere", "Nothing was typed since, so the editor shows what the item holds.")
    }

    @Test func oneItemOpenInTwoWindowsLosesNeitherWindowsText() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item(body: "Old"))
        let first = session(document, rescue: scratch.rescue)
        let second = session(document, rescue: scratch.rescue)
        await first.start()
        await second.start()

        first.bodyEdited("Typed in the first window")
        second.bodyEdited("Typed in the second window")
        _ = await first.flush(.body)
        #expect(await eventually { !second.notices.isEmpty }, "The second window is told the item changed.")
        #expect(second.notices.first?.kind == .changedElsewhere)
        #expect(second.body == "Typed in the second window", "A change elsewhere never replaces unsaved typing.")

        let outcome = await second.flush(.body)

        #expect(outcome == .kept)
        #expect(document.current?.body == "Typed in the first window")
        #expect(document.copies.values.map(\.body) == ["Typed in the second window"])
    }

    @Test func aWindowThatIsNotTypingFollowsTheOtherWindow() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item(body: "Old"))
        let first = session(document, rescue: scratch.rescue)
        let second = session(document, rescue: scratch.rescue)
        let page = FakePage()
        await first.start()
        await second.start()
        second.attach(page)

        first.bodyEdited("From the first window")
        _ = await first.flush(.body)

        #expect(await eventually { second.body == "From the first window" })
        #expect(page.shown.last == "From the first window")
        second.bodyEdited("And on from there")
        _ = await second.flush(.body)
        #expect(document.current?.body == "And on from there")
        #expect(document.copies.isEmpty, "The second window saved from the version it had taken up.")
    }

    // MARK: Changes while typing and deletion

    @Test func aChangeElsewhereWhileTypingKeepsTheTypingAndSavesItAsACopy() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item(body: "Old"))
        let editor = session(document, rescue: scratch.rescue)
        let page = FakePage()
        await editor.start()
        editor.attach(page)
        let shown = page.shown.count
        editor.bodyEdited("Mine, half typed")

        document.change(body: "Theirs")

        #expect(await eventually { editor.notices.map(\.kind) == [.changedElsewhere] })
        #expect(editor.body == "Mine, half typed")
        #expect(page.shown.count == shown, "The page keeps what the person is typing.")
        _ = await editor.flush(.body)
        #expect(document.current?.body == "Theirs")
        #expect(document.copies["copy-1"]?.body == "Mine, half typed")
    }

    @Test func aChangeElsewhereWhileNotTypingIsShownAndLaterEditsBuildOnIt() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item(title: "Plan", body: "Old"))
        let editor = session(document, rescue: scratch.rescue)
        let page = FakePage()
        await editor.start()
        editor.attach(page)

        document.change(title: "Renamed elsewhere", body: "Changed elsewhere")

        #expect(await eventually { editor.body == "Changed elsewhere" && editor.title == "Renamed elsewhere" })
        #expect(page.shown.last == "Changed elsewhere")
        #expect(editor.notices.isEmpty)
        editor.bodyEdited("Continued")
        await editor.save()
        #expect(document.saves.last == .init(edit: DocumentEdit(body: "Continued"), readAt: 2))
    }

    @Test func anItemDeletedElsewhereWhileOpenKeepsWhatIsTypedAndSaysSo() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = ReportingDocument(FakeDocument(item()))
        let editor = session(document, rescue: scratch.rescue)
        await editor.start()
        #expect(editor.phase == .ready)

        document.base.delete()
        document.report(.gone)
        #expect(await eventually { editor.phase == .gone })
        #expect(editor.notices.first?.kind == .deleted)
        #expect(editor.canEdit, "What was open stays open, so what the person typed is not taken away.")

        editor.bodyEdited("Typed after the deletion")
        let outcome = await editor.flush(.body)

        guard case .failed = outcome else {
            Issue.record("The flush was \(outcome), though the item is gone.")
            return
        }
        #expect(editor.body == "Typed after the deletion")
        #expect(scratch.texts == ["Typed after the deletion"])
    }

    @Test func anItemTheCopyDoesNotHoldIsGone() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item())
        document.delete()
        let editor = session(document, rescue: scratch.rescue)

        await editor.start()

        #expect(editor.phase == .gone)
        #expect(!editor.canEdit)
        #expect(await editor.flush(.body) == .nothingToSave)
    }

    @Test func readOnlyAdviceDoesNotStopEditing() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item(readOnly: true))
        let editor = session(document, rescue: scratch.rescue)
        await editor.start()
        #expect(editor.readOnly)

        editor.bodyEdited("Edited anyway")
        _ = await editor.flush(.body)

        #expect(document.current?.body == "Edited anyway")
        #expect(editor.notices.isEmpty)
    }

    // MARK: Text held byte for byte

    @Test func anItemOpenedAndLeftAloneIsNeverSaved() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let body = "line one  \r\nline two\t\r\n\u{00E9} and e\u{0301}\n\n   "
        let document = FakeDocument(item(title: "  Spaced  ", body: body))
        let unsaved = UnsavedText()
        let editor = session(document, unsavedText: unsaved, rescue: scratch.rescue)
        await editor.start()

        // The page reports the text it was given, as it does when it settles.
        editor.bodyEdited(body)
        _ = await unsaved.flushAll(reportShown: true)
        await editor.stop()

        #expect(sameBytes(editor.body, body))
        #expect(editor.title == "  Spaced  ")
        #expect(document.saves.isEmpty)
    }

    @Test func aChangeOnlyInHowACharacterIsComposedIsStillAChange() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item(body: "caf\u{00E9}"))
        let editor = session(document, rescue: scratch.rescue)
        await editor.start()

        editor.bodyEdited("cafe\u{0301}")
        await editor.save()

        #expect(Array(document.current?.body?.utf8 ?? "".utf8) == Array("cafe\u{0301}".utf8))
        #expect(document.saves.count == 1)
    }

    @Test func aSaveSendsOnlyThePartThatChanged() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item(title: "Plan", body: "Old"))
        let editor = session(document, rescue: scratch.rescue)
        await editor.start()

        editor.title = "Plan B"
        await editor.save()

        #expect(document.saves == [.init(edit: DocumentEdit(title: "Plan B"), readAt: 1)])
    }

    @Test func aTextTheMarfaHoldsEmptyOrAbsentOpensAsEmpty() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(ItemText(id: "item-1", title: nil, body: nil, version: 3))
        let editor = session(document, rescue: scratch.rescue)
        await editor.start()
        #expect(editor.title.isEmpty && editor.body.isEmpty)
        editor.bodyEdited("")
        await editor.stop()
        #expect(document.saves.isEmpty)
    }
}
