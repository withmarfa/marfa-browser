import BrowserCore
import Foundation
import Marfa
import TestSupport
import Testing

@testable import BrowserShell

/// The Bin, which lists the Marfa's own Bin, and what it deletes for good.
@MainActor
struct BinTests {
    /// A rig on the Bin, whose list holds `rows` as the server's Bin gives them, and the list the shell made.
    private func onBin(_ rows: [ItemRow]) throws -> (Rig, FakeListing) {
        let rig = try Rig(place: .bin)
        rig.source.serverBin = rows
        rig.model.sync()
        let listing = try #require(rig.source.placed.last { $0.place == .bin }?.listing)
        return (rig, listing)
    }

    private func far(_ id: String) -> ItemRow { .make(id, state: .trashed) }

    @Test func theBinListsTheMarfasBinAndAnotherPlaceListsTheCopy() throws {
        let (rig, bin) = try onBin([far("x"), far("y")])
        #expect(rig.model.page.listing as? FakeListing === bin)
        #expect(bin.count == 2)

        rig.model.go(to: .allItems)
        let after = try #require(rig.model.page.listing as? FakeListing)
        #expect(after !== bin)
        #expect(rig.source.placed.count == 1)
    }

    @Test func emptyingTheBinNamesOnlyTheItemsShownAtTheVersionsShown() async throws {
        let (rig, bin) = try onBin([far("x"), far("y")])
        bin.versions = ["x": 4, "y": 9]
        #expect(rig.model.isEnabled(.emptyBin))

        rig.model.deletes.requestEmptyBin()
        let asked = try #require(rig.model.deletes.confirmation)
        #expect(asked.kind == .emptyBin)
        #expect(asked.ids == ["x", "y"])
        #expect(asked.purge?.items == [.init(id: "x", version: 4), .init(id: "y", version: 9)])
        #expect(
            ShellWords.confirmMessage(asked, names: rig.marfa.catalog.typeNames)
                == "The 2 items in the Bin are deleted permanently. You can’t undo this.")

