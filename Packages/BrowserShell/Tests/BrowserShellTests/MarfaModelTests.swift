import BrowserCore
import Foundation
import Marfa
import Observation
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

    @Test func windowsOfOneMarfaShareOneModelAndMakeNoListingOfItsOwn() {
        let first = Rig(world: [.make("a")])
        let made = first.source.made.count
        let second = Rig(sharing: first)
        let third = Rig(sharing: first)
        #expect(first.source.made.count == made)
        #expect(second.marfa === first.marfa)
        #expect(third.marfa === first.marfa)
        #expect(second.model !== first.model)
    }

    @Test func windowsOfOneMarfaShareOneOverviewListing() {
        let first = Rig(world: [.make("a")])
        let second = Rig(sharing: first)
        let overview = ObjectIdentifier(first.marfa.overview)
        #expect(overview == ObjectIdentifier(second.marfa.overview))
    }

    @Test func theMarfaMakesOneFavouritesListing() {
        let first = Rig()
        #expect(first.marfa.favourites?.query.filters.tags == [ItemDetail.favouriteTag])
    }

    @Test func oneChangeIsOneTypeCountReadHoweverManyWindowsAreOpen() async throws {
        let first = Rig(world: [.make("a")])
        let windows = [Rig(sharing: first), Rig(sharing: first), Rig(sharing: first)]
        first.marfa.start()
        defer { first.marfa.stop() }
        try await reach { !first.backend.typeCountsAsked.isEmpty }
        try await Task.sleep(for: .milliseconds(400))
        #expect(first.backend.typeCountsAsked.count == 1)
        #expect(windows.allSatisfy { $0.marfa.typeCounts === first.marfa.typeCounts })
    }

    @Test func favouriteProbesAreSharedAndCappedAtTwentyAcrossWindows() {
        let first = Rig()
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
        let first = Rig()
        let second = Rig(sharing: first)
        await started(first)
        defer { first.marfa.stop() }
        first.backend.tagList = [TagUse(name: "later", count: 1)]
        first.backend.changeCatalog(.tags)
        try await reach { second.marfa.catalog.tags.count == 1 }
        second.model.openPalette(.commands)
        second.model.palette.type("later")
        #expect(second.model.paletteEntries.first == .place(.tag("later"), title: "later"))
    }

    @Test func aSavedViewMadeAndDeletedInOneWindowShowsAndGoesInTheOther() async throws {
        let first = Rig()
        let second = Rig(sharing: first)
        await started(first)
        defer { first.marfa.stop() }
        first.backend.viewList = [NamedItem(id: "v1", title: "Reading")]
        first.backend.changeCatalog(.views)
        try await reach { second.marfa.catalog.savedViews.count == 1 }
        second.model.openPalette(.commands)
        second.model.palette.type("reading")
        #expect(second.model.paletteEntries.first == .place(.view("v1"), title: "Reading"))

        first.backend.viewList = []
        first.backend.changeCatalog(.views)
        try await reach { second.marfa.catalog.savedViews.isEmpty }
    }

    @Test func aTypeChangedElsewhereReachesTheNamesAndTheNewMenuOfEveryWindow() async throws {
        let first = Rig()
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
        let rig = Rig(catalogGather: .milliseconds(300))
        await started(rig)
        defer { rig.marfa.stop() }
        #expect(rig.backend.tagReads == 1)
        for _ in 0..<5 { rig.backend.changeCatalog(.tags) }
        try await reach { rig.backend.tagReads >= 2 }
        try await Task.sleep(for: .milliseconds(500))
        #expect(rig.backend.tagReads == 2)
        #expect(rig.backend.typeReads == 1, "Only the part named is read again.")
    }

    @Test func aReadThatFailsAfterAGoodOneKeepsTheGoodValues() async throws {
        let rig = Rig()
        rig.backend.typeList = [note]
        rig.backend.tagList = [TagUse(name: "later", count: 2)]
        await started(rig)
        defer { rig.marfa.stop() }
        rig.backend.catalogFailure = CatalogRefused()
        rig.backend.typeList = []
        rig.backend.tagList = []
        rig.backend.changeCatalog(.all)
        try await reach { rig.backend.tagReads >= 2 }
        try await Task.sleep(for: .milliseconds(100))
        #expect(rig.marfa.catalog.types == [note])
        #expect(rig.marfa.catalog.tags == [TagUse(name: "later", count: 2)])
    }

    @Test func theLinkComingBackOnlineReadsTheWholeCatalogAgain() async throws {
        let rig = Rig()
        await started(rig)
        defer { rig.marfa.stop() }
        let overview = try #require(rig.marfa.overview as? FakeListing)
        overview.connection = .connecting
        try await Task.sleep(for: .milliseconds(50))
        #expect(rig.backend.typeReads == 1)
        overview.connection = .following
        try await reach { rig.backend.typeReads == 2 }
        #expect(rig.backend.viewReads == 2 && rig.backend.tagReads == 2)
    }

    @Test func typeNamesIsMadeOnlyWhenTheTypesChange() async {
        let rig = Rig()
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

    @Test func theFirstReadIsDoneWhenAllThreePartsWereAskedWhetherOrNotTheyWorked() async {
        let rig = Rig()
        rig.backend.catalogFailure = CatalogRefused()
        #expect(!rig.marfa.catalog.hasRead)
        await rig.marfa.catalog.read(.types)
        #expect(!rig.marfa.catalog.hasRead)
        await rig.marfa.catalog.read()
        #expect(rig.marfa.catalog.hasRead)
    }

    // MARK: Stopping

    @Test func afterStopAChangeReadsNothing() async throws {
        let rig = Rig()
        await started(rig)
        rig.marfa.stop()
        let reads = (rig.backend.typeReads, rig.backend.viewReads, rig.backend.tagReads)
        rig.backend.tagList = [TagUse(name: "late", count: 1)]
        rig.backend.changeCatalog(.all)
        try await Task.sleep(for: .milliseconds(150))
        #expect(rig.backend.typeReads == reads.0 && rig.backend.viewReads == reads.1 && rig.backend.tagReads == reads.2)
        #expect(rig.marfa.catalog.tags.isEmpty)
        rig.marfa.stop()
    }

    @Test func stoppingLetsAWaitForTheFirstReadGoAndDropsTheProbes() async {
        let rig = Rig()
        _ = rig.marfa.isFavourite("a")
        let made = rig.source.made.count
        rig.marfa.stop()
        await rig.marfa.catalog.firstRead()
        _ = rig.marfa.isFavourite("a")
        #expect(rig.source.made.count == made + 1, "A probe is made again: the old ones were dropped.")
    }

    @Test func aModelStartedTwiceFollowsTheCatalogOnce() async throws {
        let rig = Rig()
        rig.marfa.start()
        rig.marfa.start()
        defer { rig.marfa.stop() }
        await rig.marfa.catalog.firstRead()
        try await Task.sleep(for: .milliseconds(50))
        #expect(rig.backend.typeReads == 1)
    }

    // MARK: One quiet way to set a favourite

    @Test func theNewMenuStartsFromTheSharedCatalog() async {
        let rig = Rig()
        rig.backend.typeList = [note]
        await rig.marfa.catalog.read()
        let other = Rig(sharing: rig)
        #expect(other.model.newMenu.all.map(\.id).contains("core.note"))
    }

    @Test func thePalettesFavouriteIsQuietLikeThePages() async throws {
        let rig = Rig(world: [.make("a")])
        rig.model.perform(.favourite, on: .make("a"))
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
