import BrowserCore
import Foundation
import Testing

@testable import ItemEditor

/// The editor against a Marfa that settles a stale save's collision by the item type's merge policy.
///
/// Under `last_writer_wins` the item takes the text the save sent, at a version more than one past the version the save
/// read, and the answer is `merged`. Each test runs with the Marfa's update of the save reaching the editor before the
/// answer and after it.
@MainActor
struct EditorMergedSaveTests {
    private let original = "one\ntwo\nthree"
    private let mine = "ONE\ntwo\nthree cafe\u{301}"
    private let theirs = "one\ntwo\nTHREE"

    /// An editor that has read an item that another writer then changed, without the editor hearing of it.
    private func opened(
        _ scratch: Scratch, title: String? = nil, body: String? = nil,
        bodyPolicy: FakeDocument.MergePolicy = .lastWriterWins
    ) async -> (document: FakeDocument, editor: EditorSession, page: FakePage) {
        let document = FakeDocument(item(title: "Plan", body: original))
        document.bodyPolicy = bodyPolicy
        let editor = session(document, rescue: scratch.rescue)
        let page = FakePage()
        await editor.start()
        editor.attach(page)
        document.change(title: title, body: body, tell: false)
        return (document, editor, page)
    }

    /// Saves what the editor holds.
    ///
    /// The Marfa sends its update of the save before the answer when `updateFirst` is set, and after it otherwise.
    /// An update sent first waits its turn behind the save, so the editor handles it once the answer is in.
    /// `whileOut` runs while the save is out, after an update sent first has reached the editor.
    private func save(
        _ editor: EditorSession, _ document: FakeDocument, updateFirst: Bool, whileOut: @MainActor () -> Void = {}
    ) async {
        let gate = Gate()
        document.answerGate = gate
        document.tellsSaves = updateFirst
        let (saves, heard) = (document.saves.count, document.handledUpdates)
        let saving = Task { await editor.save() }
        #expect(await eventually { document.saves.count == saves + 1 }, "The save is out.")
        if updateFirst {
            #expect(await eventually { editor.waiting.contains(.update) }, "The update reached the editor first.")
        }
        whileOut()
        gate.open()
        await saving.value
        if updateFirst {
            #expect(await eventually { document.handledUpdates == heard + 1 }, "The editor handled the update after.")
        } else if let current = document.current {
            document.send(current)
            #expect(await eventually { document.handledUpdates == heard + 1 }, "The editor heard of the save after.")
        }
        document.answerGate = nil
        document.tellsSaves = true
    }

    private func noticesNothing(_ editor: EditorSession) -> Bool {
        !editor.notices.contains {
            switch $0.kind {
            case .changedElsewhere, .keptAsCopy: true
            default: false
            }
        }
    }

    @Test(arguments: [false, true]) func aMergedSaveWithNothingTypedSinceShowsTheItemAsItStands(updateFirst: Bool)
        async throws
    {
        let scratch = Scratch()
        defer { scratch.remove() }
        let (document, editor, page) = await opened(scratch, title: "Big Plan", body: theirs)

        editor.bodyEdited(mine)
        await save(editor, document, updateFirst: updateFirst)

        #expect(document.answers.last == .merged(version: 3, fields: ["body"]))
        #expect(sameBytes(document.current?.body, mine), "The later writer's body wins.")
        #expect(sameBytes(document.current?.title, "Big Plan"), "The other writer's title stays.")
        #expect(sameBytes(editor.body, mine), "The editor shows the text it sent.")
        #expect(await eventually { sameBytes(editor.title, "Big Plan") }, "The editor shows the other writer's title.")
        #expect(!page.shown.contains { sameBytes($0, theirs) })
        #expect(noticesNothing(editor))
    }

    @Test(arguments: [false, true]) func textTypedWhileAMergedSaveIsOutIsSavedOnTheMergesVersionAndIsNotACopy(
        updateFirst: Bool
    ) async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let (document, editor, page) = await opened(scratch, body: theirs)
        let typed = mine + "\nfour"

        editor.bodyEdited(mine)
        await save(editor, document, updateFirst: updateFirst) { editor.bodyEdited(typed) }

        #expect(document.answers.last == .merged(version: 3, fields: ["body"]))
        #expect(sameBytes(editor.body, typed), "What was typed stays.")
        #expect(!page.shown.contains { sameBytes($0, mine) }, "Nothing replaced the typing.")
        #expect(noticesNothing(editor), "The merged item is the editor's own save, not a change made elsewhere.")

        await editor.save()

