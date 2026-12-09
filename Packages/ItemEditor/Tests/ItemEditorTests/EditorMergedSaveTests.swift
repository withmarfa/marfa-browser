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

    /// Found by this test.
    ///
    /// The editor takes the answer `.merged` as `.saved`, which holds the text it sent, and the item's merged text, which reached it before the answer, was passed over as a change made elsewhere. Only a part of the
    /// item left behind by the merge's version makes the editor catch up, so a save of the title and the body together
    /// leaves the editor showing text the Marfa no longer holds, and the next save is based on the merge's version.
    @Test(
        .disabled("The editor shows its own text, not the merged text, after a merge of a save of both parts (#191)."),
        arguments: [false, true]
    ) func aMergeOfASaveOfBothPartsShowsTheMergedText(updateFirst: Bool) async throws {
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
