import BrowserCore
import Foundation
import Testing

@testable import ItemEditor

@MainActor
struct EditorSessionTests {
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
        let report = await unsaved.flushAll()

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

        let report = await unsaved.flushAll()

        #expect(report.canProceed)
        #expect(document.saves == [.init(edit: DocumentEdit(title: "Renamed"), readAt: 1)])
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

    @Test func textTheBodyHoldsThatTheSessionWasNeverToldIsSavedOnAQuit() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item())
        let unsaved = UnsavedText()
        let editor = session(document, unsavedText: unsaved, rescue: scratch.rescue)
        let page = FakePage()
        await editor.start()
        editor.attach(page)
        page.held = .text("Typed and not yet reported")

        let report = await unsaved.flushAll()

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

        let report = await unsaved.flushAll()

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

        let report = await unsaved.flushAll()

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

        let first = await unsaved.flushAll()
        #expect(first.failures.map(\.name) == ["Text in “Plan”"])
        #expect(first.failures.first?.reason.contains("Your Marfa won’t take this change.") == true)
        #expect(editor.body == "Text the Marfa refuses")
        let notice = try #require(editor.notices.first)
        #expect(notice.kind == .refused)
        #expect(notice.canTryAgain)
        #expect(editor.unsentText(of: notice) == "Text the Marfa refuses")
        #expect(scratch.texts == ["Text the Marfa refuses"])

        // Don't Quit changes nothing, so a later quit asks again, until the person chooses Quit Anyway.
        let second = await unsaved.flushAll()
        #expect(!second.canProceed)
        unsaved.wentAhead()
        #expect(await unsaved.flushAll().canProceed)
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
        #expect(notice.message.hasPrefix("The text is too large to send."))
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
        #expect(await unsaved.flushAll().canProceed, "Text queued in the working copy is durable.")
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
        #expect(await takesAnswers(editor, for: .body))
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
        try await Task.sleep(for: .milliseconds(100))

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
        _ = await unsaved.flushAll()
        await editor.stop()

        #expect(editor.body == body)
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
