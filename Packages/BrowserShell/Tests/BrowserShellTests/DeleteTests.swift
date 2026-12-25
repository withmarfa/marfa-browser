import BrowserCore
import Foundation
import Marfa
import SwiftUI
import TestSupport
import Testing

@testable import BrowserShell

@MainActor
struct DeleteTests {
    private func selected(_ world: [ItemRow] = [.make("a"), .make("b")]) throws -> Rig {
        let rig = try Rig(world: world)
        rig.model.sync()
        rig.model.page.click(0, command: false, shift: false)
        return rig
    }

    @Test func aDeleteThatTakesNothingElseGoesAheadAndOffersToUndoIt() async throws {
        let rig = try selected()
        await rig.model.deletes.prepareDelete(["a"])
        #expect(rig.backend.previewed == [["a"]])
        #expect(rig.model.deletes.confirmation == nil)
        #expect(rig.backend.deleted.map(\.named) == [["a"]])
        #expect(rig.model.notice?.undo?.action == .restore)
        #expect(rig.model.notice?.undo?.ids == ["a"])
        #expect(rig.model.page.selection.isEmpty)
    }

    @Test func moveToBinOnAnItemFoundFromTheBinMovesItToTheBin() async throws {
        let rig = try Rig(world: [ItemRow.make("t", state: .trashed)], place: .bin)
        rig.model.sync()
        rig.model.paletteHost.perform(.moveToBin, on: ItemRow.make("a"))
        try await reach { rig.backend.deleted.map(\.named) == [["a"]] }
        #expect(rig.backend.purgePlanned.isEmpty)
        #expect(rig.model.notice?.text != ShellWords.notShownInBin.string)
    }

    @Test func moveToBinOnAnItemOpenFromTheBinMovesItToTheBin() async throws {
        let rig = try Rig(world: [ItemRow.make("t", state: .trashed)], place: .bin)
        rig.model.sync()
        let moveToBin = try #require(rig.model.itemActions(for: "a").moveToBin)
        moveToBin()
        try await reach { rig.backend.deleted.map(\.named) == [["a"]] }
        #expect(rig.backend.purgePlanned.isEmpty)
    }

    @Test func aDeleteThatTakesOtherItemsShowsThemAndWaitsForTheAnswer() async throws {
        let rig = try selected()
        rig.backend.takenWithDelete = [
            .init(id: "c1", type: "core.note"), .init(id: "c2", type: "core.note"), .init(id: "f1", type: "core.file"),
        ]
        await rig.marfa.catalog.read()
        await rig.model.deletes.prepareDelete(["a"])

        let asked = try #require(rig.model.deletes.confirmation)
        #expect(asked.kind == .moveToBin)
        #expect(ShellWords.confirmTitle(asked) == "Move this item to the Bin?")
        #expect(ShellWords.confirmButton(asked.kind) == "Move to Bin")
        #expect(asked.preview?.othersCount == 3)
        #expect(rig.backend.deleted.isEmpty)
        #expect(rig.backend.applied.isEmpty)
        let message = ShellWords.confirmMessage(asked, names: rig.marfa.catalog.typeNames)
        #expect(message.contains("2 Notes"))
        #expect(message.contains("1 File"))

        await rig.model.deletes.confirm(asked)
        #expect(rig.backend.deleted.first?.taken.count == 3)
        #expect(rig.model.deletes.confirmation == nil)
        #expect(rig.model.notice?.undo?.action == .restore)
    }

    @Test func deleteWhileAnAskedMoveToTheBinRunsDoesNothing() async throws {
        let rig = try selected()
        rig.backend.previewError = MarfaError.network(message: "The request did not reach the server.")
        await rig.model.deletes.prepareDelete(["a"])
        let asked = try #require(rig.model.deletes.confirmation)
        let (gate, open) = AsyncStream<Void>.makeStream()
        rig.backend.applyGate = gate
        let moving = Task { await rig.model.deletes.confirm(asked) }
        try await reach { !rig.backend.applied.isEmpty }

        rig.model.perform(.moveToBin)
        open.finish()
        await moving.value
        // The refused Move to Bin would show within this wait, which ends at once if it does.
        #expect(
            !(await eventually(timeout: .milliseconds(100)) {
                rig.backend.previewed.count > 1 || rig.backend.applied.count > 1
                    || rig.model.deletes.confirmation != nil
            }))

