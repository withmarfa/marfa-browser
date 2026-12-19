import BrowserCore
import Foundation
import Marfa
import Observation
import TestSupport
import Testing

@testable import BrowserShell

@MainActor
struct MarfaModelTests {
    private let note = TypeEntry(id: "core.note", label: "Note", plural: "Notes")
    private let task = TypeEntry(id: "core.task", label: "Task", plural: "Tasks")

    /// Starts the model and waits for the first read of the catalog.
    private func started(_ rig: Rig) async {
        rig.marfa.start()
        await rig.marfa.catalog.firstRead()
    }

    // MARK: One model for every window

    @Test func windowsOfOneMarfaShareOneModelAndMakeNoListingOfItsOwn() throws {
        let first = try Rig(world: [.make("a")])
        let made = first.source.made.count
        let second = Rig(sharing: first)
        let third = Rig(sharing: first)
        #expect(first.source.made.count == made)
        #expect(second.marfa === first.marfa)
        #expect(third.marfa === first.marfa)
        #expect(second.model !== first.model)
    }

    @Test func windowsOfOneMarfaShareOneOverviewListing() throws {
        let first = try Rig(world: [.make("a")])
        let second = Rig(sharing: first)
        let overview = ObjectIdentifier(first.marfa.overview)
        #expect(overview == ObjectIdentifier(second.marfa.overview))
    }

    @Test func aMarfaOfOnlyAttachedItemsIsNotEmptyThoughTheFeedListsNone() throws {
        let rig = try Rig(world: [.make("a")], parts: ["a"], place: .feed)
        rig.model.sync()
        #expect(rig.marfa.overview.query.filters.filter == nil)
        #expect(rig.marfa.overview.count == 1)
        #expect(!rig.marfa.isEmptyMarfa)
        #expect(rig.model.page.listing?.count == 0)
    }

    @Test func theMarfaMakesOneFavouritesListing() throws {
        let first = try Rig()
        #expect(first.marfa.favourites?.query.filters.tags == [ItemDetail.favouriteTag])
    }

    @Test func oneChangeIsOneTypeCountReadHoweverManyWindowsAreOpen() async throws {
        let first = try Rig(world: [.make("a")])
        let windows = [Rig(sharing: first), Rig(sharing: first), Rig(sharing: first)]
        first.marfa.start()
        defer { first.marfa.stop() }
        try await reach { !first.backend.typeCountsAsked.isEmpty }
        // A second read would come with the catalog's first, which is read once for every window.
        await first.marfa.catalog.firstRead()
        #expect(!(await eventually(timeout: .milliseconds(200)) { first.backend.typeCountsAsked.count > 1 }))
        #expect(first.backend.typeCountsAsked.count == 1)
        #expect(windows.allSatisfy { $0.marfa.typeCounts === first.marfa.typeCounts })
    }

    @Test func favouriteProbesAreSharedAndCappedAtTwentyAcrossWindows() throws {
        let first = try Rig()
        let second = Rig(sharing: first)
        let before = first.source.made.count
        for number in 0..<25 { _ = first.marfa.isFavourite("i\(number)") }
        let afterAsking = first.source.made.count
        #expect(afterAsking - before == 25)
        for number in 5..<25 { _ = second.marfa.isFavourite("i\(number)") }
        #expect(first.source.made.count == afterAsking, "The twenty kept are answered, not made again.")
        _ = second.marfa.isFavourite("i0")
        #expect(first.source.made.count == afterAsking + 1, "The oldest was let go at twenty.")
    }

    // MARK: The catalog follows the Marfa (#192)

    @Test func aTagAddedElsewhereReachesAWindowThatDidNotMakeIt() async throws {
        let first = try Rig()
        let second = Rig(sharing: first)
        await started(first)
        defer { first.marfa.stop() }
        first.backend.tagList = [TagUse(name: "later", count: 1)]
        first.backend.changeCatalog(.tags)
        try await reach { second.marfa.catalog.tags.count == 1 }
        second.model.openPalette(.commands)
        second.model.paletteHost.palette.type("later")
        #expect(second.model.paletteHost.entries.first == .place(.tag("later"), title: "later"))
    }

    @Test func aSavedViewMadeAndDeletedInOneWindowShowsAndGoesInTheOther() async throws {
        let first = try Rig()
        let second = Rig(sharing: first)
        await started(first)
        defer { first.marfa.stop() }
        first.backend.viewList = [NamedItem(id: "v1", title: "Reading")]
        first.backend.changeCatalog(.views)
        try await reach { second.marfa.catalog.savedViews.count == 1 }
        second.model.openPalette(.commands)
        second.model.paletteHost.palette.type("reading")
        #expect(second.model.paletteHost.entries.first == .place(.view("v1"), title: "Reading"))

        first.backend.viewList = []
        first.backend.changeCatalog(.views)
        try await reach { second.marfa.catalog.savedViews.isEmpty }
    }

