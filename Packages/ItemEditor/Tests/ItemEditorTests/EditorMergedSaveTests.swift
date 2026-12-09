import BrowserCore
import Foundation
import Testing

@testable import ItemEditor

/// The editor against a Marfa that merges a save with a change made elsewhere, so the item holds neither text but a
/// combination of both.
@MainActor
struct EditorMergedSaveTests {
    private let original = "one\ntwo\nthree"
    private let mine = "ONE\ntwo\nthree"
    private let theirs = "one\ntwo\nTHREE cafe\u{301}"
    private let merged = "ONE\ntwo\nTHREE cafe\u{301}"

    /// An editor that has read an item whose body another writer then changed, without the editor hearing of it.
    private func opened(
        _ scratch: Scratch, answer: FakeDocument.Answer = .server, updateFirst: Bool = false
    ) async -> (document: FakeDocument, editor: EditorSession, page: FakePage) {
        let document = FakeDocument(item(title: "Plan", body: original))
        document.merges = true
        // The Marfa shows the merged item at once, so the editor hears of it before its own save is answered.
        if updateFirst { document.pause = .milliseconds(150) }
        let editor = session(document, rescue: scratch.rescue)
        let page = FakePage()
        await editor.start()
        editor.attach(page)
        document.change(body: theirs, tell: false)
        document.answer = answer
        return (document, editor, page)
    }

    @Test func theFakeMergesByLinesAndKeepsTheBytes() {
        let result = FakeDocument.mergeLines(base: original, theirs: theirs, mine: mine)
        #expect(sameBytes(result, merged))
        #expect(!sameBytes(result, merged.precomposedStringWithCanonicalMapping))
    }

    @Test(arguments: [false, true]) func aMergeWithNothingTypedSinceShowsTheMergedText(updateFirst: Bool) async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let (document, editor, page) = await opened(scratch, updateFirst: updateFirst)

        editor.bodyEdited(mine)
        await editor.save()

