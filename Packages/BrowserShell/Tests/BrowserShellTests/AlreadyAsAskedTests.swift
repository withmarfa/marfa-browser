import BrowserCore
import Foundation
import TestSupport
import Testing

import enum Marfa.Tier

@testable import BrowserShell

/// An action on a selection that holds items already where it takes them: the notice, the selection and the undo count
/// and act only on the items it moved.
@MainActor
struct AlreadyAsAskedTests {
    private func rig(_ ids: [String]) throws -> Rig {
        let rig = try Rig(world: ids.map { .make($0) })
        rig.model.sync()
        rig.model.page.selectAll()
        return rig
    }

    // MARK: A mixed selection

    @Test(arguments: [
        (BrowserCommand.archive, ItemAction.unarchive, "3 items archived."),
        (.unarchive, .archive, "3 items unarchived."),
    ])
    func aMixedSelectionCountsAndUndoesOnlyTheItemsThatMoved(
        command: BrowserCommand, undoing: ItemAction, said: String
    ) async throws {
        let rig = try rig(["a", "b", "c", "d", "e"])
        rig.backend.alreadyThere = ["a", "b"]
        rig.model.perform(command)
        try await reach { rig.model.notice != nil }

        #expect(rig.backend.applied.first?.1 == ["a", "b", "c", "d", "e"])
        #expect(rig.model.notice?.kind == .info)
        #expect(rig.model.notice?.text == said)
        #expect(rig.model.page.selection.isEmpty, "An item already there needs no more acting on.")
        let step = try #require(rig.model.notice?.undo)
        #expect(step.action == undoing)
        #expect(step.ids == ["c", "d", "e"])

        await rig.model.undo(step)
        #expect(rig.backend.applied.last?.0 == undoing)
        #expect(rig.backend.applied.last?.1 == ["c", "d", "e"])
    }

    @Test func commandZAfterAMixedSelectionUndoesOnlyTheItemsThatMoved() async throws {
        let rig = try rig(["a", "b", "c"])
        rig.backend.alreadyThere = ["b"]
        await rig.model.apply(.moveToBin, to: ["a", "b", "c"])
        #expect(rig.model.notice?.text == "2 items moved to the Bin.")

        rig.model.undoManager.undo()
        try await reach { rig.backend.applied.count == 2 }
        #expect(rig.backend.applied.last?.0 == .restore)
        #expect(rig.backend.applied.last?.1 == ["a", "c"])
    }

    // MARK: Every item already there

    @Test(arguments: [
        (ItemAction.archive, "2 items are already archived."),
        (.unarchive, "2 items aren’t archived."),
        (.moveToBin, "2 items are already in the Bin."),
    ])
    func whenEveryItemIsAlreadyThereTheNoticeSaysSoAndOffersNoUndo(action: ItemAction, said: String) async throws {
        let rig = try rig(["a", "b"])
        rig.backend.alreadyThere = ["a", "b"]
        await rig.model.apply(action, to: ["a", "b"])

        #expect(rig.model.notice?.kind == .info)
        #expect(rig.model.notice?.text == said)
        #expect(rig.model.notice?.undo == nil)
        #expect(rig.model.noticeUndo == nil)
        #expect(!rig.model.undoManager.canUndo, "Command-Z has nothing to undo.")
        #expect(rig.model.page.selection.isEmpty)
    }

    @Test(arguments: [
        (Tier.library, "This item is already in the Library."), (.feed, "This item is already in the Feed."),
    ])
    func aTierMoveOfAnItemAlreadyInTheTierSaysSo(tier: Tier, said: String) async throws {
        let rig = try rig(["a"])
        rig.backend.alreadyThere = ["a"]
        await rig.model.apply(.setTier(tier), to: ["a"])

        #expect(rig.model.notice?.text == said)
        #expect(rig.model.notice?.undo == nil)
        #expect(!rig.model.undoManager.canUndo)
    }

    @Test func aTierMoveOfAMixedSelectionCountsOnlyTheItemsThatMoved() async throws {
        let rig = try rig(["a", "b", "c"])
        rig.backend.alreadyThere = ["b"]
        await rig.model.apply(.setTier(.feed), to: ["a", "b", "c"])
        #expect(rig.model.notice?.text == "2 items moved to the Feed.")
    }

    // MARK: A real failure