        #expect(rig.backend.previewed == [["a"]])
        #expect(rig.backend.applied.count == 1)
        #expect(rig.model.deletes.confirmation == nil)
    }

    @Test func aDeleteTheServerCannotPreviewSaysSoAndAsksFirst() async throws {
        let rig = try selected()
        rig.backend.previewError = MarfaError.network(message: "The request did not reach the server.")
        await rig.model.deletes.prepareDelete(["a", "b"])

        let asked = try #require(rig.model.deletes.confirmation)
        #expect(asked.kind == .moveToBin)
        #expect(asked.preview == nil)
        #expect(rig.backend.applied.isEmpty)
        #expect(ShellWords.confirmMessage(asked, names: rig.marfa.catalog.typeNames).contains("can’t be shown"))

        await rig.model.deletes.confirm(asked)
        #expect(rig.backend.applied.first?.0 == .moveToBin)
        #expect(rig.backend.applied.first?.1 == ["a", "b"])
        #expect(rig.backend.deleted.isEmpty)
    }

    @Test func aDeleteWithNoPreviewCountsAndUndoesOnlyTheItemsItMoved() async throws {
        let rig = try selected()
        rig.backend.previewError = MarfaError.network(message: "The request did not reach the server.")
        rig.backend.alreadyThere = ["a"]
        await rig.model.deletes.prepareDelete(["a", "b"])
        await rig.model.deletes.confirm(try #require(rig.model.deletes.confirmation))

        #expect(rig.model.notice?.text == ShellWords.done(.moveToBin, count: 1))
        #expect(rig.model.notice?.undo?.ids == ["b"])
        #expect(rig.model.notice?.kind == .info, "An item already in the Bin is not a failure.")
    }

    @Test func aPreviewedDeleteCountsAndUndoesOnlyTheItemsItMoved() async throws {
        let rig = try selected()
        rig.backend.alreadyThere = ["a"]
        await rig.model.deletes.prepareDelete(["a", "b"])

        #expect(rig.backend.deleted.map(\.named) == [["a", "b"]])
        #expect(rig.model.notice?.text == ShellWords.done(.moveToBin, count: 1))
        #expect(rig.model.notice?.undo?.ids == ["b"])
        #expect(rig.model.notice?.kind == .info, "An item already in the Bin is not a failure.")
    }

    @Test func aPreviewRefusedForAnyOtherReasonSaysWhyAndDeletesNothing() async throws {
        let rig = try selected()
        rig.backend.previewError = MarfaError.forbidden(
            code: "type_not_permitted", message: "The key may not delete notes.", server: nil)
        await rig.model.deletes.prepareDelete(["a", "b"])

        #expect(rig.model.deletes.confirmation == nil)
        #expect(rig.backend.applied.isEmpty)
        #expect(rig.backend.deleted.isEmpty)
        let notice = try #require(rig.model.notice)
        #expect(notice.kind == .problem)
        #expect(notice.text.contains("The key may not delete notes."))
        #expect(!notice.text.contains("can’t be reached"))
    }

    @Test func anItemThatCanNoLongerBeDeletedIsNamedAndTheRestGo() async throws {
        let rig = try selected()
        rig.backend.refusedOnPreview = ["b": "The item is no longer here."]
        await rig.model.deletes.prepareDelete(["a", "b"])

        #expect(rig.model.deletes.confirmation == nil)
        #expect(rig.backend.deleted.map(\.named) == [["a"]])
        #expect(rig.backend.applied.isEmpty)
        let notice = try #require(rig.model.notice)
        #expect(notice.kind == .problem)
        #expect(notice.text.contains("1 of 2"))
        #expect(notice.text.contains("The item is no longer here."))
    }

    @Test func aQuestionAboutADeleteSaysWhichItemsCannotBeDeleted() async throws {
        let rig = try selected()
        rig.backend.takenWithDelete = [.init(id: "c1", type: "core.note")]
        rig.backend.refusedOnPreview = ["b": "The item is no longer here."]
        await rig.model.deletes.prepareDelete(["a", "b"])

        let asked = try #require(rig.model.deletes.confirmation)
        let message = ShellWords.confirmMessage(asked, names: rig.marfa.catalog.typeNames)
        #expect(message.contains("1 of the items can’t be moved to the Bin. The item is no longer here."))
    }

    @Test func deletingForGoodAnItemTheBinNoLongerHoldsSaysSoWithoutAsking() async throws {
        let rig = try Rig(world: [ItemRow.make("a", state: .trashed)], place: .bin)
        rig.model.sync()
        rig.backend.refusedOnPurgePlan = ["a": "The item is no longer in the Bin."]
        await rig.model.deletes.preparePurge(["a"])
        #expect(rig.backend.purgePlanned == [[.init(id: "a", version: 1)]])
        #expect(rig.model.deletes.confirmation == nil)
        #expect(rig.backend.purged.isEmpty)
        #expect(rig.model.notice?.kind == .problem)
        #expect(rig.model.notice?.text == "The item is no longer in the Bin.")
    }

    @Test func deletingForGoodNamesTheItemsTheBinNoLongerHoldsInTheQuestion() async throws {
        let rig = try Rig(world: [ItemRow.make("a", state: .trashed), ItemRow.make("b", state: .trashed)], place: .bin)
        rig.model.sync()
        rig.backend.refusedOnPurgePlan = ["b": "The item is no longer in the Bin."]
        await rig.model.deletes.preparePurge(["a", "b"])

        let asked = try #require(rig.model.deletes.confirmation)
        #expect(asked.ids == ["a"])
        let message = ShellWords.confirmMessage(asked, names: rig.marfa.catalog.typeNames)
        #expect(
            message
                == "The item is deleted permanently. 1 of the items can’t be deleted. The item is no longer in the Bin. You can’t undo this."
        )
    }

    @Test func offlineTheServerIsNotAskedAndTheDeleteStillAsksFirst() async throws {
        let rig = try selected()
        rig.source.made.first?.connection = .offline(.canceled(message: "test"))
        await rig.model.deletes.prepareDelete(["a"])
        #expect(rig.backend.previewed.isEmpty)
        #expect(try #require(rig.model.deletes.confirmation).preview == nil)
    }

    @Test func aSecondDeleteWhileTheFirstIsReadOrAskedDoesNothing() async throws {
        let rig = try selected()
        rig.backend.takenWithDelete = [.init(id: "c1", type: "core.note")]
        let (gate, open) = AsyncStream<Void>.makeStream()
        rig.backend.previewGate = gate
        // A question stops the next delete only for a moment, which a busy runner can outlast.
        let clock = Date(timeIntervalSince1970: 1_000)
        rig.model.deletes.now = { clock }

        rig.model.perform(.moveToBin)
        rig.model.perform(.moveToBin)
        try await reach { rig.backend.previewed.count == 1 }
        rig.model.perform(.moveToBin)
        open.yield()
        try await reach { rig.model.deletes.confirmation != nil }

        #expect(rig.backend.previewed.count == 1)
        let asked = try #require(rig.model.deletes.confirmation)
        rig.model.perform(.moveToBin)
        #expect(rig.model.deletes.confirmation?.id == asked.id)
        #expect(rig.backend.previewed.count == 1)
    }

    @Test func aFailedDeleteSaysWhyAndKeepsTheSelection() async throws {
        let rig = try selected()
        rig.backend.failing = ["a"]
        await rig.model.deletes.prepareDelete(["a"])
        #expect(rig.model.notice?.kind == .problem)
        #expect(rig.model.page.selection.ids == ["a"])
    }

    @Test func aLongDeleteShowsHowFarItHasGotAndAsksFirstEvenWhenNothingElseGoes() async throws {
        let ids = (0..<50).map { "i\($0)" }
        let rig = try selected(ids.map { ItemRow.make($0) })
        let (gate, open) = AsyncStream<Void>.makeStream()
        rig.backend.groupGate = gate

        rig.model.requestDelete(ids)
        try await reach { rig.model.deletes.deleteProgress != nil }
        #expect(rig.model.deletes.deleteProgress == .init(stage: .reading, done: 20, total: 50))
        rig.model.requestDelete(ids)
        open.yield()
        try await reach { rig.model.deletes.confirmation != nil }

        #expect(rig.backend.previewed.count == 1)
        #expect(rig.model.deletes.deleteProgress == nil)
        let asked = try #require(rig.model.deletes.confirmation)
        #expect(asked.preview?.othersCount == 0)
        #expect(ShellWords.confirmMessage(asked, names: rig.marfa.catalog.typeNames).contains("Nothing else goes"))
        #expect(rig.backend.deleted.isEmpty)

        let (deleteGate, openDelete) = AsyncStream<Void>.makeStream()
        rig.backend.groupGate = deleteGate
        let confirming = Task { await rig.model.deletes.confirm(asked) }
        try await reach { rig.model.deletes.deleteProgress != nil }
        #expect(rig.model.deletes.deleteProgress == .init(stage: .deleting, done: 20, total: 50))
        openDelete.yield()
        await confirming.value
        #expect(rig.model.deletes.deleteProgress == nil)
        #expect(rig.model.notice?.undo?.ids.count == 50)
    }

    @Test func theQuestionAfterALongDeleteWaitsForTheProgressSheetToGo() async throws {
        let ids = (0..<50).map { "i\($0)" }
        let rig = try selected(ids.map { ItemRow.make($0) })
        let (gate, open) = AsyncStream<Void>.makeStream()
        rig.backend.groupGate = gate

        rig.model.requestDelete(ids)
        try await reach { rig.model.deletes.deleteProgress != nil }
        rig.model.deletes.progressSheetAppeared()
        open.yield()
        try await reach { rig.model.deletes.deleteProgress == nil }
        #expect(!(await eventually(timeout: .milliseconds(100)) { rig.model.deletes.confirmation != nil }))

        #expect(rig.model.deletes.confirmation == nil)
        rig.model.deletes.progressSheetDismissed()
        let asked = try #require(rig.model.deletes.confirmation)
        #expect(asked.kind == .moveToBin)
        #expect(asked.preview?.othersCount == 0)
        rig.model.deletes.progressSheetDismissed()
        #expect(rig.model.deletes.confirmation?.id == asked.id)
    }

    @Test func aQuestionThatNeverReachedTheScreenDoesNotStopTheNextDelete() async throws {
        let rig = try selected()
        rig.backend.takenWithDelete = [.init(id: "c1", type: "core.note")]
        var clock = Date(timeIntervalSince1970: 1_000)
        rig.model.deletes.now = { clock }

        rig.model.requestDelete(["a"])
        try await reach { rig.model.deletes.confirmation != nil }
        let stale = try #require(rig.model.deletes.confirmation)

        rig.model.requestDelete(["a"])
        #expect(
            !(await eventually(timeout: .milliseconds(100)) {
                rig.backend.previewed.count > 1 || rig.model.deletes.confirmation?.id != stale.id
            }))
        #expect(rig.model.deletes.confirmation?.id == stale.id)
        #expect(rig.backend.previewed.count == 1)

        clock.addTimeInterval(DeleteFlow.questionGrace + 1)
        rig.model.requestDelete(["a"])
        try await reach { rig.backend.previewed.count == 2 }
        try await reach { rig.model.deletes.confirmation?.id != stale.id }
        #expect(rig.model.deletes.confirmation?.kind == .moveToBin)
    }

    @Test func aQuestionHeldBackForASheetThatNeverShowedStillComesUp() async throws {
        let ids = (0..<50).map { "i\($0)" }
        let rig = try selected(ids.map { ItemRow.make($0) })
        await rig.model.deletes.prepareDelete(ids)
        #expect(rig.model.deletes.confirmation != nil)
        #expect(rig.model.deletes.deleteProgress == nil)
    }

    @Test func stoppingWhileWhatGoesIsReadDeletesNothingAndAsksNothing() async throws {
        let ids = (0..<50).map { "i\($0)" }
        let rig = try selected(ids.map { ItemRow.make($0) })
        let (gate, open) = AsyncStream<Void>.makeStream()
        rig.backend.groupGate = gate

        rig.model.requestDelete(ids)
        try await reach { rig.model.deletes.deleteProgress != nil }
        rig.model.deletes.cancelDelete()
        open.yield()
        try await reach { rig.model.deletes.deleteProgress == nil }

        #expect(rig.model.deletes.deleteProgress == nil)
        #expect(rig.model.deletes.confirmation == nil)
        #expect(rig.model.notice == nil)
        #expect(rig.backend.deleted.isEmpty)
        #expect(rig.backend.applied.isEmpty)
    }

    @Test func stoppingADeleteKeepsWhatItDidNotReachAndSaysSo() async throws {
        let ids = (0..<50).map { "i\($0)" }
        let rig = try selected(ids.map { ItemRow.make($0) })
        await rig.model.deletes.prepareDelete(ids)
        let asked = try #require(rig.model.deletes.confirmation)

        let (gate, open) = AsyncStream<Void>.makeStream()
        rig.backend.groupGate = gate
        let confirming = Task { await rig.model.deletes.confirm(asked) }
        try await reach { rig.model.deletes.deleteProgress != nil }
        rig.model.deletes.cancelDelete()
        open.yield()
        await confirming.value

        #expect(rig.model.deletes.deleteProgress == nil)
        #expect(rig.model.notice?.kind == .problem)
        #expect(rig.model.notice?.text.contains("30 of 50") == true)
    }

    @Test func aPreviewTheServerCutShortSaysHowManyGoWithoutNamingThem() {
        let cut = DeletePreview(named: ["a"], taken: [], takenIsWhole: false, othersCount: 250)
        let asked = DeleteFlow.Confirmation(kind: .moveToBin, ids: ["a"], preview: cut)
        #expect(ShellWords.confirmMessage(asked, names: TypeNames()).contains("250 other items"))

        let most = DeletePreview(named: ["a", "b"], takenIsWhole: false, othersCount: 40, countIsExact: false)
        let askedMost = DeleteFlow.Confirmation(kind: .moveToBin, ids: ["a", "b"], preview: most)
        #expect(ShellWords.confirmMessage(askedMost, names: TypeNames()).contains("Up to 40 other items"))
    }
}