        // Another device bins an item while the question is open, and the list reads it.
        bin.rows.insert(far("late"), at: 0)
        await rig.model.deletes.confirm(asked)
        #expect(rig.backend.purged.count == 1)
        let purged = try #require(rig.backend.purged.first)
        #expect(purged.items == [.init(id: "x", version: 4), .init(id: "y", version: 9)])
        #expect(!purged.items.contains { $0.id == "late" })
        #expect(rig.model.notice?.text == ShellWords.purged(count: 2), "The late item stays, so the Bin is not empty.")
    }

    @Test func aBinThatIsEmptyOnceReadAgainSaysSo() async throws {
        let (rig, bin) = try onBin([far("x"), far("y")])
        bin.onRefresh = { $0.rows = [] }
        rig.model.deletes.requestEmptyBin()
        await rig.model.deletes.confirm(try #require(rig.model.deletes.confirmation))
        #expect(rig.model.notice?.text == ShellWords.binEmptied.string)
    }

    @Test func aSecondEmptyWhileTheQuestionIsUpAsksNothingNew() throws {
        let (rig, _) = try onBin([far("x")])
        rig.model.deletes.requestEmptyBin()
        let asked = try #require(rig.model.deletes.confirmation)
        rig.model.deletes.requestEmptyBin()
        #expect(rig.model.deletes.confirmation?.id == asked.id)
    }

    @Test func deleteTwiceWhileADeleteForGoodRunsAsksOnceAndSendsOnePurge() async throws {
        let (rig, _) = try onBin([far("x"), far("y")])
        rig.model.page.click(0, command: false, shift: false)
        rig.model.perform(.moveToBin)
        try await reach { rig.model.deletes.confirmation != nil }
        let asked = try #require(rig.model.deletes.confirmation)
        let (gate, open) = AsyncStream<Void>.makeStream()
        rig.backend.purgeGate = gate
        let purging = Task { await rig.model.deletes.confirm(asked) }
        try await reach { !rig.backend.purged.isEmpty }

        rig.model.perform(.moveToBin)
        open.finish()
        await purging.value
        // A second Delete that went on would show within this wait, which ends at once if it does.
        #expect(
            !(await eventually(timeout: .milliseconds(100)) {
                rig.backend.purgePlanned.count > 1 || rig.backend.purged.count > 1
                    || rig.model.deletes.confirmation != nil
            }))

        #expect(rig.backend.purgePlanned.count == 1)
        #expect(rig.backend.purged.count == 1)
        #expect(rig.model.deletes.confirmation == nil)
    }

    @Test func aBinTheListHasNotReadToTheEndSaysTheRestStays() async throws {
        let (rig, bin) = try onBin([far("x"), far("y"), far("z")])
        bin.hasMore = true

        rig.model.deletes.requestEmptyBin()
        let asked = try #require(rig.model.deletes.confirmation)
        #expect(asked.binHasMore)
        #expect(asked.purge?.items.map(\.id) == ["x", "y", "z"])
        #expect(ShellWords.confirmTitle(asked) == "Delete the 3 items shown permanently?")
        #expect(ShellWords.confirmButton(asked) == "Delete")
        #expect(
            ShellWords.confirmMessage(asked, names: rig.marfa.catalog.typeNames)
                == "The 3 items shown are deleted permanently. Items the list hasn’t shown yet stay in the Bin. "
                + "You can’t undo this.")

        await rig.model.deletes.confirm(asked)
        #expect(rig.backend.purged.first?.items.map(\.id) == ["x", "y", "z"])
        #expect(rig.model.notice?.text == ShellWords.purged(count: 3))
    }

    @Test func oneItemInTheBinIsCountedAsOne() throws {
        let (rig, _) = try onBin([far("x")])
        rig.model.deletes.requestEmptyBin()
        let asked = try #require(rig.model.deletes.confirmation)
        #expect(
            ShellWords.confirmMessage(asked, names: rig.marfa.catalog.typeNames)
                == "The item in the Bin is deleted permanently. You can’t undo this.")
        #expect(ShellWords.confirmTitle(asked) == "Empty the Bin?")
        #expect(ShellWords.confirmButton(asked) == "Empty Bin")
    }

    @Test func anItemTheEmptyFindsChangedIsReportedAndTheRestGo() async throws {
        let (rig, _) = try onBin([far("x"), far("y")])
        rig.backend.failing = ["y"]
        rig.model.deletes.requestEmptyBin()
        await rig.model.deletes.confirm(try #require(rig.model.deletes.confirmation))
        #expect(rig.model.notice?.kind == .problem)
        #expect(rig.model.notice?.text.contains("1 of 2") == true)
    }

    @Test func anEmptyBinCannotBeEmptiedAndAsksNothing() throws {
        let (rig, _) = try onBin([])
        #expect(!rig.model.isEnabled(.emptyBin))
        rig.model.deletes.requestEmptyBin()
        #expect(rig.model.deletes.confirmation == nil)
    }

    @Test func emptyingTheBinNeedsTheServer() throws {
        let (rig, _) = try onBin([far("x")])
        #expect(rig.model.isEnabled(.emptyBin))
        rig.source.made.first?.connection = .offline(.canceled(message: "test"))
        #expect(!rig.model.isEnabled(.emptyBin))
    }

    @Test func deletingForGoodAnItemTheListDoesNotShowAsksTheServerNothing() async throws {
        let (rig, _) = try onBin([far("x")])
        await rig.model.deletes.preparePurge(["gone"])
        #expect(rig.backend.purgePlanned.isEmpty)
        #expect(rig.model.deletes.confirmation == nil)
        #expect(rig.model.notice?.text == ShellWords.notShownInBin.string)
    }

    @Test func deletingForGoodSendsTheVersionShown() async throws {
        let (rig, bin) = try onBin([far("x"), far("y")])
        bin.versions = ["y": 6]
        await rig.model.deletes.preparePurge(["y"])
        #expect(rig.backend.purgePlanned == [[.init(id: "y", version: 6)]])
        let asked = try #require(rig.model.deletes.confirmation)
        await rig.model.deletes.confirm(asked)
        #expect(rig.backend.purged.first?.items == [.init(id: "y", version: 6)])
    }

    @Test func deletingTheOpenItemForGoodClosesItsPage() async throws {
        let (rig, _) = try onBin([far("x"), far("y")])
        rig.model.open("x")
        try #require(rig.hub.openItemID == "x")

        await rig.model.deletes.preparePurge(["x"])
        await rig.model.deletes.confirm(try #require(rig.model.deletes.confirmation))

        #expect(rig.backend.purged.first?.items.map(\.id) == ["x"])
        #expect(rig.hub.openItemID == nil)
        #expect(rig.model.page.watcher == nil)
    }

    @Test func deletingAnotherItemForGoodLeavesTheOpenItemOpen() async throws {
        let (rig, _) = try onBin([far("x"), far("y")])
        rig.model.open("x")

        await rig.model.deletes.preparePurge(["y"])
        await rig.model.deletes.confirm(try #require(rig.model.deletes.confirmation))

        #expect(rig.hub.openItemID == "x")
    }

    @Test func anOpenItemTheBinRefusedToDeleteStaysOpen() async throws {
        let (rig, _) = try onBin([far("x")])
        rig.backend.failing = ["x"]
        rig.model.open("x")

        await rig.model.deletes.preparePurge(["x"])
        await rig.model.deletes.confirm(try #require(rig.model.deletes.confirmation))

        #expect(rig.hub.openItemID == "x")
        #expect(rig.model.notice?.kind == .problem)
    }

    @Test func emptyingTheBinClosesTheOpenItem() async throws {
        let (rig, _) = try onBin([far("x"), far("y")])
        rig.model.open("y")

        rig.model.deletes.requestEmptyBin()
        await rig.model.deletes.confirm(try #require(rig.model.deletes.confirmation))

        #expect(rig.hub.openItemID == nil)
    }

    @Test func theQuestionNamesTheOneItemItDeletesForGood() async throws {
        let (rig, _) = try onBin([far("x"), far("y")])
        await rig.model.deletes.preparePurge(["y"])
        let one = try #require(rig.model.deletes.confirmation)
        #expect(ShellWords.confirmTitle(one) == "Delete “Item y” permanently?")

        rig.model.deletes.confirmation = nil
        await rig.model.deletes.preparePurge(["x", "y"])
        #expect(ShellWords.confirmTitle(rig.model.deletes.confirmation) == "Delete 2 items permanently?")
    }

    @Test func anItemOnlyTheMarfasBinHoldsOpensInTheBinAndCanBeRestored() async throws {
        let row = far("far")
        let (rig, _) = try onBin([row])
        rig.model.open("far")
        let watcher = try #require(rig.model.page.watcher)
        #expect(watcher.status == .inBin(row))
        #expect(!watcher.hasNotArrived)
        #expect(watcher.row == row)

        #expect(!rig.model.isEnabled(.openInNewWindow))
        #expect(rig.model.itemActions(for: "far").openInWindow == nil)

        await rig.model.apply(.restore, to: ["far"])
        #expect(rig.backend.applied.last?.0 == .restore)
        #expect(rig.backend.applied.last?.1 == ["far"])
    }

    @Test func anItemInTheBinIsOfferedOnlyRestoreAndDeleteWhateverTheMenuAsks() {
        let binned = far("b")
        let kept = ItemRow.make("k", tier: .library)
        for command in [BrowserCommand.moveToFeed, .keepInLibrary, .archive, .unarchive, .addTag, .changeType] {
            #expect(!ShellModel.allows(command, for: binned), "\(command.id) is offered for an item in the Bin.")
        }
        #expect(ShellModel.allows(.restore, for: binned))
        #expect(ShellModel.allows(.moveToFeed, for: kept))
        #expect(!ShellModel.allows(.restore, for: kept))
    }

    @Test func aChangeAskedOfAnItemInTheBinSaysSoAndSendsNothing() async throws {
        let (rig, _) = try onBin([far("far"), far("other")])
        rig.model.open("far")

        await rig.model.apply(.setTier(.feed), to: ["far"])

        #expect(rig.backend.applied.isEmpty)
        #expect(rig.model.notice?.text == ShellWords.inBinCantChange(count: 1))
        #expect(ShellWords.inBinCantChange(count: 1).contains("in the Bin"))
    }

    @Test func restoringFromTheBinTakesTheRestoredItemsOutOfTheSelection() async throws {
        let (rig, _) = try onBin([far("x"), far("y"), far("z")])
        rig.model.page.click(0, command: false, shift: false)
        rig.model.page.click(1, command: true, shift: false)
        rig.model.page.click(2, command: true, shift: false)
        #expect(rig.model.page.selection.count == 3)

        await rig.model.apply(.restore, to: ["x", "y"])
        #expect(rig.model.page.selection.ids == ["z"])

        // So does Undo of a move to the Bin, which restores through the notice.
        rig.model.page.click(0, command: false, shift: false)
        await rig.model.undo(try #require(ShellModel.undoStep(for: .moveToBin, ids: ["x"])))
        #expect(rig.model.page.selection.isEmpty)
        rig.model.page.click(2, command: false, shift: false)

        // The page's own Restore on the open item, which is selected as well.
        rig.model.open("z")
        rig.model.itemActions(for: "z").restore()
        try await reach { rig.backend.applied.last?.1 == ["z"] }
        try await reach { rig.model.page.selection.isEmpty }
    }

    @Test func anItemInTheBinOpensInTheWindowThatKnowsItsRowWhateverTheSetting() throws {
        let row = far("far")
        let (rig, _) = try onBin([row])
        rig.preferences.itemOpening = .ownWindow
        rig.model.openRow(at: 0)
        #expect(rig.model.pendingWindow == nil)
        #expect(rig.model.page.watcher?.status == .inBin(row))

        rig.model.go(to: .allItems)
        rig.model.open("a", as: .ownWindow)
        #expect(rig.model.pendingWindow?.itemID == "a")
    }

    @Test func aCollectionInTheBinOpensAsAnItemWithRestore() async throws {
        let row = ItemRow.make("c1", type: BarPlace.collectionType, state: .trashed)
        let (rig, _) = try onBin([row])
        rig.model.openRow(at: 0)
        #expect(rig.model.place == .bin, "A collection in the Bin has no page of its own.")
        #expect(rig.model.navigation.openItemID == "c1")
        #expect(rig.model.page.watcher?.status == .inBin(row))
        #expect(rig.model.openCollectionID == nil)
        rig.model.showCollectionInstead()
        #expect(rig.model.navigation.openItemID == "c1")

        rig.model.closeItem()
        rig.model.page.select(only: 0)
        rig.model.openListed("c1")
        #expect(rig.model.place == .bin)
        #expect(rig.model.navigation.openItemID == "c1")
    }

    @Test func aTrashedCollectionListedElsewhereOpensAsAnItemAndGivesWayToNoPage() async throws {
        let row = ItemRow.make("c1", type: BarPlace.collectionType, state: .trashed)
        let rig = try Rig(world: [row], place: .allItems)
        rig.model.sync()
        rig.model.open("c1", listed: row)
        #expect(rig.model.place == .allItems)
        #expect(rig.model.navigation.openItemID == "c1")
        try await reach { rig.model.page.watcher?.status == .inBin(row) }
        #expect(rig.model.openCollectionID == nil)
        rig.model.showCollectionInstead()
        #expect(rig.model.navigation.openItemID == "c1")
    }

    @Test func anItemOpenedInTheBinHasNoEditorAndOneMovedThereWhileOpenKeepsIt() {
        #expect(!ItemPageView.showsEditor(for: "far", inBin: true, editorOpenFor: nil))
        #expect(!ItemPageView.showsEditor(for: "far", inBin: true, editorOpenFor: "other"))
        #expect(ItemPageView.showsEditor(for: "far", inBin: true, editorOpenFor: "far"))
        #expect(ItemPageView.showsEditor(for: "a", inBin: false, editorOpenFor: nil))
    }
}