    @Test func aRealFailureAmongMovedAndAlreadyThereItemsCountsOnlyTheFailureAndStillOffersUndo() async throws {
        let rig = try rig(["a", "b", "c", "d"])
        rig.backend.alreadyThere = ["b"]
        rig.backend.failing = ["c"]
        await rig.model.apply(.archive, to: ["a", "b", "c", "d"])

        #expect(rig.model.notice?.kind == .problem)
        #expect(rig.model.notice?.text == "1 of 3 items could not be changed. No.")
        #expect(rig.model.page.selection.ids == ["c"], "Only the item that failed still needs acting on.")
        let step = try #require(rig.model.notice?.undo, "The notice offers to undo what did move.")
        #expect(step.ids == ["a", "d"])
        #expect(rig.model.undoManager.undoMenuItemTitle == "Undo Archive")

        rig.model.undoManager.undo()
        try await reach { rig.backend.applied.count == 2 }
        #expect(rig.backend.applied.last?.0 == .unarchive)
        #expect(rig.backend.applied.last?.1 == ["a", "d"])
        #expect(rig.model.notice == nil, "Command-Z takes the notice's Undo away.")
    }

    @Test func aFailureWithNothingMovedOffersNoUndo() async throws {
        let rig = try rig(["a", "b"])
        rig.backend.alreadyThere = ["b"]
        rig.backend.failing = ["a"]
        await rig.model.apply(.archive, to: ["a", "b"])

        #expect(rig.model.notice?.kind == .problem)
        #expect(rig.model.notice?.text == "No.", "One item was tried, so its reason stands alone.")
        #expect(rig.model.notice?.undo == nil)
        #expect(!rig.model.undoManager.canUndo)
    }

    // MARK: Undo and Redo

    @Test func aRedoMovesOnlyTheItemsTheUndoMoved() async throws {
        let rig = try rig(["a", "b", "c"])
        let manager = rig.model.undoManager
        await rig.model.apply(.archive, to: ["a", "b", "c"])
        rig.backend.alreadyThere = ["b"]  // Another device unarchived "b" since.

        manager.undo()
        try await reach { rig.backend.applied.count == 2 }
        #expect(rig.backend.applied.last?.0 == .unarchive)
        #expect(rig.backend.applied.last?.1 == ["a", "b", "c"])
        #expect(manager.undoMenuItemTitle == "Undo")
        #expect(manager.redoMenuItemTitle == "Redo Archive")

        manager.redo()
        try await reach { rig.backend.applied.count == 3 }
        #expect(rig.backend.applied.last?.0 == .archive)
        #expect(rig.backend.applied.last?.1 == ["a", "c"], "The Undo left \"b\" as it was, so the Redo does.")

        rig.backend.alreadyThere = []
        manager.undo()
        try await reach { rig.backend.applied.count == 4 }
        #expect(rig.backend.applied.last?.0 == .unarchive)
        #expect(rig.backend.applied.last?.1 == ["a", "c"])
    }

    @Test func anUndoThatFindsEveryItemAlreadyAsAskedLeavesNothingToRedoAndSaysSo() async throws {
        let rig = try rig(["a", "b"])
        let manager = rig.model.undoManager
        await rig.model.apply(.archive, to: ["a", "b"])
        rig.backend.alreadyThere = ["a", "b"]

        manager.undo()
        try await reach { rig.backend.applied.count == 2 }

        #expect(!manager.canRedo)
        #expect(!manager.canUndo)
        #expect(rig.model.notice?.text == "2 items aren’t archived.")
        #expect(rig.model.notice?.undo == nil)
    }

    @Test func theNoticesUndoThatFindsSomeItemsAlreadyAsAskedLeavesNothingForCommandZ() async throws {
        let rig = try rig(["a", "b"])
        await rig.model.apply(.moveToBin, to: ["a", "b"])
        let step = try #require(rig.model.notice?.undo)
        rig.backend.alreadyThere = ["b"]

        await rig.model.undo(step)

        #expect(rig.backend.applied.map(\.0) == [.moveToBin, .restore])
        #expect(rig.model.notice == nil, "Some items moved, so there is nothing to say.")
        #expect(!rig.model.undoManager.canUndo)
        #expect(!rig.model.undoManager.canRedo)
    }

    @Test func anUndoThatFailsForSomeItemsAndFindsOthersAlreadyThereOffersOnlyTheFailedAgain() async throws {
        let rig = try rig(["a", "b", "c"])
        let manager = rig.model.undoManager
        await rig.model.apply(.archive, to: ["a", "b", "c"])
        rig.backend.alreadyThere = ["a"]
        rig.backend.failing = ["b"]

        manager.undo()
        try await reach { rig.model.notice?.kind == .problem }
        #expect(rig.model.notice?.text == "1 of 2 items could not be changed. No.")
        #expect(!manager.canRedo)

        rig.backend.failing = []
        rig.backend.alreadyThere = []
        manager.undo()
        try await reach { rig.backend.applied.count == 3 }
        #expect(rig.backend.applied.last?.0 == .unarchive)
        #expect(rig.backend.applied.last?.1 == ["b"])
    }
}