        #expect(document.saves.last?.readAt == 3, "The typing is saved on the version the merge made.")
        #expect(sameBytes(document.saves.last?.edit.body, typed))
        #expect(document.answers.last == .saved(version: 4))
        #expect(sameBytes(document.current?.body, typed))
        #expect(document.copies.isEmpty)
        #expect(noticesNothing(editor))
    }

    /// The Marfa holds the text sent at a version more than one past the version the save read, so the next save must
    /// go out on the answer's version: on the read's, the Marfa would take it for another stale write.
    @Test(arguments: [false, true]) func theNextSaveAfterAMergeGoesOutOnTheVersionTheMergeMade(updateFirst: Bool)
        async throws
    {
        let scratch = Scratch()
        defer { scratch.remove() }
        let (document, editor, _) = await opened(scratch, body: theirs)

        editor.bodyEdited(mine)
        await save(editor, document, updateFirst: updateFirst)

        let merged = try #require(document.current)
        #expect(sameBytes(merged.body, mine))
        #expect(merged.version == 3, "The merge landed more than one version past the read.")
        #expect(document.answers.last == .merged(version: 3, fields: ["body"]))

        editor.bodyEdited(mine + "\nfour")
        await editor.save()

        #expect(document.saves.last?.readAt == 3)
        #expect(document.answers.last == .saved(version: 4), "The Marfa took the save as current, not stale.")
        #expect(sameBytes(document.current?.body, mine + "\nfour"))
        #expect(document.copies.isEmpty)
        #expect(noticesNothing(editor))
    }

    /// The data layer answers with the version the save read when the Marfa's answer carries none.
    @Test(arguments: [false, true]) func aMergeAnsweredWithoutAVersionIsSavedOnTheVersionTheItemHolds(updateFirst: Bool)
        async throws
    {
        let scratch = Scratch()
        defer { scratch.remove() }
        let (document, editor, _) = await opened(scratch, body: theirs)
        document.answer = .serverWithoutVersion

        editor.bodyEdited(mine)
        await save(editor, document, updateFirst: updateFirst)
        #expect(document.answers.last == .merged(version: 1, fields: ["body"]))

        document.answer = .server
        editor.bodyEdited(mine + "\nfour")
        await editor.save()

        #expect(document.saves.last?.readAt == 3)
        #expect(document.answers.last == .saved(version: 4))
        #expect(document.copies.isEmpty)
        #expect(noticesNothing(editor))
    }

    @Test(arguments: [false, true]) func aMergeOfTheTitleOnlyLeavesTheBodysVersionAlone(updateFirst: Bool) async throws
    {
        let scratch = Scratch()
        defer { scratch.remove() }
        let (document, editor, _) = await opened(scratch, title: "Big Plan", bodyPolicy: .keepBothCopies)

        editor.title = "Plan v2"
        await save(editor, document, updateFirst: updateFirst)

        #expect(document.saves.map(\.edit) == [DocumentEdit(title: "Plan v2")])
        #expect(document.answers.last == .merged(version: 3, fields: ["title"]))
        #expect(sameBytes(document.current?.title, "Plan v2"), "The later writer's title wins.")
        #expect(sameBytes(editor.title, "Plan v2"))

        let body = original + "\nfour"
        editor.bodyEdited(body)
        await editor.save()

        #expect(document.saves.last?.readAt == 1, "The merge did not touch the body, so its version stays at the read.")
        #expect(sameBytes(document.saves.last?.edit.body, body))
        #expect(document.answers.last == .saved(version: 4), "A stale save that collides on nothing is applied.")
        #expect(sameBytes(document.current?.title, "Plan v2"))
        #expect(sameBytes(document.current?.body, body))
        #expect(document.copies.isEmpty)
        #expect(noticesNothing(editor))
    }

    @Test(arguments: [false, true]) func aMergeReachedThroughASettlementBehavesAsOneAnsweredAtOnce(updateFirst: Bool)
        async throws
    {
        let scratch = Scratch()
        defer { scratch.remove() }
        let (document, editor, page) = await opened(scratch, body: theirs)
        document.answer = .slow
        document.tellsSaves = updateFirst

        editor.bodyEdited(mine)
        await editor.save()
        #expect(document.answers.last == .queued)
        #expect(sameBytes(document.current?.body, mine), "The Marfa took the save while the data layer waited.")
        if updateFirst { #expect(await eventually { document.handledUpdates == 1 }) }

        document.settle(
            SaveSettlement(edit: DocumentEdit(body: mine), outcome: .merged(version: 3, fields: ["body"])))
        #expect(await eventually { document.handledSettlements == 1 })
        if !updateFirst, let current = document.current {
            document.send(current)
            #expect(await eventually { document.handledUpdates == 1 })
        }
        #expect(sameBytes(editor.body, mine))
        #expect(!page.shown.contains { sameBytes($0, theirs) })
        #expect(noticesNothing(editor))

        document.answer = .server
        document.tellsSaves = true
        editor.bodyEdited(mine + "\nfour")
        await editor.save()

        #expect(document.saves.last?.readAt == 3, "The save is based on the version the merge made.")
        #expect(document.answers.last == .saved(version: 4))
        #expect(sameBytes(document.current?.body, mine + "\nfour"))
        #expect(document.copies.isEmpty)
        #expect(noticesNothing(editor))
    }
}

