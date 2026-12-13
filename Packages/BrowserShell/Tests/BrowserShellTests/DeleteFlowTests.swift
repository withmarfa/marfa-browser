import BrowserCore
import Foundation
import Marfa
import TestSupport
import Testing

@testable import BrowserShell

/// A window as a ``DeleteFlow`` sees it, which records what the flow asks of it.
@MainActor
private final class RecordingWindow {
    var bin: FakeListing?
    var canAskServer = true
    /// Why the items may not go to the Bin, as text that cannot be saved gives it.
    var unsaved: String?
    var reports: [(result: BatchResult, action: ItemAction, ids: [String])] = []
    var purged: [[String]] = []
    var emptied: [[String]] = []
    var told: [ShellNotice] = []
    var collectionsLeft: [String] = []
    /// The window's model, which a test lets go to make the window gone.
    weak var owner: AnyObject?
    private let model = NSObject()

    init() { owner = model }

    var window: DeleteFlow.Window {
        DeleteFlow.Window(
            owner: { [unowned self] in owner },
            binListing: { [unowned self] in bin },
            openItem: { nil },
            canAskServer: { [unowned self] in canAskServer },
            unsavedBeforeBinning: { [unowned self] _ in unsaved },
            report: { [unowned self] in reports.append(($0, $1, $2)) },
            purged: { [unowned self] in
                purged.append($0)
                return false
            },
            emptiedBin: { [unowned self] in emptied.append($0) },
            tell: { [unowned self] in told.append($0) },
            viewDeleted: { _ in },
            collectionGone: { [unowned self] in collectionsLeft.append($0) })
    }
}

@MainActor
struct DeleteFlowTests {
    private let backend = FakeBackend()
    private let recorded = RecordingWindow()
    private let clock = Date(timeIntervalSince1970: 1_000)
    private let unsaved = UnsavedText()

    private func flow() -> DeleteFlow {
        DeleteFlow(backend: backend, window: recorded.window, unsaved: unsaved, now: { clock })
    }

    private var aLongDelete: [String] { (0..<50).map { "i\($0)" } }

    // MARK: One delete at a time

    @Test func aSecondRequestWhileADeleteIsReadDoesNothing() async throws {
        let deletes = flow()
        let (gate, open) = AsyncStream<Void>.makeStream()
        backend.previewGate = gate
        backend.takenWithDelete = [.init(id: "c1", type: "core.note")]

        deletes.requestMoveToBin(["a"])
        try await reach { backend.previewed.count == 1 }
        #expect(deletes.isDeleting)
        deletes.requestMoveToBin(["a"])
        deletes.requestPurge(["a"])
        deletes.requestDeleteCollection("c", named: "Trip")
        deletes.requestEmptyBin()
        open.yield()
        try await reach { deletes.confirmation != nil }

        #expect(backend.previewed == [["a"]])
        #expect(backend.purgePlanned.isEmpty)
        #expect(deletes.confirmation?.kind == .moveToBin)
        #expect(!deletes.isDeleting)
    }

    @Test func aSecondRequestWhileTheQuestionIsUpDoesNothing() async throws {
        recorded.bin = FakeListing(rows: [.make("a", state: .trashed)])
        let deletes = flow()
        deletes.requestEmptyBin()
        let asked = try #require(deletes.confirmation)
        #expect(deletes.isAsking)

        deletes.requestMoveToBin(["b"])
        deletes.requestPurge(["a"])
        deletes.requestDeleteCollection("c", named: "Trip")
        deletes.requestEmptyBin()
        // A request that went on would show within this wait, which ends at once if it does.
        #expect(
            !(await eventually(timeout: .milliseconds(100)) {
                !backend.previewed.isEmpty || !backend.purgePlanned.isEmpty || deletes.confirmation?.id != asked.id
            }))