    @Test func aTypeChangedElsewhereReachesTheNamesAndTheNewMenuOfEveryWindow() async throws {
        let first = try Rig()
        let second = Rig(sharing: first)
        first.backend.typeList = [note]
        await started(first)
        defer { first.marfa.stop() }
        #expect(second.marfa.catalog.types == [note])
        first.backend.typeList = [note, task]
        first.backend.changeCatalog(.types)
        try await reach { second.marfa.catalog.types.count == 2 }
        #expect(second.marfa.catalog.typeNames.label("core.task") == "Task")
        #expect(second.model.newMenu.all.map(\.id).contains("core.task"))
    }

    @Test func aRunOfChangesIsOneReadOfWhatTheyName() async throws {
        // The run ends when the test says, once the catalog holds all five changes.
        let gate = Gate()
        let rig = try Rig(catalogPause: { _ in await gate.wait() })
        await started(rig)
        defer { rig.marfa.stop() }
        #expect(rig.backend.tagReads == 1)
        for _ in 0..<5 { rig.backend.changeCatalog(.tags) }
        try await reach { rig.marfa.catalog.changesGathered == 5 && gate.arrivals >= 1 }
        gate.open()
        try await reach { rig.backend.tagReads >= 2 }
        #expect(gate.arrivals == 1, "The five changes are one run.")
        #expect(rig.backend.tagReads == 2)
        #expect(rig.backend.typeReads == 1, "Only the part named is read again.")
    }

