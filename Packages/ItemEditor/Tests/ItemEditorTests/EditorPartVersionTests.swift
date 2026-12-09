import BrowserCore
import Foundation
import Testing

@testable import ItemEditor

/// A save of one part makes a version that the other part's text is unchanged at.
///
/// A save of both parts is based on the older of their versions, so the other part must rise to the version the
/// update shows it unchanged at. On the older version, the Marfa takes the person's own earlier save of the first part
/// for a change made since: under `keep_both_copies` the new text goes to a copy, and text sent at the value the older
/// version held is an echo the Marfa does not write.
@MainActor
struct EditorPartVersionTests {
    /// An editor of an item whose type keeps both copies of a colliding title or body.
    private func opened(_ scratch: Scratch) async -> (document: FakeDocument, editor: EditorSession) {
        let document = FakeDocument(item(title: "Plan", body: "Old"))
        document.titlePolicy = .keepBothCopies
        document.bodyPolicy = .keepBothCopies
        let editor = session(document, rescue: scratch.rescue)
        await editor.start()
        editor.attach(FakePage())
        return (document, editor)
    }

    /// Saves the title "Plan 2" alone, read at version 1, and lets the Marfa's update of it reach the editor.
    private func saveTitleAlone(_ editor: EditorSession, _ document: FakeDocument) async {
        let heard = document.handledUpdates
        editor.titleEdited("Plan 2")
        await editor.save()
        #expect(document.saves.last?.readAt == 1)
        #expect(document.answers.last == .saved(version: 2))
        #expect(await eventually { document.handledUpdates == heard + 1 }, "The editor heard of the save.")
    }

    private func noticesNothing(_ editor: EditorSession) -> Bool {
        !editor.notices.contains {
            switch $0.kind {
            case .changedElsewhere, .keptAsCopy: true
            default: false
            }
        }
    }

    @Test func aSaveOfBothPartsAfterASaveOfTheTitleAloneLandsWithNoCopy() async {
        let scratch = Scratch()
        defer { scratch.remove() }
        let (document, editor) = await opened(scratch)
        await saveTitleAlone(editor, document)

        editor.titleEdited("Plan 3")
        editor.bodyEdited("New")
        await editor.save()

        #expect(document.saves.last?.readAt == 2, "Both parts are based on the version the title's save made.")
        #expect(document.answers.last == .saved(version: 3))
        #expect(sameBytes(document.current?.title, "Plan 3"))
        #expect(sameBytes(document.current?.body, "New"))
        #expect(document.copies.isEmpty)
        #expect(noticesNothing(editor))
        #expect(editor.unkeptText.isEmpty)
    }

    /// On version 1, the title sent as it stood at version 1 is an echo the Marfa does not write.
    @Test func aTitleChangedBackToItsFirstTextIsWrittenWithTheBody() async {
        let scratch = Scratch()
        defer { scratch.remove() }
        let (document, editor) = await opened(scratch)
        await saveTitleAlone(editor, document)

        editor.titleEdited("Plan")
        editor.bodyEdited("New")
        await editor.save()

        #expect(document.saves.last?.readAt == 2)
        #expect(sameBytes(document.current?.title, "Plan"), "The item holds the title the editor counts as saved.")
        #expect(sameBytes(document.current?.body, "New"))
        #expect(document.copies.isEmpty)
        #expect(noticesNothing(editor))
    }

    /// The body was typed over the text the update shows unchanged, so it is based on the update's version.
    @Test func bodyTypedBeforeTheUpdateComesRisesToTheUpdatesVersion() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let (document, editor) = await opened(scratch)
        document.tellsSaves = false
        editor.titleEdited("Plan 2")
        await editor.save()
        #expect(document.answers.last == .saved(version: 2))

        editor.bodyEdited("New")
        let heard = document.handledUpdates
        document.send(try #require(document.current))
        #expect(await eventually { document.handledUpdates == heard + 1 })
        editor.titleEdited("Plan 3")
        await editor.save()

        #expect(document.saves.last?.readAt == 2)
        #expect(sameBytes(document.current?.title, "Plan 3"))
        #expect(sameBytes(document.current?.body, "New"))
        #expect(document.copies.isEmpty)
        #expect(noticesNothing(editor))
    }

    /// The text that failed was typed over the text the update shows unchanged, so Try Again sends it on the update's
    /// version.
    @Test func aBodyThatFailedRisesToTheUpdatesVersion() async {
        let scratch = Scratch()
        defer { scratch.remove() }
        let (document, editor) = await opened(scratch)
        document.answer = .failure
        editor.bodyEdited("New")
        await editor.save()
        #expect(document.current?.version == 1, "The body's save failed.")
        document.answer = .server

        await saveTitleAlone(editor, document)
        editor.titleEdited("Plan 3")
        await editor.tryAgain()

        #expect(document.saves.last?.readAt == 2)
        #expect(sameBytes(document.current?.title, "Plan 3"))
        #expect(sameBytes(document.current?.body, "New"))
        #expect(document.copies.isEmpty)
        #expect(editor.unkeptText.isEmpty)
    }

    /// Text that waits in the queue stays on the version it was read at: the core moves it onto the version the
    /// earlier save makes.
    @Test func bodyTypedBehindQueuedTextStaysOnTheVersionBothWereReadAt() async {
        let scratch = Scratch()
        defer { scratch.remove() }
        let (document, editor) = await opened(scratch)
        document.answer = .queued
        editor.bodyEdited("New")
        await editor.save()
        document.answer = .server

        let heard = document.handledUpdates
        document.change(title: "Their plan")
        #expect(await eventually { document.handledUpdates == heard + 1 })
        editor.bodyEdited("Newer")
        document.answer = .queued
        await editor.save()

        #expect(document.saves.last?.readAt == 1, "The body waits behind its queued text, on version 1.")
        #expect(sameBytes(document.saves.last?.edit.body, "Newer"))
    }
}