        #expect(deletes.confirmation?.id == asked.id)
        #expect(backend.previewed.isEmpty)
        #expect(backend.purgePlanned.isEmpty)
    }

    @Test func aQuestionOlderThanTheGraceDoesNotStopTheNextDelete() async throws {
        recorded.bin = FakeListing(rows: [.make("a", state: .trashed)])
        var now = clock
        let deletes = DeleteFlow(backend: backend, window: recorded.window, unsaved: unsaved, now: { now })
        deletes.requestEmptyBin()
        let stale = try #require(deletes.confirmation)

        now.addTimeInterval(DeleteFlow.questionGrace)
        #expect(!deletes.isAsking)
        deletes.requestMoveToBin(["b"])
        try await reach { !backend.deleted.isEmpty }
        #expect(deletes.confirmation?.id != stale.id)
        #expect(backend.deleted.map(\.named) == [["b"]])
    }

    @Test func eachAnswerThatDeletesHoldsTheNextOneOff() async throws {
        let deletes = flow()
        let (gate, open) = AsyncStream<Void>.makeStream()
        backend.purgeGate = gate
        let plan = PurgePlan(items: [.init(id: "a", version: 1)])
        let question = DeleteFlow.Confirmation(kind: .purge, ids: ["a"], purge: plan)
        let first = Task { await deletes.confirm(question) }
        try await reach { backend.purged.count == 1 }

        await deletes.confirm(question)
        await deletes.confirm(DeleteFlow.Confirmation(kind: .emptyBin, ids: ["a"], purge: plan))
        await deletes.confirm(
            DeleteFlow.Confirmation(
                kind: .moveToBin, ids: ["b"], preview: DeletePreview(named: ["b"])))
        #expect(backend.purged.count == 1)
        #expect(backend.deleted.isEmpty)
        open.finish()
        await first.value
        #expect(!deletes.isDeleting)
    }

    @Test func aSecondDeleteViewRequestWhileOneIsAskedOrRunningDoesNothing() async throws {
        recorded.bin = FakeListing(rows: [.make("a", state: .trashed)])
        let deletes = flow()
        deletes.requestEmptyBin()
        let asked = try #require(deletes.confirmation)
        deletes.requestDeleteView("v", named: "Trips")
        #expect(deletes.confirmation?.id == asked.id)

        let (gate, open) = AsyncStream<Void>.makeStream()
        backend.deleteViewGate = gate
        let question = DeleteFlow.Confirmation(kind: .deleteView, ids: ["v"], name: "Trips")
        let first = Task { await deletes.confirm(question) }
        try await reach { deletes.isDeleting }
        deletes.requestDeleteView("w", named: "Plans")
        await deletes.confirm(DeleteFlow.Confirmation(kind: .deleteView, ids: ["w"], name: "Plans"))
        await deletes.confirm(DeleteFlow.Confirmation(kind: .deleteCollection, ids: ["c"], name: "Trip"))
        #expect(deletes.confirmation == nil)
        #expect(backend.deletedViews.isEmpty)
        #expect(backend.deleted.isEmpty)
        open.finish()
        await first.value
        #expect(backend.deletedViews == ["v"])
        #expect(!deletes.isDeleting)
    }

    @Test func aCollectionDeleteConfirmedWhileADeleteRunsDoesNothing() async throws {
        let deletes = flow()
        let (gate, open) = AsyncStream<Void>.makeStream()
        backend.purgeGate = gate
        let plan = PurgePlan(items: [.init(id: "a", version: 1)])
        let first = Task { await deletes.confirm(DeleteFlow.Confirmation(kind: .purge, ids: ["a"], purge: plan)) }
        try await reach { backend.purged.count == 1 }

        await deletes.confirm(
            DeleteFlow.Confirmation(
                kind: .deleteCollection, ids: ["c"], preview: DeletePreview(named: ["c"]), name: "Trip"))
        #expect(backend.deleted.isEmpty)
        open.finish()
        await first.value
    }

    // MARK: Cancel

    @Test func cancelStopsTheReadAndNothingGoes() async throws {
        let deletes = flow()
        let (gate, open) = AsyncStream<Void>.makeStream()
        backend.groupGate = gate
        deletes.requestMoveToBin(aLongDelete)
        try await reach { deletes.deleteProgress?.stage == .reading }

        deletes.cancelDelete()
        open.yield()
        try await reach { !deletes.isDeleting }

        #expect(deletes.confirmation == nil)
        #expect(deletes.deleteProgress == nil)
        #expect(backend.deleted.isEmpty)
        #expect(recorded.reports.isEmpty)
        #expect(recorded.told.isEmpty)
    }

    @Test func cancelStopsTheMakeAndItsResultNamesWhatStayed() async throws {
        let deletes = flow()
        let preview = DeletePreview(named: aLongDelete)
        let (gate, open) = AsyncStream<Void>.makeStream()
        backend.groupGate = gate
        let making = Task { await deletes.deleteStoppably(preview) }
        try await reach { deletes.deleteProgress?.stage == .deleting }

        deletes.cancelDelete()
        open.yield()
        let result = await making.value

        #expect(result.failures.count == 30)
        #expect(recorded.reports.first?.result.failures.count == 30)
        #expect(deletes.deleteProgress == nil)
    }

    @Test func aShortDeleteThatWaitsForTheCopyShowsProgressAndCancelEndsTheWait() async throws {
        let deletes = flow()
        backend.waitsForCopy = true
        deletes.requestMoveToBin(["a"])
        try await reach { deletes.deleteProgress?.stage == .waiting }
        #expect(deletes.isDeleting)

        deletes.cancelDelete()
        try await reach { !deletes.isDeleting }

        #expect(deletes.deleteProgress == nil)
        #expect(recorded.reports.first?.result.failures.map(\.id) == ["a"])
    }

    @Test func aConfirmedDeleteThatWaitsForTheCopyShowsProgressAndCancelEndsTheWait() async throws {
        let deletes = flow()
        backend.waitsForCopy = true
        let preview = DeletePreview(named: ["a", "b"])
        let question = DeleteFlow.Confirmation(kind: .moveToBin, ids: ["a", "b"], preview: preview)
        let confirmed = Task { await deletes.confirm(question) }
        try await reach { deletes.deleteProgress?.stage == .waiting }

        deletes.cancelDelete()
        await confirmed.value

        #expect(deletes.deleteProgress == nil)
        #expect(!deletes.isDeleting)
        #expect(recorded.reports.first?.result.failures.count == 2)
    }

    // MARK: The question and the progress sheet

    @Test func aQuestionWaitsForTheProgressSheetToGo() async throws {
        let deletes = flow()
        let (gate, open) = AsyncStream<Void>.makeStream()
        backend.groupGate = gate
        deletes.requestMoveToBin(aLongDelete)
        try await reach { deletes.deleteProgress != nil }
        deletes.progressSheetAppeared()
        open.yield()
        try await reach { !deletes.isDeleting }

        #expect(deletes.deleteProgress == nil)
        #expect(deletes.confirmation == nil)
        deletes.progressSheetDismissed()
        #expect(deletes.confirmation?.kind == .moveToBin)
    }

    // MARK: A quit

    /// A quit as the app decides one, which records what its Quit Anyway question shows and answers Don't Quit.
    private func quit(asking shown: @escaping @MainActor (FlushReport) -> Void) -> QuitDecision {
        QuitDecision(
            text: unsaved, flush: { [unsaved] in await unsaved.flushAll(reportShown: true) },
            signOutIsRunning: { false },
            work: QuitDecision.Work(isUnderWay: { false }, askToStop: { true }, stop: {}),
            askQuitAnyway: {
                shown($0)
                return false
            })
    }

    @Test(arguments: [false, true])
    func aQuitWaitsForTheDeleteAndStopsWithWhyWhenItFails(fails: Bool) async throws {
        let deletes = flow()
        if fails { backend.failing = ["i3"] }
        let (gate, open) = AsyncStream<Void>.makeStream()
        backend.groupGate = gate
        let preview = DeletePreview(named: aLongDelete)
        let deleting = Task {
            await deletes.confirm(DeleteFlow.Confirmation(kind: .moveToBin, ids: aLongDelete, preview: preview))
        }
        try await reach { deletes.deleteProgress?.stage == .deleting }

        var shown: [FlushReport] = []
        let quit = quit { shown.append($0) }
        #expect(quit.unstartedQuit() == .later)
        var quits: Bool?
        let deciding = Task { quits = await quit.decide() }
        // A quit that did not wait would answer within this wait, which ends at once if it does.
        #expect(!(await eventually(timeout: .milliseconds(100)) { quits != nil }))
        open.yield()
        await deleting.value
        await deciding.value

        #expect(quits == !fails)
        let why = FlushReport.Failure(
            name: "Moving items to the Bin", reason: "1 of 50 items could not be changed. No.")
        #expect(shown == (fails ? [FlushReport(unfinished: [why])] : []))
        #expect(!unsaved.hasWork)
    }

    // MARK: Saving before the Bin

    @Test func textThatCannotBeSavedStopsTheDeleteWithAFailureForEachItem() async {
        recorded.unsaved = "The disk is full."
        let deletes = flow()
        let result = await deletes.delete(DeletePreview(named: ["a", "b"]))
        #expect(result.failures.map(\.id) == ["a", "b"])
        #expect(result.failures.allSatisfy { $0.reason == "The disk is full." })
        #expect(backend.deleted.isEmpty)
        #expect(recorded.reports.isEmpty)
    }

    @Test func aMoveToTheBinNoPreviewReadSavesFirstToo() async {
        recorded.unsaved = "The disk is full."
        let deletes = flow()
        await deletes.confirm(DeleteFlow.Confirmation(kind: .moveToBin, ids: ["a"]))
        #expect(backend.applied.isEmpty)
        #expect(recorded.reports.isEmpty)
    }

    @Test func aWindowThatHasGoneSendsNothingToTheBin() async throws {
        let rig = try Rig(world: [.make("a")])
        var model: ShellModel? = ShellModel(marfa: rig.marfa)
        let deletes = model?.deletes
        weak let window = model
        model = nil
        #expect(window == nil)

        await deletes?.confirm(DeleteFlow.Confirmation(kind: .moveToBin, ids: ["a"]))
        await deletes?.confirm(
            DeleteFlow.Confirmation(kind: .moveToBin, ids: ["a"], preview: DeletePreview(named: ["a"])))
        let result = await deletes?.delete(DeletePreview(named: ["a", "b"]))

        #expect(rig.backend.applied.isEmpty)
        #expect(rig.backend.deleted.isEmpty)
        #expect(result?.failures.map(\.id) == ["a", "b"])
    }

    // MARK: Collections

    @Test func aCollectionsPageClosesOnlyFromItsOwnResult() async throws {
        let deletes = flow()
        let preview = DeletePreview(named: ["c1"])
        let (gate, open) = AsyncStream<Void>.makeStream()
        backend.groupGate = gate
        let deleting = Task { await deletes.deleteCollection("c1", as: preview) }
        try await reach { !backend.deleted.isEmpty }
        recorded.told.append(ShellNotice(text: "Something else went wrong.", kind: .problem))
        open.finish()
        await deleting.value
        #expect(recorded.collectionsLeft == ["c1"])

        backend.failing = ["c2"]
        await deletes.deleteCollection("c2", as: DeletePreview(named: ["c2"]))
        #expect(recorded.collectionsLeft == ["c1"])
        await deletes.deleteCollection("c2", as: nil)
        #expect(recorded.collectionsLeft == ["c1"])
        #expect(recorded.reports.last?.ids == ["c2"])
    }

    // MARK: Emptying the Bin

    @Test func emptyingTheBinNamesOnlyTheRowsReadAtTheirVersionsAndSaysWhenMoreStay() async throws {
        let bin = FakeListing(rows: [.make("x", state: .trashed), .make("y", state: .trashed)])
        bin.versions = ["x": 4]
        bin.hasMore = true
        recorded.bin = bin
        let deletes = flow()

        deletes.requestEmptyBin()
        let asked = try #require(deletes.confirmation)
        #expect(asked.kind == .emptyBin)
        #expect(asked.ids == ["x", "y"])
        #expect(asked.purge?.items == [.init(id: "x", version: 4), .init(id: "y", version: 1)])
        #expect(asked.binHasMore)

        await deletes.confirm(asked)
        #expect(backend.purged.map(\.items) == [[.init(id: "x", version: 4), .init(id: "y", version: 1)]])
        #expect(recorded.emptied == [["x", "y"]])
        #expect(recorded.told.last?.text == ShellWords.purged(count: 2))
    }

    @Test func emptyingTheBinWithNothingReadAsksNothing() {
        let deletes = flow()
        deletes.requestEmptyBin()
        recorded.bin = FakeListing()
        deletes.requestEmptyBin()
        #expect(deletes.confirmation == nil)
    }

    // MARK: The window

    @Test func aWindowsModelGoesWithItsWindowWhenNoDeleteRuns() throws {
        let rig = try Rig(world: [.make("a")])
        var model: ShellModel? = ShellModel(marfa: rig.marfa)
        weak let window = model
        model?.deletes.requestEmptyBin()
        model = nil
        #expect(window == nil)
    }

    @Test func aDeleteUnderWayKeepsTheWindowsModelUntilItEnds() async throws {
        var model: NSObject? = NSObject()
        weak let held = model
        recorded.owner = model
        let deletes = flow()
        let (gate, open) = AsyncStream<Void>.makeStream()
        backend.purgeGate = gate
        let plan = PurgePlan(items: [.init(id: "a", version: 1)])
        let purging = Task { await deletes.confirm(DeleteFlow.Confirmation(kind: .purge, ids: ["a"], purge: plan)) }
        try await reach { !backend.purged.isEmpty }

        model = nil
        #expect(held != nil, "The window closed while the purge was out, and what it says still reaches its model.")
        open.finish()
        await purging.value
        #expect(held == nil)
        #expect(recorded.purged == [["a"]])
    }
}
