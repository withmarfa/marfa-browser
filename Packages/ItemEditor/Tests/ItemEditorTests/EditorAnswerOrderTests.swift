import BrowserCore
import Foundation
import TestSupport
import Testing

@testable import ItemEditor

/// Answers that reach the session in an order other than the order of its saves, a save kept as a copy that only some
/// of its parts went to, and a flush no one reads.
@MainActor
struct EditorAnswerOrderTests {
    /// Body A waits in the queue, and C, typed after it, is saved behind it at once.
    ///
    /// The Marfa answers C before A's settlement comes. The copy's update of the saves would set the held text right
    /// again, so it is not sent.
    private func answeredOutOfOrder(_ scratch: Scratch) async -> (FakeDocument, EditorSession, FakePage) {
        let document = FakeDocument(item(body: "Old"))
        document.tellsSaves = false
        let editor = session(document, rescue: scratch.rescue)
        let page = FakePage()
        await editor.start()
        editor.attach(page)
        document.answer = .slow
        editor.bodyEdited("A")
        await editor.save()
        document.answer = .server
        editor.bodyEdited("AC")
        await editor.save()
        #expect(document.saves.map(\.readAt) == [1, 2], "C is based on the version A made.")
        #expect(document.answers.last == .saved(version: 3))
        return (document, editor, page)
    }

    private func changedElsewhere(_ editor: EditorSession) -> Bool {
        editor.notices.contains { $0.kind == .changedElsewhere }
    }

    @Test func aLateAnswerToAnOlderSaveLeavesTheNewerSavedTextAlone() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let (document, editor, _) = await answeredOutOfOrder(scratch)

        document.settle(SaveSettlement(edit: DocumentEdit(body: "A"), outcome: .saved(version: 2)))
        #expect(await eventually { document.handledSettlements == 1 })
        await editor.save()

