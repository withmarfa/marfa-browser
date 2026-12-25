import BrowserCore
import BrowserDesign
import Foundation
import Marfa
import TestSupport
import Testing

import enum Marfa.ItemState

@testable import BrowserShell

/// An item's own window: its commands act on its item, say how an action went, and hand the rest to a browser window.
@MainActor
struct ItemWindowTests {
    /// What the window did that a test reads.
    @MainActor
    final class Calls {
        var closed = 0
        var forwarded = 0
    }

    /// The model of the window of item `a`, in a Marfa that holds `world`.
    private func window(_ world: [ItemRow] = [.make("a")]) throws -> (rig: Rig, calls: Calls) {
        let rig = try Rig(world: world, place: .allItems)
        let calls = Calls()
        let watcher = ItemWatcher(itemID: "a", source: rig.source)
        rig.model.windowItem = WindowItem(
            id: "a", watcher: watcher, close: { calls.closed += 1 }, bringBrowserForward: { calls.forwarded += 1 })
        return (rig, calls)
    }

    private func enabled(_ commands: [BrowserCommand], in rig: Rig) -> [String] {
        commands.filter { rig.model.isEnabled($0) }.map(\.id)
    }

    // MARK: Which commands run

    @Test func theAppWideAndItemCommandsRunInTheWindowOfAnActiveLibraryItem() throws {
        let (rig, _) = try window()
        let runs: [BrowserCommand] = [
            .newItem, .quickAdd, .addFiles, .newView, .searchItems, .searchCommands, .goHome, .goAllItems,
            .goLibrary, .goFeed, .goBin, .copyLink, .moveToFeed, .addTag, .changeType, .archive, .moveToBin,
            .toggleInfo, .closeItem,
        ]
        #expect(enabled(runs, in: rig) == runs.map(\.id))
    }

    @Test func theCommandsThatMakeNoSenseInTheWindowStayDimmed() throws {
        let (rig, _) = try window()
        let dimmed: [BrowserCommand] = [
            .back, .forward, .openItem, .openInNewWindow, .quickLook, .keepInLibrary, .unarchive, .restore,
            .emptyBin, .showAsList, .showAsGallery, .toggleArchived, .saveAsView, .deleteView,
            .renameCollection, .deleteCollection,
        ]
        #expect(enabled(dimmed, in: rig).isEmpty)
    }

    @Test func theFileCommandsRunOnlyOnTheFileTheItemsPageShows() throws {
        let (rig, _) = try window()
        let files: [BrowserCommand] = [.openWith, .saveCopy, .print]
        #expect(enabled(files, in: rig).isEmpty)

        let zip = ShownFile(itemID: "a", url: URL(filePath: "/tmp/a/Archive.zip"), kind: .fileInfo)
        rig.model.fileCommands.show(zip)
        #expect(enabled(files, in: rig) == [BrowserCommand.openWith.id, BrowserCommand.saveCopy.id])

        rig.model.fileCommands.show(ShownFile(itemID: "a", url: URL(filePath: "/tmp/a/Scan.pdf"), kind: .pdf))
        #expect(enabled(files, in: rig) == files.map(\.id))

        // A page of another item that reports late, or goes, changes nothing for this window's item.
        rig.model.fileCommands.show(ShownFile(itemID: "b", url: URL(filePath: "/tmp/b/Scan.pdf"), kind: .pdf))
        #expect(enabled(files, in: rig).isEmpty)
        rig.model.fileCommands.show(zip)
        rig.model.fileCommands.stopShowing("b")
        #expect(enabled(files, in: rig).count == 2)
        rig.model.fileCommands.stopShowing("a")
        #expect(enabled(files, in: rig).isEmpty)
    }