struct DeletePreviewSumTests {
    private func taken(_ ids: String...) -> [DeletePreview.Taken] { ids.map { .init(id: $0, type: "core.note") } }

    private func plan(_ named: [String], takes: [DeletePreview.Taken], count: Int, cut: Bool = false) -> DeletePlan {
        var entries = named.map { DeletePlan.Entry(id: $0) }
        entries[0].takes = takes
        entries[0].isCut = cut
        return DeletePlan(entries: entries, count: count)
    }

    @Test func anItemTwoNamedItemsShareIsListedOnceAndANamedItemIsNeverAmongTheOthers() {
        let sum = DeletePreview(
            named: ["a", "b", "c"],
            plans: [
                plan(["a", "b"], takes: taken("x", "y", "x"), count: 4),
                plan(["c"], takes: taken("y", "z", "a"), count: 4),
            ])
        #expect(sum.taken.map(\.id) == ["x", "y", "z"])
        #expect(sum.othersCount == 3)
        #expect(sum.takenIsWhole)
        #expect(sum.countIsExact)
    }

    @Test func onePreviewCutShortStillCountsExactly() {
        let sum = DeletePreview(named: ["a"], plans: [plan(["a"], takes: taken("x", "y"), count: 251, cut: true)])
        #expect(sum.othersCount == 250)
        #expect(!sum.takenIsWhole)
        #expect(sum.countIsExact)
    }