    @Test func aReadThatFailsAfterAGoodOneKeepsTheGoodValues() async throws {
        let rig = try Rig()
        rig.backend.typeList = [note]
        rig.backend.tagList = [TagUse(name: "later", count: 2)]
        await started(rig)
        defer { rig.marfa.stop() }
        rig.backend.catalogFailure = CatalogRefused()
        rig.backend.typeList = []
        rig.backend.tagList = []
        rig.backend.changeCatalog(.all)
        try await reach { rig.backend.tagReads >= 2 }
        // The refused read would empty the catalog as it ends, which shows within this wait.
        #expect(
            !(await eventually(timeout: .milliseconds(100)) {
                rig.marfa.catalog.types != [note] || rig.marfa.catalog.tags != [TagUse(name: "later", count: 2)]
            }))
        #expect(rig.marfa.catalog.types == [note])
        #expect(rig.marfa.catalog.tags == [TagUse(name: "later", count: 2)])
    }

    @Test func theLinkComingBackOnlineReadsTheWholeCatalogAgain() async throws {
        let rig = try Rig()
        await started(rig)
        defer { rig.marfa.stop() }
        let overview = try #require(rig.marfa.overview as? FakeListing)
        overview.connection = .connecting
        #expect(!(await eventually(timeout: .milliseconds(100)) { rig.backend.typeReads > 1 }))
        #expect(rig.backend.typeReads == 1)
        overview.connection = .following
        try await reach { rig.backend.typeReads == 2 }
        #expect(rig.backend.viewReads == 2 && rig.backend.tagReads == 2)
    }

    @Test func aReadThatFinishesAfterANewerOneKeepsNothing() async throws {
        let rig = try Rig()
        let older = AsyncStream<Void>.makeStream()
        let newer = AsyncStream<Void>.makeStream()
        rig.backend.tagGates = [older.stream, newer.stream]
        rig.backend.tagList = [TagUse(name: "old", count: 1)]
        let first = Task { await rig.marfa.catalog.read(.tags) }
        try await reach { rig.backend.tagReads == 1 }
        rig.backend.tagList = [TagUse(name: "new", count: 1)]
        let second = Task { await rig.marfa.catalog.read(.tags) }
        try await reach { rig.backend.tagReads == 2 }
        newer.continuation.yield()
        await second.value
        #expect(rig.marfa.catalog.tags == [TagUse(name: "new", count: 1)])
        older.continuation.yield()
        await first.value
        #expect(
            rig.marfa.catalog.tags == [TagUse(name: "new", count: 1)], "The older read finished last and kept nothing.")
    }

    @Test func aNewerReadOfOnePartDoesNotDropWhatAnOlderReadOfAnotherPartFound() async throws {
        let rig = try Rig()
        let older = AsyncStream<Void>.makeStream()
        rig.backend.tagGates = [older.stream]
        rig.backend.typeList = [note]
        let first = Task { await rig.marfa.catalog.read(.all) }
        try await reach { rig.backend.tagReads == 1 }
        await rig.marfa.catalog.read(.views)
        older.continuation.yield()
        await first.value
        #expect(rig.marfa.catalog.types == [note])
        #expect(rig.marfa.catalog.hasRead)
    }

    @Test func typeNamesIsMadeOnlyWhenTheTypesChange() async throws {
        let rig = try Rig()
        rig.backend.typeList = [note]
        await rig.marfa.catalog.read()
        let changed = Changed()
        withObservationTracking {
            _ = rig.marfa.catalog.typeNames
        } onChange: {
            changed.fire()
        }
        await rig.marfa.catalog.read()
        #expect(!changed.fired, "Reading the same types again changes nothing a view reads.")
        rig.backend.typeList = [note, task]
        await rig.marfa.catalog.read()
        #expect(changed.fired)
    }

    @Test func theFirstReadIsDoneWhenAllThreePartsWereAskedWhetherOrNotTheyWorked() async throws {
        let rig = try Rig()
        rig.backend.catalogFailure = CatalogRefused()
        #expect(!rig.marfa.catalog.hasRead)
        await rig.marfa.catalog.read(.types)
        #expect(!rig.marfa.catalog.hasRead)
        await rig.marfa.catalog.read()
        #expect(rig.marfa.catalog.hasRead)
    }

    // MARK: Stopping

    @Test func afterStopAChangeReadsNothing() async throws {
        let rig = try Rig()
        await started(rig)
        rig.marfa.stop()
        let reads = (rig.backend.typeReads, rig.backend.viewReads, rig.backend.tagReads)
        rig.backend.tagList = [TagUse(name: "late", count: 1)]
        rig.backend.changeCatalog(.all)
        #expect(
            !(await eventually(timeout: .milliseconds(150)) {
                rig.backend.typeReads > reads.0 || rig.backend.viewReads > reads.1 || rig.backend.tagReads > reads.2
            }))
        #expect(rig.backend.typeReads == reads.0 && rig.backend.viewReads == reads.1 && rig.backend.tagReads == reads.2)
        #expect(rig.marfa.catalog.tags.isEmpty)
        rig.marfa.stop()
    }

    @Test func stoppingLetsAWaitForTheFirstReadGoAndDropsTheProbes() async throws {
        let rig = try Rig()
        _ = rig.marfa.isFavourite("a")
        rig.marfa.stop()
        await rig.marfa.catalog.firstRead()
        let made = rig.source.made.count
        #expect(!rig.marfa.isFavourite("a"))
        #expect(rig.source.made.count == made, "After stop no probe is made, so none is kept or left running.")
    }

    @Test func aCancelledWaitForTheFirstReadReturnsAtOnce() async throws {
        let rig = try Rig()
        let waiter = Task { await rig.marfa.catalog.firstRead() }
        try await reach { rig.marfa.catalog.waiters == 1 }
        waiter.cancel()
        await waiter.value
        #expect(!rig.marfa.catalog.hasRead, "Nothing was read, and the waiter still went.")
    }

    @Test func aWaitStartedAlreadyCancelledReturnsAtOnce() async throws {
        let rig = try Rig()
        let waiter = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            await rig.marfa.catalog.firstRead()
        }
        await waiter.value
        #expect(!rig.marfa.catalog.hasRead)
    }

    @Test func aModelStartedTwiceFollowsTheCatalogOnce() async throws {
        let rig = try Rig()
        rig.marfa.start()
        rig.marfa.start()
        defer { rig.marfa.stop() }
        await rig.marfa.catalog.firstRead()
        // A second follow would read everything again as it starts.
        #expect(!(await eventually(timeout: .milliseconds(100)) { rig.backend.typeReads > 1 }))
        #expect(rig.backend.typeReads == 1)
    }

    // MARK: One quiet way to set a favourite

    @Test func theNewMenuStartsFromTheSharedCatalog() async throws {
        let rig = try Rig()
        rig.backend.typeList = [note]
        await rig.marfa.catalog.read()
        let other = Rig(sharing: rig)
        #expect(other.model.newMenu.all.map(\.id).contains("core.note"))
    }

    @Test func aRowMenuFavouritesEveryTargetQuietlyAndSaysOnlyAFailure() async throws {
        let rig = try Rig(world: [.make("a"), .make("b")])
        #expect(await rig.model.setFavourite(true, of: ["a", "b"]))
        #expect(rig.backend.applied.first?.1 == ["a", "b"])
        #expect(rig.model.notice == nil)
        rig.backend.failing = ["b"]
        #expect(await rig.model.setFavourite(false, of: ["a", "b"]) == false)
        #expect(rig.model.notice?.text == ShellWords.failure("No.", count: 1, of: 2))
    }

    @Test func thePalettesFavouriteIsQuietLikeThePages() async throws {
        let rig = try Rig(world: [.make("a")])
        rig.model.paletteHost.perform(.favourite, on: .make("a"))
        try await reach { !rig.backend.applied.isEmpty }
        #expect(rig.backend.applied.first?.1 == ["a"])
        #expect(rig.model.notice == nil)
    }
}

struct CatalogRefused: Error {}

private final class Changed: @unchecked Sendable {
    private(set) var fired = false
    func fire() { fired = true }
}