    @Test func theItemCommandsFollowWhereTheItemStands() throws {
        let feed = ItemRow.make("a", tier: .feed)
        let (inFeed, _) = try window([feed])
        #expect(enabled([.keepInLibrary, .moveToFeed], in: inFeed) == [BrowserCommand.keepInLibrary.id])

        let (archived, _) = try window([.make("a", state: .archived)])
        #expect(enabled([.archive, .unarchive], in: archived) == [BrowserCommand.unarchive.id])

        let (binned, _) = try window([.make("a", state: .trashed)])
        #expect(
            enabled([.restore, .moveToBin, .archive, .addTag, .changeType], in: binned) == [BrowserCommand.restore.id])
        #expect(enabled([.copyLink, .newItem, .goBin], in: binned).count == 3)
    }

    @Test func aWindowWhoseItemIsGoneCanOnlyBeClosedAndHandOverTheAppWideCommands() throws {
        let (rig, _) = try window([])
        #expect(enabled([.copyLink, .archive, .moveToBin, .addTag], in: rig).isEmpty)
        #expect(enabled([.closeItem, .newItem, .searchItems], in: rig).count == 3)
    }

    @Test func theMenuOfTheBrowserIsNotChangedByTheWindowItem() throws {
        let rig = try Rig(world: [.make("a")], place: .allItems)
        rig.model.sync()
        #expect(!rig.model.isEnabled(.archive), "Nothing is chosen.")
        #expect(rig.model.isEnabled(.newItem))
    }

    @Test func moveToBinSaysMoveToBinInTheWindowWhateverTheBrowserShows() throws {
        let (rig, _) = try window()
        rig.hub.go(to: .bin)
        #expect(rig.model.title(of: .moveToBin) == BrowserCommand.moveToBin.title)
    }

    // MARK: The commands act on the item

    @Test(arguments: [
        (BrowserCommand.moveToFeed, ItemAction.setTier(.feed)), (.archive, .archive),
    ])
    func anItemCommandActsOnTheWindowsItemAlone(command: BrowserCommand, action: ItemAction) async throws {
        let (rig, _) = try window([.make("a"), .make("b")])
        rig.hub.show(item: "b")
        rig.model.perform(command)
        try await reach { !rig.backend.applied.isEmpty }
        #expect(rig.backend.applied.first?.0 == action)
        #expect(rig.backend.applied.first?.1 == ["a"])
    }

    @Test func restoreActsOnABinnedItem() async throws {
        let (rig, _) = try window([.make("a", state: .trashed)])
        rig.model.perform(.restore)
        try await reach { !rig.backend.applied.isEmpty }
        #expect(rig.backend.applied.first?.0 == .restore)
        #expect(rig.backend.applied.first?.1 == ["a"])
    }

    @Test func addTagOpensTheSheetForTheItem() throws {
        let (rig, _) = try window()
        rig.model.perform(.addTag)
        #expect(rig.model.sheets.tagSheet?.ids == ["a"])
    }

    @Test func changeTypeOpensItsSheetForTheItem() throws {
        let (rig, _) = try window()
        rig.model.perform(.changeType)
        #expect(rig.model.sheets.changeTypeTarget?.itemID == "a")
    }

    @Test func showPropertiesTogglesTheWindowsPanel() throws {
        let (rig, _) = try window()
        rig.model.perform(.toggleInfo)
        #expect(rig.model.sheets.infoPanelShown)
        rig.model.perform(.toggleInfo)
        #expect(!rig.model.sheets.infoPanelShown)
    }

    @Test func closeClosesTheWindow() throws {
        let (rig, calls) = try window()
        rig.model.perform(.closeItem)
        #expect(calls.closed == 1)
        #expect(rig.hub.openItemID == nil)
    }

    // MARK: Move to Bin

    @Test func moveToBinMovesTheItemAndClosesTheWindowOnceItIsInTheBin() async throws {
        let (rig, calls) = try window()
        rig.model.perform(.moveToBin)
        try await reach { calls.closed == 1 }
        #expect(rig.backend.deleted.map(\.named) == [["a"]])
        #expect(rig.backend.purgePlanned.isEmpty, "A window's item is never deleted for good from here.")
    }

    @Test func aRefusedMoveToBinLeavesTheWindowOpenAndSaysWhy() async throws {
        let (rig, calls) = try window()
        rig.backend.failing = ["a"]
        rig.model.perform(.moveToBin)
        try await reach { rig.model.notice != nil }
        #expect(calls.closed == 0)
        #expect(rig.model.notice?.kind == .problem)
        #expect(rig.model.notice?.text == "No.")
    }

    @Test func theMoveToBinTheWindowsPageOffersAsksTheSameWay() async throws {
        let (rig, calls) = try window()
        let moveToBin = try #require(rig.model.itemActions(for: "a").moveToBin)
        moveToBin()
        try await reach { calls.closed == 1 }
        #expect(rig.backend.deleted.map(\.named) == [["a"]])
    }

    // MARK: Saving before the Bin

    /// What a registered text field did, in order with the backend's calls.
    @MainActor final class FieldLog {
        var flushedAfterDeletes: [Int] = []
    }

    private func registerField(
        in rig: Rig, log: FieldLog, outcome: FlushOutcome = .kept
    ) {
        let backend = rig.backend
        _ = rig.model.services.unsavedText.register("Text in “Item a”") {
            log.flushedAfterDeletes.append(backend.deleted.count + backend.applied.count)
            return outcome
        }
    }

    @Test func theWindowSavesItsTextBeforeTheItemGoesToTheBin() async throws {
        let (rig, calls) = try window()
        let log = FieldLog()
        registerField(in: rig, log: log)
        rig.model.perform(.moveToBin)
        try await reach { calls.closed == 1 }
        #expect(log.flushedAfterDeletes == [0], "The save came before the Bin's call.")
        #expect(rig.backend.deleted.map(\.named) == [["a"]])
    }

    @Test func theWindowSavesItsTextBeforeTheBinWhenTheQuestionIsAnswered() async throws {
        let (rig, calls) = try window()
        rig.backend.takenWithDelete = [.init(id: "b", type: "core.note")]
        let log = FieldLog()
        registerField(in: rig, log: log)
        rig.model.perform(.moveToBin)
        try await reach { rig.model.deletes.confirmation != nil }
        #expect(log.flushedAfterDeletes.isEmpty, "Nothing is saved while the question stands.")
        let question = try #require(rig.model.deletes.confirmation)
        await rig.model.deletes.confirm(question)
        #expect(log.flushedAfterDeletes == [0])
        #expect(calls.closed == 1)
    }

    @Test func textThatCannotBeKeptStopsTheBinAndKeepsTheWindowOpen() async throws {
        let (rig, calls) = try window()
        let log = FieldLog()
        registerField(in: rig, log: log, outcome: .failed(reason: "The disk is full."))
        rig.model.perform(.moveToBin)
        try await reach { rig.model.notice != nil }
        #expect(rig.backend.deleted.isEmpty)
        #expect(rig.backend.applied.isEmpty)
        #expect(calls.closed == 0)
        #expect(rig.model.notice?.kind == .problem)
        #expect(rig.model.notice?.text.contains("The disk is full.") == true)
        #expect(!rig.model.deletes.isDeleting)
    }

    @Test func aDeleteStoppedByTextThatCannotBeKeptFailsEachItemAndSaysSoOnce() async throws {
        let (rig, calls) = try window()
        let log = FieldLog()
        registerField(in: rig, log: log, outcome: .failed(reason: "The disk is full."))
        let result = await rig.model.deletes.delete(
            DeletePreview(named: ["a"], taken: [], takenIsWhole: true, othersCount: 0))
        #expect(result.failures.map(\.id) == ["a"], "A caller never reads an unsaved stop as a delete that worked.")
        #expect(result.failures.first?.reason == "The disk is full.")
        #expect(rig.backend.deleted.isEmpty)
        #expect(calls.closed == 0)
        #expect(rig.model.notice?.text.contains("The disk is full.") == true)
    }

    // MARK: Saying how an action went

    @Test(arguments: [ItemAction.restore, .setTier(.feed), .setTier(.library), .archive, .unarchive])
    func aRefusedActionIsSaidInTheMainWindowsWords(action: ItemAction) async throws {
        let (rig, _) = try window()
        rig.backend.failing = ["a"]
        let actions = rig.model.itemActions(for: "a")
        switch action {
        case .restore: actions.restore()
        case .setTier(let tier): actions.setTier(tier)
        case .archive: actions.setArchived(true)
        default: actions.setArchived(false)
        }
        try await reach { rig.model.notice != nil }
        #expect(rig.model.notice?.kind == .problem)
        #expect(rig.model.notice?.text == ShellWords.failure("No.", count: 1, of: 1))
    }

    @Test func anActionThatWorkedIsSaid() async throws {
        let (rig, _) = try window()
        rig.model.itemActions(for: "a").setTier(.feed)
        try await reach { rig.model.notice != nil }
        #expect(rig.model.notice?.kind == .info)
        #expect(rig.model.notice?.text == ShellWords.done(.setTier(.feed), count: 1))
        #expect(ShellWords.done(.setTier(.feed), count: 1) == "Moved to the Feed.")
    }

    @Test func anItemAlreadyInTheTierIsSaidSo() async throws {
        let (rig, _) = try window()
        rig.backend.alreadyThere = ["a"]
        rig.model.itemActions(for: "a").setTier(.feed)
        try await reach { rig.model.notice != nil }
        #expect(rig.model.notice?.kind == .info)
        #expect(rig.model.notice?.text == "This item is already in the Feed.")
    }

    @Test func aWindowWhoseItemWasAlreadyInTheBinStaysOpenAndSaysSo() throws {
        let (rig, calls) = try window()
        rig.model.report(BatchResult(unchanged: ["a"]), of: .moveToBin, on: ["a"])
        #expect(rig.model.notice?.text == "This item is already in the Bin.")
        #expect(rig.model.notice?.undo == nil)
        #expect(calls.closed == 0, "Nothing moved, so there is no change for the window to close on.")
        #expect(rig.hub.noticeRequest == nil)
    }

    @Test func aFavouriteThatWasRefusedIsSaidAsWell() async throws {
        let (rig, _) = try window()
        rig.backend.failing = ["a"]
        let changed = await rig.model.itemActions(for: "a").setFavourite(true)
        #expect(!changed)
        #expect(rig.model.notice?.text == ShellWords.failure("No.", count: 1, of: 1))
    }

    @Test func theWindowsPageCannotOpenItsOwnItemInAWindowButCanOpenAnother() throws {
        let (rig, _) = try window()
        let actions = rig.model.itemActions(for: "a")
        #expect(actions.openInWindow == nil)
        #expect(actions.openItem != nil)
    }

    // MARK: Opening a related item

    @Test func aRelatedItemOpensInAWindowOfItsOwnWhereTheSettingSaysSo() throws {
        let (rig, calls) = try window([.make("a"), .make("b")])
        rig.preferences.itemOpening = .ownWindow
        let open = try #require(rig.model.itemActions(for: "a").openItem)
        open("b")
        #expect(rig.model.pendingWindow == ItemWindowValue(instanceID: rig.backend.instanceID, itemID: "b"))
        #expect(rig.hub.openRequest == nil)
        #expect(calls.forwarded == 0)
    }

    @Test(arguments: [ItemOpening.besideList, .fullPane])
    func aRelatedItemOpensInABrowserWindowWhereTheSettingSaysSo(setting: ItemOpening) throws {
        let (rig, calls) = try window([.make("a"), .make("b")])
        rig.preferences.itemOpening = setting
        let open = try #require(rig.model.itemActions(for: "a").openItem)
        open("b")
        #expect(rig.hub.openRequest == .init(itemID: "b", opening: setting))
        #expect(calls.forwarded == 1)
        #expect(rig.model.pendingWindow == nil)
        #expect(rig.hub.openItemID == nil, "The window never moves the browsers' navigation itself.")

        let browser = browser(of: rig)
        browser.sync()
        #expect(rig.hub.openItemID == "b")
        #expect(browser.isItemBesideList == (setting == .besideList))
    }

    @Test func theWindowsOwnItemOpensNowhere() throws {
        let (rig, calls) = try window()
        let open = try #require(rig.model.itemActions(for: "a").openItem)
        for setting in [ItemOpening.ownWindow, .besideList, .fullPane] {
            rig.preferences.itemOpening = setting
            open("a")
        }
        #expect(rig.model.pendingWindow == nil)
        #expect(rig.hub.openRequest == nil)
        #expect(calls.forwarded == 0)
    }

    @Test(arguments: [
        (ItemOpening.besideList, ItemOpening.besideList), (.fullPane, .fullPane), (.ownWindow, .fullPane),
    ])
    func theOpenControlOfANoticeOpensTheItemAsANewItemOpens(setting: ItemOpening, shown: ItemOpening) throws {
        let (rig, calls) = try window([.make("a"), .make("b")])
        rig.preferences.itemOpening = setting
        rig.model.showNotice("Added.", opens: "b")
        rig.model.openFromNotice("b")
        #expect(rig.model.notice == nil)
        #expect(rig.hub.openRequest == .init(itemID: "b", opening: shown))
        #expect(calls.forwarded == 1)
        #expect(rig.model.pendingWindow == nil)
    }

    // MARK: Handing over

    @Test(arguments: [
        BrowserCommand.newItem, .quickAdd, .addFiles, .searchItems, .searchCommands, .goHome, .goAllItems,
        .goLibrary, .goFeed, .goBin,
    ])
    func anAppWideCommandBringsABrowserWindowForwardAndWaitsThereForIt(command: BrowserCommand) throws {
        let (rig, calls) = try window()
        rig.model.perform(command)
        #expect(calls.forwarded == 1)
        #expect(rig.hub.commandRequest == command)
        #expect(rig.model.quickAddHost.quickAdd == nil)
        #expect(rig.model.sheets.newItem == nil)
        #expect(!rig.model.paletteHost.palette.isShown)
    }

    /// A browser window of the same Marfa, which shares the window's navigation hub.
    private func browser(of rig: Rig) -> ShellModel {
        ShellModel(marfa: rig.marfa)
    }

    @Test func theBinNoticeOfAClosedWindowShowsInABrowserWindowWithItsUndo() async throws {
        let (rig, calls) = try window()
        rig.model.perform(.moveToBin)
        try await reach { calls.closed == 1 }
        #expect(rig.model.notice == nil, "The window that closed shows nothing.")
        let browser = browser(of: rig)
        browser.takeHandedRequests()
        #expect(browser.notice?.text == ShellWords.done(.moveToBin, count: 1))
        #expect(browser.notice?.undo?.action == .restore)
        #expect(browser.notice?.undo?.ids == ["a"])
        #expect(rig.hub.noticeRequest == nil)
        #expect(browser.undoManager.undoActionName == DesignWords.moveToBin.string, "Command-Z there undoes it too.")
    }

    @Test func aBinNoticeNoBrowserWindowTookIsNotShownLater() async throws {
        let (rig, calls) = try window()
        rig.model.perform(.moveToBin)
        try await reach { calls.closed == 1 }
        let browser = browser(of: rig)
        let later = Date().addingTimeInterval(HandedNotice.lifetime + 1)
        #expect(rig.hub.takeNoticeRequest(now: later) == nil)
        browser.takeHandedRequests()
        #expect(browser.notice == nil)
    }

    @Test func aBrowserWindowRunsWhatTheWindowHandedToIt() throws {
        let (rig, _) = try window()
        rig.model.perform(.newItem)
        let browser = browser(of: rig)
        browser.takeHandedRequests()
        #expect(browser.sheets.newItem != nil)
        #expect(rig.hub.commandRequest == nil)
    }

    @Test func aBrowserWindowRunsAHandedGoPlace() throws {
        let (rig, _) = try window()
        rig.model.perform(.goBin)
        browser(of: rig).takeHandedRequests()
        #expect(rig.hub.place == .bin)
    }

    @Test func aHandedSearchOpensThePaletteInTheBrowserWindow() throws {
        let (rig, _) = try window()
        rig.model.perform(.searchCommands)
        let browser = browser(of: rig)
        browser.takeHandedRequests()
        #expect(browser.paletteHost.palette.isShown)
        #expect(browser.paletteHost.palette.mode == .commands)
    }

    // MARK: A binned item

    @Test func theMoreMenuOfAnItemInTheBinOffersRestoreAndDeleteAndNothingThatChangesIt() throws {
        let (rig, _) = try window([.make("a", state: .trashed)])
        let binned = ItemRow.make("a", state: .trashed)
        let entries = ItemPageView.menuEntries(
            for: binned, actions: rig.model.itemActions(for: "a"), holdsFile: false, prints: false)
        #expect(entries.contains(.restore))
        #expect(entries.contains(.deleteForGood))
        #expect(entries.contains(.copyLink))
        for entry in [ItemPageView.MenuEntry.moveToBin, .archive, .unarchive, .moveToFeed, .moveToLibrary] {
            #expect(!entries.contains(entry))
        }

        let kept = ItemPageView.menuEntries(
            for: .make("a"), actions: rig.model.itemActions(for: "a"), holdsFile: false, prints: false)
        #expect(kept.contains(.moveToBin))
        #expect(!kept.contains(.restore) && !kept.contains(.deleteForGood))
    }

    @Test func aBinnedItemTheCopyHoldsCanOpenInAWindowOfItsOwn() throws {
        let rig = try Rig(world: [.make("a", state: .trashed)], place: .bin)
        rig.model.open("a")
        #expect(try #require(rig.model.page.watcher).heldVersion != nil)
        #expect(rig.model.isEnabled(.openInNewWindow))
        #expect(rig.model.itemActions(for: "a").openInWindow != nil)
    }

    @Test func deletingTheWindowsBinnedItemForGoodAsksNamingItAndClosesTheWindow() async throws {
        let (rig, calls) = try window([.make("a", state: .trashed)])
        await rig.model.deletes.preparePurge(["a"])
        let question = try #require(rig.model.deletes.confirmation)
        #expect(ShellWords.confirmTitle(question) == "Delete “Item a” permanently?")
        #expect(rig.backend.purgePlanned.last?.map(\.id) == ["a"])

        await rig.model.deletes.confirm(question)
        #expect(rig.backend.purged.last?.items.map(\.id) == ["a"])
        #expect(calls.closed == 1)
    }

    @Test func deletingTheWindowsBinnedItemForGoodSendsTheVersionTheCopyHolds() async throws {
        let (rig, _) = try window([.make("a", state: .trashed)])
        try #require(rig.source.itemListing("a")).versions["a"] = 7
        await rig.model.deletes.preparePurge(["a"])
        #expect(rig.backend.purgePlanned == [[.init(id: "a", version: 7)]])

        await rig.model.deletes.confirm(try #require(rig.model.deletes.confirmation))
        #expect(rig.backend.purged.map(\.items) == [[.init(id: "a", version: 7)]])
    }

    @Test func theWindowDeletesForGoodNothingButItsOwnItemInTheBin() async throws {
        let (active, activeCalls) = try window([.make("a")])
        active.model.deletes.requestPurge(["a"])
        await active.model.deletes.preparePurge(["a"])
        #expect(active.backend.purgePlanned.isEmpty)
        #expect(active.model.deletes.confirmation == nil)
        #expect(activeCalls.closed == 0)

        let (other, otherCalls) = try window([.make("a", state: .trashed), .make("b", state: .trashed)])
        await other.model.deletes.preparePurge(["b"])
        await other.model.deletes.preparePurge(["a", "b"])
        #expect(other.backend.purgePlanned == [[.init(id: "a", version: 1)]])
        #expect(other.model.deletes.confirmation?.ids == ["a"])
        #expect(other.backend.purged.isEmpty)
        #expect(otherCalls.closed == 0)
    }

    @Test func aDeleteForGoodTheMarfaRefusesKeepsTheWindowOpenWithWhy() async throws {
        let (checked, checkedCalls) = try window([.make("a", state: .trashed)])
        checked.backend.refusedOnPurgePlan = ["a": "The item changed."]
        await checked.model.deletes.preparePurge(["a"])
        #expect(checked.model.deletes.confirmation == nil)
        #expect(checked.backend.purged.isEmpty)
        #expect(checked.model.notice?.text == "The item changed.")
        #expect(checkedCalls.closed == 0)

        let (refused, refusedCalls) = try window([.make("a", state: .trashed)])
        refused.backend.failing = ["a"]
        await refused.model.deletes.preparePurge(["a"])
        await refused.model.deletes.confirm(try #require(refused.model.deletes.confirmation))
        #expect(refused.backend.purged.count == 1)
        #expect(refused.model.notice?.kind == .problem)
        #expect(refusedCalls.closed == 0)
    }

    @Test func aSecondDeleteForGoodWhileOneIsOutDoesNothing() async throws {
        let (rig, calls) = try window([.make("a", state: .trashed)])
        let (gate, open) = AsyncStream<Void>.makeStream()
        rig.backend.purgeGate = gate
        await rig.model.deletes.preparePurge(["a"])
        let question = try #require(rig.model.deletes.confirmation)
        let first = Task { await rig.model.deletes.confirm(question) }
        try await reach { !rig.backend.purged.isEmpty }

        rig.model.deletes.requestPurge(["a"])
        let second = Task { await rig.model.deletes.confirm(question) }
        #expect(
            !(await eventually(timeout: .milliseconds(100)) {
                rig.backend.purgePlanned.count > 1 || rig.backend.purged.count > 1
                    || rig.model.deletes.confirmation != nil
            }))
        #expect(rig.backend.purgePlanned.count == 1)
        #expect(rig.backend.purged.count == 1)
        #expect(rig.model.deletes.confirmation == nil)

        open.finish()
        await first.value
        await second.value
        #expect(calls.closed == 1)
    }
}