    @Test func severalPreviewsWithOneCutShortGiveTheMostThereCanBe() {
        let sum = DeletePreview(
            named: ["a", "b"],
            plans: [plan(["a"], takes: taken("x"), count: 201, cut: true), plan(["b"], takes: taken("x"), count: 2)])
        #expect(sum.othersCount == 201)
        #expect(!sum.countIsExact)
    }

    @Test func aDeleteThatTakesNothingElseHasNoOthers() {
        let sum = DeletePreview(named: ["a"], plans: [plan(["a"], takes: [], count: 1)])
        #expect(sum.othersCount == 0)
        #expect(sum.taken.isEmpty)
    }
}

@MainActor
struct ListKeyTests {
    @Test func aHeldDeleteKeyDeletesOnce() {
        #expect(ListKeys.action(for: .delete, isRepeat: false) == .delete)
        #expect(ListKeys.action(for: .delete, isRepeat: true) == .nothing)
        #expect(ListKeys.action(for: .deleteForward, isRepeat: true) == .nothing)
    }

    @Test func theMacsDeleteKeyIsAKeyOfItsOwnThatTheListMatches() {
        // KeyPress.key for the Mac's Delete (key code 51, which types U+007F) equals neither of SwiftUI's two names.
        #expect(KeyEquivalent.macDelete.character == "\u{7F}")
        #expect(KeyEquivalent.macDelete != .delete)
        #expect(KeyEquivalent.macDelete != .deleteForward)
        #expect(ListKeys.action(for: .macDelete, isRepeat: false) == .delete)
        #expect(ListKeys.action(for: .macDelete, modifiers: .command, isRepeat: false) == .delete)
        #expect(ListKeys.action(for: .macDelete, isRepeat: true) == .nothing)
        #expect(ListKeys.action(for: .macDelete, modifiers: .command, isRepeat: true) == .nothing)
    }