        #expect(sameBytes(document.current?.body, merged), "The Marfa holds both changes.")
        #expect(await eventually { sameBytes(editor.body, merged) }, "The editor shows what the Marfa holds.")
        #expect(await eventually { sameBytes(page.shown.last, merged) }, "The page shows it too.")
    }

    /// With both parts in one save, no part is left behind on an older version, so only the answer itself can tell the
    /// editor that the merged item, heard of while the save was out, is not its own text.
    @Test(arguments: [false, true]) func aMergeOfASaveOfBothPartsShowsTheMergedText(updateFirst: Bool) async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let (document, editor, page) = await opened(scratch, updateFirst: updateFirst)

        editor.title = "Plan v2"
        editor.bodyEdited(mine)
        await editor.save()

        #expect(document.saves.last?.edit == DocumentEdit(title: "Plan v2", body: mine))
        #expect(sameBytes(document.current?.body, merged), "The Marfa holds both changes.")
        #expect(await eventually { sameBytes(editor.body, merged) }, "The editor shows what the Marfa holds.")
        #expect(await eventually { sameBytes(page.shown.last, merged) }, "The page shows it too.")

        editor.bodyEdited(editor.body + "\nfour")
        await editor.save()
        #expect(sameBytes(document.current?.body, merged + "\nfour"), "The other writer's change is still there.")
        #expect(document.copies.isEmpty)
    }

    /// Text typed while a save is out was typed over the text sent, not over the merge, so it must not be saved on the
    /// merge's version, where the Marfa would take it as written over the merged item.
    @Test(arguments: [false, true]) func textTypedWhileAMergedSaveIsOutIsKeptAndMergedAgain(updateFirst: Bool)
        async throws
    {
        let scratch = Scratch()
        defer { scratch.remove() }
        let (document, editor, page) = await opened(scratch)
        let gate = Gate()
        document.answerGate = gate
        document.tellsSaves = updateFirst
        let typed = mine + "\nfour"

        editor.bodyEdited(mine)
        let saving = Task { await editor.save() }
        #expect(await eventually { document.saves.count == 1 }, "The save is out.")
        if updateFirst {
            #expect(
                await eventually { editor.notices.contains { $0.kind == .changedElsewhere } },
                "The editor heard of the merged item before the answer.")
        }
        editor.bodyEdited(typed)
        gate.open()
        await saving.value
        if !updateFirst, let current = document.current { document.send(current) }

        #expect(await eventually { editor.notices.contains { $0.kind == .changedElsewhere } })
        #expect(sameBytes(editor.body, typed), "What was typed stays.")
        #expect(!page.shown.contains { sameBytes($0, merged) }, "Nothing replaced the typing.")

        document.answerGate = nil
        await editor.save()

        #expect(
            document.saves.last == .init(edit: DocumentEdit(body: typed), readAt: 1),
            "The typing is saved on the version it was typed over, so the Marfa merges it.")
        #expect(sameBytes(document.current?.body, merged + "\nfour"), "The other writer's change is still there.")
        #expect(document.copies.isEmpty)
        #expect(
            await eventually { sameBytes(editor.body, merged + "\nfour") }, "The editor shows what the Marfa holds.")
        #expect(!editor.notices.contains { $0.kind == .changedElsewhere })
    }

    @Test(arguments: [false, true]) func textTypedAfterAMergeIsSavedOnTheMergesVersionAndIsNotKeptAsACopy(
        updateFirst: Bool
    ) async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let (document, editor, _) = await opened(scratch, updateFirst: updateFirst)

        editor.bodyEdited(mine)
        await editor.save()
        #expect(await eventually { sameBytes(editor.body, merged) }, "The editor shows what the Marfa holds.")
        let version = try #require(document.current?.version)

        editor.bodyEdited(editor.body + "\nfour")
        await editor.save()

        #expect(document.saves.last?.readAt == version, "The save is based on the version the merge made.")
        #expect(sameBytes(document.saves.last?.edit.body, merged + "\nfour"))
        #expect(document.copies.isEmpty)
        #expect(!editor.notices.contains { if case .keptAsCopy = $0.kind { true } else { false } })
        #expect(sameBytes(document.current?.body, merged + "\nfour"), "The other writer's change is still there.")
    }

    @Test(arguments: [false, true]) func aMergeOfTheTitleOnlyLeavesTheBodysVersionAlone(updateFirst: Bool) async throws
    {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item(title: "Plan", body: original))
        document.merges = true
        if updateFirst { document.pause = .milliseconds(150) }
        let editor = session(document, rescue: scratch.rescue)
        let page = FakePage()
        await editor.start()
        editor.attach(page)
        document.change(title: "Big Plan", tell: false)

        editor.title = "Plan v2"
        await editor.save()

        #expect(sameBytes(document.current?.title, "Big Plan v2"), "The Marfa holds both titles' changes.")
        #expect(document.saves.map(\.edit) == [DocumentEdit(title: "Plan v2")])
        #expect(await eventually { sameBytes(editor.title, "Big Plan v2") })
        let version = try #require(document.current?.version)
        #expect(version == 3)

        editor.bodyEdited("one\ntwo\nthree\nfour")
        await editor.save()

        #expect(
            document.saves.last == .init(edit: DocumentEdit(body: "one\ntwo\nthree\nfour"), readAt: 1),
            "The body was not changed by the merge, so its version stays where it was read.")
        #expect(document.copies.isEmpty)
    }

    @Test(arguments: [false, true]) func aMergeReachedThroughASettlementBehavesAsOneAnsweredAtOnce(
        updateFirst: Bool
    ) async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let (document, editor, page) = await opened(scratch, answer: .slow, updateFirst: updateFirst)

        editor.bodyEdited(mine)
        await editor.save()
        #expect(sameBytes(document.current?.body, merged), "The Marfa merged the save when it took it.")
        let version = try #require(document.current?.version)

        document.settle(
            SaveSettlement(edit: DocumentEdit(body: mine), outcome: .merged(version: version, fields: ["body"])))
        #expect(await eventually { sameBytes(editor.body, merged) }, "The editor shows what the Marfa holds.")
        #expect(await eventually { sameBytes(page.shown.last, merged) })

        document.answer = .server
        document.pause = nil
        editor.bodyEdited(editor.body + "\nfour")
        await editor.save()

        #expect(document.saves.last?.readAt == version, "The save is based on the version the merge made.")
        #expect(sameBytes(document.saves.last?.edit.body, merged + "\nfour"))
        #expect(document.copies.isEmpty)
        #expect(!editor.notices.contains { if case .keptAsCopy = $0.kind { true } else { false } })
    }
}
