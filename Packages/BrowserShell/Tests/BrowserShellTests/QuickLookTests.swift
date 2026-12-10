import BrowserCore
import Foundation
import TestSupport
import Testing

@testable import BrowserShell

@MainActor
struct QuickLookTests {
    private func file(_ id: String) -> URL { URL(filePath: "/tmp/\(id).png") }

    @Test func quickLookShowsTheNextAndPreviousItemAndFollowsTheSelection() async throws {
        let rig = try Rig(world: ["a", "b", "c", "d"].map { ItemRow.make($0) })
        rig.backend.fileURLs = ["a": file("a"), "b": file("b"), "c": file("c")]
        rig.model.sync()
        rig.model.page.select(only: 0)
        let quickLook = rig.model.quickLook
        await rig.model.quickLook("a")
        #expect(quickLook.isShown)
        #expect(quickLook.preview == QuickLook.Preview(itemID: "a", title: "Item a", url: file("a")))

        #expect(quickLook.press(.move(.by(1), extending: false)))
        try await reach { quickLook.preview?.itemID == "b" }
        #expect(quickLook.preview?.url == file("b"))
        #expect(rig.model.page.rowToReveal?.index == 1, "The list brings the row into view.")

        #expect(quickLook.press(.move(.by(-1), extending: false)))
        try await reach { quickLook.preview?.itemID == "a" }

        rig.model.page.select(only: 3)
        try await reach { quickLook.preview?.itemID == "d" }
        #expect(quickLook.preview?.url == nil, "An item with no file shows no file.")
        #expect(rig.model.notice?.text == Words.noFile)

        #expect(quickLook.press(.clearSelection))
        #expect(!quickLook.isShown)
        #expect(rig.model.page.selection.ids == ["d"], "Escape closes Quick Look and leaves the selection.")
    }

    @Test func spaceClosesQuickLookAndAnItemWithNoFileNeverOpensIt() async throws {
        let rig = try Rig(world: ["a", "b"].map { ItemRow.make($0) })
        rig.backend.fileURLs = ["b": file("b")]
        rig.model.sync()
        rig.model.page.select(only: 0)
        rig.model.toggleQuickLook()
        try await reach { rig.model.notice != nil }
        #expect(!rig.model.quickLook.isShown)

        rig.model.page.select(only: 1)
        rig.model.toggleQuickLook()
        try await reach { rig.model.quickLook.isShown }
        #expect(rig.model.quickLook.press(.quickLook))
        #expect(!rig.model.quickLook.isShown)
        #expect(rig.model.page.selection.ids == ["b"])
    }

    @Test func aListOfOneAndARowGoneWhilePreviewedKeepThePreview() async throws {
        let rig = try Rig(world: [ItemRow.make("a")])
        rig.backend.fileURLs = ["a": file("a"), "b": file("b")]
        rig.model.sync()
        rig.model.page.select(only: 0)
        let quickLook = rig.model.quickLook
        await rig.model.quickLook("a")
        let listing = try #require(rig.source.made.last)

        #expect(quickLook.press(.move(.by(1), extending: false)))
        #expect(quickLook.press(.move(.by(-1), extending: false)))
        await letQuickLookFollow()
        #expect(quickLook.preview?.itemID == "a", "The one row stays the one shown.")

        listing.rows.append(ItemRow.make("b"))
        #expect(quickLook.press(.move(.by(1), extending: false)))
        await letQuickLookFollow()
        #expect(quickLook.preview?.itemID == "b", "The same wait lets a real change through.")

        listing.rows.removeAll()
        #expect(quickLook.press(.move(.by(1), extending: false)))
        await letQuickLookFollow()
        #expect(quickLook.preview?.itemID == "b", "A row moved to the Bin elsewhere leaves the preview as it is.")
        #expect(quickLook.isShown)
    }

    @Test(arguments: [false, true])
    func aFileStillComingNeverOpensQuickLookAfterItClosesOrThePlaceMoves(placeMoves: Bool) async throws {
        let rig = try Rig(world: [ItemRow.make("a")])
        rig.backend.fileURLs = ["a": file("a")]
        let (gate, answer) = AsyncStream<Void>.makeStream()
        rig.backend.holdNextFileCopy = gate
        rig.model.sync()
        rig.model.page.select(only: 0)
        // What Space runs, held here so the test can wait for it.
        let opening = Task { await rig.model.quickLook("a") }
        try await reach { rig.backend.fileCopiesAsked == ["a"] }

        if placeMoves { rig.model.go(to: .bin) } else { rig.model.quickLook.close() }
        answer.yield()
        answer.finish()
        await opening.value

        #expect(!rig.model.quickLook.isShown)
        #expect(rig.model.quickLook.preview == nil)
    }

    /// Gives Quick Look's follow loop turns enough to take the selection's last change.
    private func letQuickLookFollow() async {
        for _ in 0..<100 { await Task.yield() }
    }
}