    @Test func optionCommandDeletePutsBackAndNeverDeletes() {
        for key in [KeyEquivalent.macDelete, .delete, .deleteForward] {
            #expect(ListKeys.action(for: key, modifiers: [.command, .option], isRepeat: false) == .restore)
            #expect(ListKeys.action(for: key, modifiers: [.command, .option], isRepeat: true) == .nothing)
        }
    }

    @Test func aHeldArrowKeepsMovingAndOtherKeysActOnce() {
        #expect(ListKeys.action(for: .downArrow, isRepeat: true) == .move(.by(1), extending: false))
        #expect(ListKeys.action(for: .upArrow, modifiers: .shift, isRepeat: false) == .move(.by(-1), extending: true))
        #expect(ListKeys.action(for: .return, isRepeat: false) == .open)
        #expect(ListKeys.action(for: .return, isRepeat: true) == .nothing)
        #expect(ListKeys.action(for: .space, isRepeat: true) == .nothing)
        #expect(ListKeys.action(for: "x", characters: "x", modifiers: .command, isRepeat: false) == nil)
    }

    @Test func aCommandThatChangesItemsRunsOnceForEachPress() {
        #expect(BrowserShell.runsOncePerPress(.moveToBin))
        #expect(BrowserShell.runsOncePerPress(.restore))
        #expect(BrowserShell.runsOncePerPress(.archive))
        #expect(!BrowserShell.runsOncePerPress(.back))
        #expect(!BrowserShell.runsOncePerPress(.goHome))
    }
}
