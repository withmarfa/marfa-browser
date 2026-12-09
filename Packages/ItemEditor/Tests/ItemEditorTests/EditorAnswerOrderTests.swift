import BrowserCore
import Foundation
import Testing

@testable import ItemEditor

/// Answers that reach the session in an order other than the order of its saves, a save kept as a copy that only some
/// of its parts went to, and a flush no one reads.
@MainActor
struct EditorAnswerOrderTests {
    /// Body A waits in the queue, and C, typed after it, is saved behind it at once.
    ///
    /// The Marfa answers C before A's settlement comes. The copy's update of the saves would set the held text right again, so it is not sent.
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

        #expect(document.answers == [.keptAsCopy(copyID: "copy-1", fields: ["body"])])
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
