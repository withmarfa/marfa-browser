import BrowserCore
import Foundation
import TestSupport
import Testing

@testable import ItemEditor

/// Text that reaches the session late, out of turn or after a save went wrong, and is never lost or written over newer
/// text.
@MainActor
struct EditorSessionKeepingTests {
    // MARK: Late reports from the page

    @Test func aLateReportOfTextTypedBeforeAChangeElsewhereIsSavedOnTheVersionItWasTypedOn() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item(body: "Old"))
        let editor = session(document, rescue: scratch.rescue)
        let page = FakePage()
        await editor.start()
        editor.attach(page)
        let typedOn = page.generation
        document.change(body: "Theirs")
        #expect(await eventually { page.shown.last == "Theirs" })

        // The person typed into the old text just before the page took the new.
        editor.bodyEdited("Old and mine", generation: typedOn)

        #expect(await eventually { document.saves.count == 1 })
        #expect(document.saves == [.init(edit: DocumentEdit(body: "Old and mine"), readAt: 1)])
        #expect(document.current?.body == "Theirs", "Another writer’s text is never written over.")
        #expect(document.copies.values.map(\.body) == ["Old and mine"], "The Marfa keeps the late text as a copy.")
        #expect(editor.body == "Theirs")
        #expect(page.shown.last == "Theirs", "The page keeps showing what the item holds.")
        #expect(await eventually { editor.notices.contains { $0.kind == .keptAsCopy("copy-1") } })
    }

    @Test func aLateReportTheMarfaCannotTakeIsKeptInAFileAndThePersonIsTold() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item(body: "Old"))
        let editor = session(document, rescue: scratch.rescue)
        let page = FakePage()
        await editor.start()
        editor.attach(page)
        let typedOn = page.generation
        document.change(body: "Theirs")
        #expect(await eventually { page.shown.last == "Theirs" })
        document.answer = .refused("Your Marfa won’t take this change.")

        editor.bodyEdited("Old and mine", generation: typedOn)

        #expect(await eventually { scratch.texts == ["Old and mine"] })
        let notice = try #require(editor.notices.first { $0.kind == .keptInFile })
        #expect(editor.unsentText(of: notice) == "Old and mine")
        #expect(notice.file != nil)
        guard case .failed(let reason) = await editor.flush(.body) else {
            Issue.record("A quit lists the late text until its notice is dismissed.")
            return
        }
        #expect(reason.contains(try #require(notice.file).path))
        editor.dismiss(notice)
        #expect(await editor.flush(.body) == .nothingToSave, "The person has read where the late text is.")
    }

    @Test func aReportFromAShowingTheSessionNoLongerKnowsIsKeptInAFileAndNotSaved() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item(body: "Old"))
        let editor = session(document, rescue: scratch.rescue)
        let page = FakePage()
        await editor.start()
        editor.attach(page)
        let typedOn = page.generation
        for n in 0..<12 {
            document.change(body: "Theirs \(n)")
            #expect(await eventually { page.shown.last == "Theirs \(n)" })
        }

        editor.bodyEdited("Typed long ago", generation: typedOn)

        #expect(scratch.texts == ["Typed long ago"])
        #expect(editor.notices.map(\.kind) == [.keptInFile])
        #expect(editor.body == "Theirs 11")
        try await Task.sleep(for: .milliseconds(100))
        #expect(document.saves.isEmpty, "Text whose version is not known is never sent.")
    }

    @Test func textAFlushTakesFromAShowingThePageReplacedMeanwhileIsSavedOnTheVersionItWasTypedOn() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item(body: "Old"))
        let editor = session(document, rescue: scratch.rescue)
        let page = FakePage()
        await editor.start()
        editor.attach(page)
        // The page hands over text typed into the old text, and its answer comes after the page took the new.
        page.held = .text(HandedOverText(markdown: "Old and mine", generation: page.generation))
        page.hold()
        let flush = Task { await editor.flush(.body) }
        #expect(await eventually { page.handOvers == 1 })
        document.change(body: "Theirs")
        #expect(await eventually { page.shown.last == "Theirs" })

        await page.release()
        _ = await flush.value

        #expect(await eventually { document.saves.count == 1 })
        #expect(document.saves == [.init(edit: DocumentEdit(body: "Old and mine"), readAt: 1)])
        #expect(document.current?.body == "Theirs", "Another writer’s text is never written over.")
        #expect(document.copies.values.map(\.body) == ["Old and mine"], "The Marfa keeps the typed text as a copy.")
        #expect(editor.body == "Theirs")
        #expect(page.shown.last == "Theirs", "The page keeps showing what the item holds.")
    }

    @Test func textAClosingEditorTakesFromAShowingThePageHadNotReplacedYetIsSavedOnTheVersionItWasTypedOn()
        async throws
    {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item(body: "Old"))
        let editor = session(document, rescue: scratch.rescue)
        let page = FakePage()
        await editor.start()
        editor.attach(page)
        let typedOn = page.generation
        document.change(body: "Theirs")
        #expect(await eventually { page.shown.last == "Theirs" })
        // The page had not taken in the new text when the close asked it, so it hands over text typed into the old.
        page.held = .text(HandedOverText(markdown: "Old and mine", generation: typedOn))

        await editor.stop()

        #expect(await eventually { document.saves.count == 1 })
        #expect(document.saves == [.init(edit: DocumentEdit(body: "Old and mine"), readAt: 1)])
        #expect(document.current?.body == "Theirs", "Another writer’s text is never written over.")
        #expect(document.copies.values.map(\.body) == ["Old and mine"], "The Marfa keeps the typed text as a copy.")
    }

    // MARK: Files of text that was not saved

    @Test func twoWindowsWhoseSavesAreRefusedEachKeepTheirTextInAFileOfItsOwn() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item(body: "Old"))
        document.answer = .refused("Your Marfa won’t take this change.")
        let first = session(document, rescue: scratch.rescue)
        let second = session(document, rescue: scratch.rescue)
        await first.start()
        await second.start()

        first.bodyEdited("From the first window")
        second.bodyEdited("From the second window")
        _ = await first.flush(.body)
        _ = await second.flush(.body)

        #expect(scratch.texts == ["From the first window", "From the second window"])
    }

    @Test func aFlushSaysKeptOnlyWhenAFileHoldsExactlyTheTextNow() async throws {
        let scratch = Scratch()
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: scratch.directory.path)
            scratch.remove()
        }
        let document = FakeDocument(item(body: "Old"))
        document.answer = .refused("Your Marfa won’t take this change.")
        let unsaved = UnsavedText()
        let editor = session(document, unsavedText: unsaved, rescue: scratch.rescue)
        await editor.start()

        editor.bodyEdited("A")
        guard !(await unsaved.flushAll(reportShown: true).canProceed) else {
            Issue.record("The first flush of refused text says it was not saved.")
            return
        }
        unsaved.wentAhead()
        #expect(await editor.flush(.body) == .kept, "The person went ahead, and a file holds the text.")

        // Nothing more can be written to the folder, so newer text has no file.
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: scratch.directory.path)
        editor.bodyEdited("AB")
        _ = await editor.flush(.body)
        let outcome = await editor.flush(.body)

        guard case .failed = outcome else {
            Issue.record("The flush was \(outcome), though no file holds “AB”.")
            return
        }
        #expect(scratch.texts == ["A"])
    }

    @Test func aFileWhoseTextWasRemovedIsWrittenAgainAndNamedByTheNextFlush() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item(body: "Old"))
        document.answer = .refused("Your Marfa won’t take this change.")
        let editor = session(document, rescue: scratch.rescue)
        await editor.start()
        editor.bodyEdited("A")
        _ = await editor.flush(.body)
        for file in scratch.files { try FileManager.default.removeItem(at: file) }

        guard case .failed(let reason) = await editor.flush(.body) else {
            Issue.record("The flush names the file written again.")
            return
        }
        #expect(scratch.texts == ["A"])
        #expect(reason.contains(try #require(scratch.files.first).path))
    }

    @Test func aConflictKeptAsACopyNeverRemovesAFileThatHoldsNewerText() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item(body: "Old"))
        document.answer = .queued
        let editor = session(document, rescue: scratch.rescue)
        await editor.start()
        editor.bodyEdited("A")
        await editor.save()
        document.answer = .refused("Your Marfa won’t take this change.")
        editor.bodyEdited("AB")
        _ = await editor.flush(.body)
        #expect(scratch.texts == ["AB"])

        document.settle(
            SaveSettlement(
                edit: DocumentEdit(body: "A"),
                outcome: .keptAsCopy(
                    copyID: "copy-9", fields: ["body"], copied: DocumentEdit(body: "A"), version: 1)))

        #expect(await eventually { editor.notices.contains { $0.kind == .keptAsCopy("copy-9") } })
        #expect(scratch.texts == ["AB"], "Only text that is in the copy lets its file go.")
        #expect(editor.body == "AB")
    }

    @Test func aNoticeFollowsItsTextWhenAFailedHandOverWritesANewerFile() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item(body: "Old"))
        document.answer = .refused("Your Marfa won’t take this change.")
        let editor = session(document, rescue: scratch.rescue)
        let page = FakePage()
        await editor.start()
        editor.attach(page)
        editor.bodyEdited("A")
        _ = await editor.flush(.body)
        let first = try #require(editor.notices.first { $0.kind == .refused }?.file)

        editor.bodyEdited("AB")
        page.held = .failed("The page did not answer.")
        _ = await editor.flush(.body)

        let notice = try #require(editor.notices.first { $0.kind == .refused })
        let file = try #require(notice.file)
        #expect(file != first, "The hand-over wrote a newer file.")
        #expect(FileManager.default.fileExists(atPath: file.path), "Show in Finder finds the file.")
        #expect(notice.reason == .stated("Your Marfa won’t take this change."))
        #expect(scratch.files == [file])
        #expect(scratch.texts == ["AB"])
    }

    @Test func aNoticeFollowsItsTextWhenItsFileIsWrittenAgain() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item(body: "Old"))
        document.answer = .refused("Your Marfa won’t take this change.")
        let editor = session(document, rescue: scratch.rescue)
        await editor.start()
        editor.bodyEdited("A")
        _ = await editor.flush(.body)
        let first = try #require(editor.notices.first?.file)
        // Changed outside the app, so the file no longer holds the text and its name stays taken.
        try Data("changed".utf8).write(to: first)

        let outcome = await editor.flush(.body)

        let file = try #require(editor.notices.first?.file)
        let reason = "Your Marfa won’t take this change. A copy of your text is in \(file.path)."
        #expect(outcome == .failed(reason: reason), "The flush names the file written again.")
        #expect(file != first)
        #expect(FileManager.default.fileExists(atPath: file.path))
        #expect(scratch.texts == ["A", "changed"], "The file changed outside the app stays.")
    }

    @Test func eachInputRefusedInAFoldedSectionHasAFileAndANoticeOfItsOwn() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let editor = session(FakeDocument(item()), rescue: scratch.rescue)
        await editor.start()

        editor.keepRefusedText("one")
        editor.keepRefusedText("two")
        editor.pageTrouble("The editor couldn’t make that change, so your text is as it was.")

        #expect(scratch.texts == ["one", "two"])
        let folded = editor.notices.filter { $0.kind == .foldedText }
        #expect(folded.compactMap { editor.unsentText(of: $0) } == ["one", "two"])
        #expect(folded.allSatisfy { $0.file != nil })
        #expect(editor.notices.filter { $0.kind == .pageTrouble }.count == 1, "Page trouble replaces only itself.")
    }

    // MARK: Files the person changed

    /// A session whose body "A" was refused and is in a file, and that file.
    private func refusedIntoAFile(_ scratch: Scratch) async throws -> (EditorSession, FakeDocument, URL) {
        let document = FakeDocument(item(body: "Old"))
        document.answer = .refused("Your Marfa won’t take this change.")
        let editor = session(document, rescue: scratch.rescue)
        await editor.start()
        editor.bodyEdited("A")
        _ = await editor.flush(.body)
        let file = try #require(editor.notices.first { $0.kind == .refused }?.file)
        #expect(scratch.texts == ["A"])
        return (editor, document, file)
    }

    @Test func aFileThePersonChangedStaysWhenItsTextIsSaved() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let (editor, document, file) = try await refusedIntoAFile(scratch)
        try Data("A and my notes".utf8).write(to: file)

        document.answer = .server
        await editor.tryAgain()

        #expect(document.current?.body == "A")
        #expect(editor.notices.isEmpty)
        #expect(
            try Data(contentsOf: file) == Data("A and my notes".utf8), "The person's changes stay where they put them.")
        #expect(scratch.files == [file])
    }

    @Test func aFileThePersonChangedStaysBesideTheFileOfNewerText() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let (editor, document, first) = try await refusedIntoAFile(scratch)
        try Data("A and my notes".utf8).write(to: first)

        editor.bodyEdited("AB")
        _ = await editor.flush(.body)

        let notice = try #require(editor.notices.first { $0.kind == .refused })
        let file = try #require(notice.file)
        #expect(file != first)
        #expect(try Data(contentsOf: first) == Data("A and my notes".utf8))
        #expect(scratch.texts == ["A and my notes", "AB"])

        document.answer = .server
        await editor.tryAgain()
        #expect(document.current?.body == "AB")
        #expect(
            scratch.files == [first], "The file the session wrote goes once its text is saved; the changed one stays.")
    }

    @Test func aFileThePersonDeletedIsNotWrittenAgainOnceItsTextIsSaved() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let (editor, document, file) = try await refusedIntoAFile(scratch)
        try FileManager.default.removeItem(at: file)

        document.answer = .server
        await editor.tryAgain()

        #expect(document.current?.body == "A")
        #expect(editor.notices.isEmpty)
        #expect(scratch.files.isEmpty)
    }

    @Test func textStillNotSavedGoesToANewFileWhenThePersonDeletedItsFile() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let (editor, _, first) = try await refusedIntoAFile(scratch)
        try FileManager.default.removeItem(at: first)

        editor.bodyEdited("AB")
        _ = await editor.flush(.body)

        let file = try #require(editor.notices.first { $0.kind == .refused }?.file)
        #expect(FileManager.default.fileExists(atPath: file.path))
        #expect(scratch.texts == ["AB"])
    }

    @Test func aFileThatCannotBeReadIsLeftInPlace() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let (editor, document, file) = try await refusedIntoAFile(scratch)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: file.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path) }

        document.answer = .server
        await editor.tryAgain()

        #expect(document.current?.body == "A")
        #expect(
            FileManager.default.fileExists(atPath: file.path),
            "A file the app cannot read is not known to hold its text.")
    }

    @Test func aRefusedNoticeGoesOnceItsTextArrivesFromElsewhere() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let (editor, document, _) = try await refusedIntoAFile(scratch)

        document.change(body: "A")
        #expect(await eventually { editor.unkeptText.isEmpty })

        #expect(editor.notices.isEmpty, "The item holds the text, so there is nothing to try again.")
        #expect(scratch.files.isEmpty, "The file the session wrote goes once the item holds its text.")
        #expect(!editor.hasTextNotKept)
    }

    @Test func aFileThePersonChangedStaysOnceItsTextArrivesFromElsewhere() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let (editor, document, file) = try await refusedIntoAFile(scratch)
        try Data("A and my notes".utf8).write(to: file)

        document.change(body: "A")
        #expect(await eventually { editor.unkeptText.isEmpty })

        #expect(editor.notices.isEmpty)
        #expect(try Data(contentsOf: file) == Data("A and my notes".utf8))
        #expect(scratch.files == [file])
    }

    @Test func aFileThePersonDeletedIsNotWrittenAgainOnceItsTextArrivesFromElsewhere() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let (editor, document, file) = try await refusedIntoAFile(scratch)
        try FileManager.default.removeItem(at: file)

        document.change(body: "A")
        #expect(await eventually { editor.unkeptText.isEmpty })

        #expect(editor.notices.isEmpty)
        #expect(scratch.files.isEmpty)
    }

    @Test func aRefusedNoticeStaysWhenOtherTextArrivesFromElsewhere() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let (editor, document, file) = try await refusedIntoAFile(scratch)

        document.change(body: "Theirs")
        #expect(await eventually { editor.notices.contains { $0.kind == .changedElsewhere } })

        let notice = try #require(editor.notices.first { $0.kind == .refused })
        #expect(notice.canTryAgain)
        #expect(notice.file == file)
        #expect(editor.body == "A")
    }

    @Test func aRefusedNoticeStaysWhenTextOtherThanItsOwnArrivesFromElsewhere() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let (editor, document, file) = try await refusedIntoAFile(scratch)
        editor.bodyEdited("AB")

        document.change(body: "AB")
        #expect(await eventually { editor.unkeptText.isEmpty })

        let notice = try #require(
            editor.notices.first { $0.kind == .refused }, "The item holds “AB”, not the refused “A”.")
        #expect(notice.file == file)
        #expect(scratch.texts == ["A"], "The file of the refused text stays, and its notice names it.")
        #expect(!editor.offersTryAgain(notice), "The item holds what the editor shows, so there is nothing to send.")
    }

    // MARK: After a copy

    @Test func textTypedWhileASaveBecameACopyIsHeldAndNeverSentOnTheOldVersion() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item(body: "Old"))
        let unsaved = UnsavedText()
        let editor = session(document, unsavedText: unsaved, rescue: scratch.rescue)
        let page = FakePage()
        await editor.start()
        editor.attach(page)
        document.change(body: "Written elsewhere", tell: false)
        document.pause = .milliseconds(300)
        editor.bodyEdited("Mine")
        let saving = Task { await editor.save() }
        #expect(await eventually { document.saves.count == 1 })
        editor.bodyEdited("Mine and more")
        await saving.value
        #expect(document.copies["copy-1"]?.body == "Mine")

        await editor.save()

        #expect(document.saves.count == 1, "Nothing more goes to the item on the version its copy was made from.")
        #expect(document.current?.body == "Written elsewhere")
        #expect(editor.body == "Mine and more")
        #expect(scratch.texts == ["Mine and more"])
        let notice = try #require(editor.notices.first { $0.kind == .keptAsCopy("copy-1") })
        #expect(editor.unsentText(of: notice) == "Mine and more")
        #expect(notice.file != nil)
        #expect(
            !(await unsaved.flushAll(reportShown: true).canProceed),
            "A notice that only shows acknowledges nothing.")
        editor.dismiss(try #require(editor.notices.first { $0.kind == .keptAsCopy("copy-1") }))
        #expect(
            await unsaved.flushAll(reportShown: true).canProceed,
            "Dismissing the notice acknowledges the text it names.")

        editor.bodyEdited("Mine and more again")
        await editor.save()
        #expect(scratch.texts == ["Mine and more again"], "The newer file takes the place of this editor’s older one.")
        guard case .failed = await editor.flush(.body) else {
            Issue.record("Text that changed after it was acknowledged is asked about again.")
            return
        }
        #expect(document.saves.count == 1)

        await editor.showItemText()
        #expect(editor.body == "Written elsewhere")
        #expect(page.shown.last == "Written elsewhere")
        #expect(scratch.texts == ["Mine and more again"], "The text typed since stays in its file.")
        editor.bodyEdited("Written elsewhere, and on")
        await editor.save()
        #expect(document.saves.last == .init(edit: DocumentEdit(body: "Written elsewhere, and on"), readAt: 2))
        #expect(document.current?.body == "Written elsewhere, and on")
    }

    @Test func textTypedWhileTheItemIsReadAfterACopyIsHeldAndNeverReplaced() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item(body: "Old"))
        let unsaved = UnsavedText()
        let editor = session(document, unsavedText: unsaved, rescue: scratch.rescue)
        let page = FakePage()
        await editor.start()
        editor.attach(page)
        document.change(body: "Theirs", tell: false)
        editor.bodyEdited("Mine")
        let readsBefore = document.reads
        document.readPause = .milliseconds(300)
        let saving = Task { await editor.save() }
        #expect(
            await eventually { document.reads > readsBefore }, "The save became a copy, and the item is read again.")
        editor.bodyEdited("Mine and more")
        await saving.value

        #expect(document.copies["copy-1"]?.body == "Mine")
        #expect(editor.body == "Mine and more", "The text typed during the read stays in the editor.")
        #expect(page.shown.last != "Theirs")
        #expect(editor.holdsTextOfACopy)
        #expect(scratch.texts == ["Mine and more"], "The text typed during the read is in a file.")
        #expect(document.current?.body == "Theirs")
        #expect(
            !(await unsaved.flushAll(reportShown: true).canProceed),
            "The held text is listed until it is acknowledged.")
    }

    @Test func textTypedBehindAQueuedSaveGoesOnItsOwnSoTheCoreCanSendItToACopy() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item(title: "Plan", body: "Old"))
        document.answer = .queued
        let editor = session(document, rescue: scratch.rescue)
        await editor.start()
        editor.bodyEdited("A")
        await editor.save()

        editor.title = "Renamed"
        editor.bodyEdited("AB")
        await editor.save()

        // `queue-and-verdicts/edit-follows-copy` moves only an edit that changes nothing but the kept fields.
        #expect(
            document.saves == [
                .init(edit: DocumentEdit(body: "A"), readAt: 1),
                .init(edit: DocumentEdit(title: "Renamed"), readAt: 1),
                .init(edit: DocumentEdit(body: "AB"), readAt: 1),
            ])
    }

    @Test func aSaveQueuedBeforeACopyThatFollowsTheCopyLeavesTheEditorOnTheItem() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item(body: "Old"))
        document.answer = .queued
        let editor = session(document, rescue: scratch.rescue)
        let page = FakePage()
        await editor.start()
        editor.attach(page)
        editor.bodyEdited("A")
        await editor.save()
        editor.bodyEdited("AB")
        await editor.save()
        document.change(body: "Theirs", tell: false)

        document.settle(
            SaveSettlement(
                edit: DocumentEdit(body: "A"),
                outcome: .keptAsCopy(
                    copyID: "copy-9", fields: ["body"], copied: DocumentEdit(body: "A"), version: 2)))
        #expect(await eventually { editor.holdsTextOfACopy })
        document.settle(
            SaveSettlement(
                edit: DocumentEdit(body: "AB"),
                outcome: .keptAsCopy(
                    copyID: "copy-9", fields: ["body"], copied: DocumentEdit(body: "AB"), version: 2)))

        #expect(await eventually { !editor.holdsTextOfACopy }, "Everything typed is in the copy.")
        #expect(editor.body == "Theirs")
        #expect(page.shown.last == "Theirs")
        let notices = editor.notices.filter { $0.kind == .keptAsCopy("copy-9") }
        #expect(notices.count == 1)
        #expect(notices.first?.file == nil)
        #expect(notices.first?.unsent == nil, "Nothing typed since waits outside the copy.")
        #expect(scratch.files.isEmpty, "The file of text that is now in the copy goes.")
    }

    @Test func aSaveQueuedBeforeACopyThatLandsOnTheItemIsSaidToBeSaved() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item(body: "Old"))
        document.answer = .queued
        let unsaved = UnsavedText()
        let editor = session(document, unsavedText: unsaved, rescue: scratch.rescue)
        await editor.start()
        editor.bodyEdited("A")
        await editor.save()
        editor.bodyEdited("AB")
        await editor.save()

        document.settle(
            SaveSettlement(
                edit: DocumentEdit(body: "A"),
                outcome: .keptAsCopy(
                    copyID: "copy-9", fields: ["body"], copied: DocumentEdit(body: "A"), version: 1)))
        #expect(await eventually { editor.holdsTextOfACopy })
        #expect(scratch.texts == ["AB"])
        document.settle(SaveSettlement(edit: DocumentEdit(body: "AB"), outcome: .saved(version: 3)))

        #expect(await eventually { !editor.holdsTextOfACopy }, "The item holds what was typed since.")
        let notice = try #require(editor.notices.first { $0.kind == .keptAsCopy("copy-9") })
        #expect(notice.file == nil)
        #expect(notice.unsent == nil)
        #expect(scratch.files.isEmpty, "The text is saved, so its file goes.")
        #expect(await editor.flush(.body) == .nothingToSave)

        document.answer = .server
        editor.bodyEdited("ABC")
        await editor.save()
        #expect(document.saves.last == .init(edit: DocumentEdit(body: "ABC"), readAt: 3))
    }

    // MARK: Versions a save reports

    @Test func aSaveRaisesTheBaseOnlyToTheVersionItMadeAndAChangeSeenMeanwhileIsShown() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item(body: "Old"))
        document.pause = .milliseconds(200)
        document.otherWriterAfterSave = "Theirs"
        let editor = session(document, rescue: scratch.rescue)
        let page = FakePage()
        await editor.start()
        editor.attach(page)

        editor.bodyEdited("Mine")
        await editor.save()

        #expect(await eventually { editor.body == "Theirs" }, "The change made after the save is taken up.")
        #expect(page.shown.last == "Theirs")
        document.pause = nil
        editor.bodyEdited("Theirs and more")
        await editor.save()
        #expect(document.saves.last == .init(edit: DocumentEdit(body: "Theirs and more"), readAt: 3))
        #expect(document.copies.isEmpty)
    }

    @Test func textTypedWhileASaveWasOutIsNeverSavedOverAChangeMadeMeanwhile() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item(body: "Old"))
        document.pause = .milliseconds(300)
        document.otherWriterAfterSave = "Theirs"
        let editor = session(document, rescue: scratch.rescue)
        let page = FakePage()
        await editor.start()
        editor.attach(page)

        editor.bodyEdited("Mine")
        let saving = Task { await editor.save() }
        #expect(await eventually { document.current?.body == "Theirs" })
        editor.bodyEdited("Mine and more")
        await saving.value
        document.pause = nil
        await editor.save()

        #expect(
            document.saves.last == .init(edit: DocumentEdit(body: "Mine and more"), readAt: 2),
            "The text builds on the version the save made, not the newer one it has not seen.")
        #expect(document.current?.body == "Theirs", "Another writer’s change is never written over.")
        #expect(document.copies.values.map(\.body) == ["Mine and more"], "The person’s text is in the copy.")
        #expect(editor.notices.contains { $0.kind == .keptAsCopy("copy-1") })
    }

    @Test func aChangeElsewhereAfterASaveIsNeverSkippedOver() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item(body: "Old"))
        let editor = session(document, rescue: scratch.rescue)
        await editor.start()
        editor.bodyEdited("Mine")
        await editor.save()
        document.change(body: "Theirs", tell: false)

        editor.bodyEdited("Mine, and more")
        await editor.save()

        #expect(document.saves.last == .init(edit: DocumentEdit(body: "Mine, and more"), readAt: 2))
        #expect(document.current?.body == "Theirs")
        #expect(document.copies.values.map(\.body) == ["Mine, and more"])
    }
}