/// The fake's stale saves, judged field by field as a Marfa judges a write with `conflict=auto`.
struct FakeDocumentMergeTests {
    private let original = "one\ntwo\nthree"

    @Test func aStaleSaveThatCollidesOnNothingIsAppliedBesideTheOtherWritersChange() async throws {
        let document = FakeDocument(item(title: "Plan", body: original))
        document.change(title: "Big Plan", tell: false)

        let outcome = try await document.save(DocumentEdit(body: "new"), readAt: 1)

        #expect(outcome == .saved(version: 3))
        #expect(sameBytes(document.current?.title, "Big Plan"))
        #expect(sameBytes(document.current?.body, "new"))
    }

    @Test func aCollisionUnderLastWriterWinsTakesTheTextSent() async throws {
        let document = FakeDocument(item(title: "Plan", body: original))
        document.bodyPolicy = .lastWriterWins
        document.change(body: "theirs", tell: false)

        let outcome = try await document.save(DocumentEdit(body: "mine cafe\u{301}"), readAt: 1)

        #expect(outcome == .merged(version: 3, fields: ["body"]))
        #expect(sameBytes(document.current?.body, "mine cafe\u{301}"))
        #expect(document.copies.isEmpty)
    }

    /// The uncontested title still applies, at the next version, and the copy is the item with only the kept body taken
    /// from the save.
    @Test func aCollisionUnderKeepBothCopiesKeepsTheItemsTextAndMakesACopy() async throws {
        let document = FakeDocument(item(title: "Plan", body: original))
        document.change(body: "theirs", tell: false)

        let outcome = try await document.save(DocumentEdit(title: "Mine", body: "mine"), readAt: 1)

        #expect(
            outcome == .keptAsCopy(copyID: "copy-1", fields: ["body"], copied: DocumentEdit(body: "mine"), version: 3))
        #expect(sameBytes(document.current?.title, "Mine"))
        #expect(sameBytes(document.current?.body, "theirs"))
        #expect(document.current?.version == 3)
        #expect(document.copies["copy-1"] == DocumentEdit(title: "Plan", body: "mine"))
    }

    @Test func aKeptCopyNamesEveryCollidingFieldIncludingThoseTheLastWriterWins() async throws {
        let document = FakeDocument(item(title: "Plan", body: original))
        document.change(title: "Theirs", body: "theirs", tell: false)

        let outcome = try await document.save(DocumentEdit(title: "Mine", body: "mine"), readAt: 1)

        #expect(
            outcome
                == .keptAsCopy(
                    copyID: "copy-1", fields: ["title", "body"], copied: DocumentEdit(body: "mine"), version: 3))
        #expect(sameBytes(document.current?.title, "Mine"))
        #expect(sameBytes(document.current?.body, "theirs"))
        #expect(document.copies["copy-1"] == DocumentEdit(title: "Theirs", body: "mine"))
    }

    @Test func aSaveThatChangesNothingKeepsTheVersion() async throws {
        let document = FakeDocument(item(title: "Plan", body: original))

        let outcome = try await document.save(DocumentEdit(title: "Plan", body: original), readAt: 1)

        #expect(outcome == .saved(version: 1))
        #expect(document.current?.version == 1)
    }

    @Test func bothWritersSettingOneTextIsACollision() async throws {
        let document = FakeDocument(item(title: "Plan", body: original))
        document.change(body: "same", tell: false)

        let outcome = try await document.save(DocumentEdit(body: "same"), readAt: 1)

        #expect(
            outcome == .keptAsCopy(copyID: "copy-1", fields: ["body"], copied: DocumentEdit(body: "same"), version: 2))
    }

    @Test func aFieldSentAsItWasReadLeavesTheOtherWritersText() async throws {
        let document = FakeDocument(item(title: "Plan", body: original))
        document.change(body: "theirs", tell: false)

        let outcome = try await document.save(DocumentEdit(title: "New", body: original), readAt: 1)

        #expect(outcome == .saved(version: 3))
        #expect(sameBytes(document.current?.title, "New"))
        #expect(sameBytes(document.current?.body, "theirs"))
    }

    /// The other writer's text is canonically equal to the text read, but not the same bytes, so it is a change.
    @Test func aChangeOfOnlyHowACharacterIsComposedCollides() async throws {
        let document = FakeDocument(item(title: "Plan", body: "cafe\u{301}"))
        document.change(body: "caf\u{e9}", tell: false)

        let outcome = try await document.save(DocumentEdit(body: "cafe\u{301} more"), readAt: 1)

        #expect(
            outcome
                == .keptAsCopy(
                    copyID: "copy-1", fields: ["body"], copied: DocumentEdit(body: "cafe\u{301} more"), version: 2))
        #expect(sameBytes(document.current?.body, "caf\u{e9}"))
    }
}