        #expect(document.saves.count == 2, "C is saved, so nothing is sent again.")
        #expect(!changedElsewhere(editor))
        #expect(document.copies.isEmpty)
        #expect(editor.notices.isEmpty)
        #expect(await editor.flush(.body) == .nothingToSave)
    }

    @Test func aChangeElsewhereBeforeTheLateAnswerIsTakenAsWhenNothingIsTyped() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let (document, editor, page) = await answeredOutOfOrder(scratch)
        let heard = document.handledUpdates

        document.change(body: "Theirs")
        #expect(await eventually { document.handledUpdates > heard })
        document.settle(SaveSettlement(edit: DocumentEdit(body: "A"), outcome: .saved(version: 2)))
        #expect(await eventually { document.handledSettlements == 1 })
        await editor.save()

        #expect(editor.body == "Theirs")
        #expect(page.shown.last == "Theirs")
        #expect(document.saves.count == 2)
        #expect(!changedElsewhere(editor))
        #expect(document.copies.isEmpty)
    }

    /// A and C wait in the queue, both on version 1.
    ///
    /// A lands at 2 and C at 3, then the body changes elsewhere, before C's answer comes with no version of its own, so
    /// the data layer gives the version C was based on.
    @Test func aSettlementWithNoVersionForTheNewestQueuedTextIsTaken() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item(body: "Old"))
        document.tellsSaves = false
        let editor = session(document, rescue: scratch.rescue)
        await editor.start()
        editor.attach(FakePage())
        document.answer = .queued
        editor.bodyEdited("A")
        await editor.save()
        editor.bodyEdited("AC")
        await editor.save()
        #expect(document.saves.map(\.readAt) == [1, 1])

        document.change(body: "A", tell: false)
        document.settle(SaveSettlement(edit: DocumentEdit(body: "A"), outcome: .saved(version: 2)))
        #expect(await eventually { document.handledSettlements == 1 })
        document.change(body: "AC", tell: false)
        let heard = document.handledUpdates
        document.change(body: "Theirs")
        #expect(await eventually { document.handledUpdates > heard })
        document.settle(SaveSettlement(edit: DocumentEdit(body: "AC"), outcome: .saved(version: 1)))
        #expect(await eventually { document.handledSettlements == 2 })
        document.answer = .server
        await editor.save()

        #expect(document.saves.count == 2, "C is saved, so nothing is sent again.")
        #expect(editor.body == "Theirs", "Nothing is typed, so the change elsewhere is taken.")
        #expect(!changedElsewhere(editor))
        #expect(document.copies.isEmpty)
    }

    /// Parts on different versions are sent in an edit each, and each answer is taken for its own part.
    ///
    /// Another writer changed both parts while the title held typing, so the editor takes the body and keeps the title
    /// on the version it was read at. The answers have no version, and the body changes again before the editor reads
    /// the item.
    @Test func aDirectAnswerWithNoVersionForPartsOnDifferentVersionsIsTakenForEachPart() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item(title: "Plan", body: "Old"))
        document.titlePolicy = .lastWriterWins
        document.bodyPolicy = .lastWriterWins
        let editor = session(document, rescue: scratch.rescue)
        await editor.start()
        editor.attach(FakePage())
        editor.title = "Mine"
        let heard = document.handledUpdates
        document.change(title: "Their plan", body: "Theirs")
        #expect(await eventually { document.handledUpdates > heard })
        #expect(editor.body == "Theirs")
        #expect(editor.title == "Mine")

        document.tellsSaves = false
        document.answer = .serverWithoutVersion
        editor.bodyEdited("Theirs, mine")
        let gate = Gate()
        document.answerGate = gate
        let saving = Task { await editor.save() }
        #expect(await eventually { document.saves.count == 1 })
        document.change(body: "Other", tell: false)
        gate.open()
        await saving.value
        document.answerGate = nil
        #expect(document.saves.map(\.readAt) == [1, 2])
        document.answer = .server
        await editor.save()

        #expect(document.saves.count == 2, "Both parts are saved, so nothing is sent again.")
        #expect(!changedElsewhere(editor))
        #expect(editor.notices.isEmpty)
    }

    /// The Marfa keeps the colliding body as a copy and puts the title, which nobody else changed, on the item.
    @Test func onlyThePartKeptAsACopyIsHeldForIt() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item(title: "Plan", body: "Old"))
        let editor = session(document, rescue: scratch.rescue)
        await editor.start()
        editor.attach(FakePage())
        document.change(body: "Theirs", tell: false)

        editor.title = "Mine"
        editor.bodyEdited("mine")
        let gate = Gate()
        document.answerGate = gate
        let saving = Task { await editor.save() }
        #expect(await eventually { document.saves.count == 1 })
        editor.title = "Mine, more"
        editor.bodyEdited("mine, more")
        gate.open()
        await saving.value
        document.answerGate = nil

        #expect(
            document.answers == [
                .keptAsCopy(copyID: "copy-1", fields: ["body"], copied: DocumentEdit(body: "mine"), version: 3)
            ])
        #expect(document.current?.title == "Mine")
        #expect(document.current?.version == 3)
        let notice = try #require(editor.notices.first { $0.kind == .keptAsCopy("copy-1") })
        #expect(notice.unsent == DocumentEdit(body: "mine, more"), "The notice names only the body.")
        #expect(editor.unkeptText.map(\.source) == [.part(.body)])
        #expect(scratch.texts == ["mine, more"], "Only the body is held in a file.")

        await editor.save()

        #expect(
            document.saves.last == .init(edit: DocumentEdit(title: "Mine, more"), readAt: 3),
            "The title is saved to the item, on the version the answer made.")
        #expect(document.current?.title == "Mine, more")
        #expect(sameBytes(document.current?.body, "Theirs"))
        #expect(document.copies.count == 1)
        #expect(editor.notices.first { $0.kind == .keptAsCopy("copy-1") }?.unsent == DocumentEdit(body: "mine, more"))
    }

    /// Saves title and body, both typed over while the save is out, where the Marfa keeps the colliding body as a copy.
    private func keptAsACopyWhileTyping(_ document: FakeDocument, _ scratch: Scratch) async -> (EditorSession, Int) {
        let editor = session(document, rescue: scratch.rescue)
        await editor.start()
        editor.attach(FakePage())
        document.change(body: "Theirs", tell: false)
        let reads = document.reads

        editor.title = "Mine"
        editor.bodyEdited("mine")
        let gate = Gate()
        document.answerGate = gate
        let saving = Task { await editor.save() }
        #expect(await eventually { document.saves.count == 1 })
        editor.title = "Mine, more"
        editor.bodyEdited("mine, more")
        gate.open()
        await saving.value
        document.answerGate = nil
        return (editor, reads)
    }

    /// The working copy shows the save with the text it sent until it reads the item back, so the item cannot say which
    /// part went to the copy: the answer does.
    @Test func thePartTheAnswerSaysWentToTheCopyIsHeldWhileTheCopyStillShowsItsText() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item(title: "Plan", body: "Old"))
        document.readsSentAfterCopy = true
        let (editor, reads) = await keptAsACopyWhileTyping(document, scratch)

        #expect(document.reads == reads, "The answer says where each part went, so the item is not read.")
        #expect(editor.unkeptText.map(\.source) == [.part(.body)])
        let notice = try #require(editor.notices.first { $0.kind == .keptAsCopy("copy-1") })
        #expect(notice.unsent == DocumentEdit(body: "mine, more"))
        #expect(scratch.texts == ["mine, more"])

        await editor.save()

        #expect(document.saves.last == .init(edit: DocumentEdit(title: "Mine, more"), readAt: 3))
        #expect(sameBytes(document.current?.body, "Theirs"))
    }

    /// An answer that does not say which fields went to the copy holds every part the save sent for it.
    @Test func everyPartIsHeldForTheCopyWhenTheAnswerDoesNotSayWhichWentThere() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item(title: "Plan", body: "Old"))
        document.answer = .serverWithoutVersion
        let (editor, _) = await keptAsACopyWhileTyping(document, scratch)

        #expect(Set(editor.unkeptText.map(\.source)) == [.part(.title), .part(.body)])
        let notices = editor.notices.filter { $0.kind == .keptAsCopy("copy-1") }
        #expect(notices.map(\.unsent) == [DocumentEdit(title: "Mine, more"), DocumentEdit(body: "mine, more")])

        await editor.save()

        #expect(document.saves.count == 1, "Nothing typed since goes to the item until the person chooses.")
    }

    /// A flush whose report no one reads, such as Allow More's, does not count as telling the person.
    @Test func aFlushNoOneReadsLeavesTheTextToBeToldOf() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item())
        document.answer = .failure
        let unsaved = UnsavedText()
        let editor = session(document, unsavedText: unsaved, rescue: scratch.rescue)
        await editor.start()
        editor.bodyEdited("Typed body")
        await editor.stop()
        let file = try #require(scratch.files.first)

        #expect(await unsaved.flushAll(reportShown: false).failures.map(\.name) == ["Text in “Plan”"])

        let report = await unsaved.flushAll(reportShown: true)
        #expect(report.failures.map(\.name) == ["Text in “Plan”"], "The next report the person reads names it.")
        #expect(report.failures.first?.reason.contains(file.path) == true)
        #expect(await unsaved.flushAll(reportShown: true).canProceed, "Once told, the person is not held up again.")
    }
}
