import BrowserCore
import Foundation
import TestSupport
import Testing

@testable import ItemEditor

/// Parts based on different versions are sent in an edit each, on each part's own version.
///
/// The Marfa compares each field's value at the version a save names with the value it holds now. Sent on another
/// part's version, a part's base value can be a text the person never typed over: one that equals the item's text now
/// hides a change made since, and one that equals the text sent is an echo the Marfa does not write.
@MainActor
struct EditorPartsOnTwoVersionsTests {
    private func opened(_ document: FakeDocument, _ scratch: Scratch) async -> EditorSession {
        let editor = session(document, rescue: scratch.rescue)
        await editor.start()
        editor.attach(FakePage())
        return editor
    }

    private func change(_ document: FakeDocument, title: String? = nil, body: String? = nil) async {
        let heard = document.handledUpdates
        document.change(title: title, body: body)
        #expect(await eventually { document.handledUpdates > heard })
    }

    /// The title was typed over "Y" at version 4.
    ///
    /// At version 2, the base of the body, the title was "X", as it is again
    /// now, so on version 2 the typing would be written over a change the person never saw.
    @Test func aTitleTypedOverALaterVersionIsJudgedOnThatVersion() async {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item(title: "A", body: "B"))
        document.titlePolicy = .keepBothCopies
        document.bodyPolicy = .keepBothCopies
        let editor = await opened(document, scratch)

        await change(document, title: "X")
        editor.bodyEdited("B mine")
        await change(document, body: "C")
        await change(document, title: "Y")
        #expect(editor.title == "Y")
        editor.titleEdited("Y mine")
        await change(document, title: "X")
        await editor.save()

        #expect(
            document.saves.map(\.readAt).sorted() == [2, 4], "Each part is sent on the version it was typed over.")
        #expect(sameBytes(document.current?.title, "X"), "The change made since the typing stays on the item.")
        #expect(sameBytes(document.current?.body, "C"))
        #expect(document.copies.values.contains { sameBytes($0.title, "Y mine") }, "The typed title is in a copy.")
        #expect(document.copies.values.contains { sameBytes($0.body, "B mine") }, "The typed body is in a copy.")
    }

    /// The title is set back to the text it held at version 1, the base of the failed body.
    ///
    /// On version 1 the title is
    /// an echo, so the item would keep "Plan 2" while the editor counts "Plan" saved.
    @Test func tryAgainSendsATitleChangedBackOnItsOwnVersion() async {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item(title: "Plan", body: "Old"))
        let editor = await opened(document, scratch)
        document.answer = .failure
        editor.bodyEdited("New")
        await editor.save()
        document.answer = .server
        await change(document, body: "Theirs")
        #expect(editor.body == "New")

        editor.titleEdited("Plan 2")
        await editor.save()
        #expect(sameBytes(document.current?.title, "Plan 2"))
        #expect(document.saves.last?.edit.body == nil, "The failed body waits for Try Again.")
        let heard = document.handledUpdates
        editor.titleEdited("Plan")
        await editor.tryAgain()
        #expect(await eventually { document.handledUpdates > heard })

        #expect(document.saves.suffix(2).allSatisfy { $0.edit.title == nil || $0.edit.body == nil })
        #expect(sameBytes(document.current?.title, "Plan"), "The item holds the title the editor counts as saved.")
        #expect(editor.title == "Plan")
        #expect(sameBytes(document.current?.body, "Theirs"))
        #expect(document.copies.values.contains { sameBytes($0.body, "New") }, "The body went to a copy.")
    }

    @Test func partsOnOneVersionGoAsOneEdit() async {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item(title: "Plan", body: "Old"))
        let editor = await opened(document, scratch)
        await change(document, title: "Their plan", body: "Theirs")

        editor.titleEdited("Mine")
        editor.bodyEdited("Theirs, mine")
        await editor.save()

        #expect(document.saves.count == 1)
        #expect(document.saves.first?.readAt == 2)
        #expect(sameBytes(document.saves.first?.edit.title, "Mine"))
        #expect(sameBytes(document.saves.first?.edit.body, "Theirs, mine"))
        #expect(document.copies.isEmpty)
    }
}
