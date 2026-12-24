import BrowserCore
import Foundation
import Testing

import enum Marfa.Completeness

@testable import BrowserShell

@MainActor
struct HomeCountsTests {
    private func rig() throws -> (Rig, FakeListing) {
        let rig = try Rig(world: [.make("a"), .make("b")], place: .home)
        rig.model.sync()
        return (rig, try #require(rig.marfa.overview as? FakeListing))
    }

    @Test func noCountShowsWhileTheFirstCatchUpFillsAndTheFooterSaysSo() throws {
        let (rig, overview) = try rig()
        overview.completeness = .partial
        let library = try #require(rig.model.page.homeLibrary as? FakeListing)

        for count in [1_995, 985, 1_300] {
            overview.fixedCount = count
            library.fixedCount = count / 2
            #expect(rig.model.page.homeCount(of: overview) == nil)
            #expect(rig.model.page.homeCount(of: library) == nil)
            #expect(rig.model.page.homeSummary == ShellWords.stillFilling.string)
        }
    }

    @Test func aListThatIsStillPartialKeepsEveryCountBackEvenWhenTheOverviewIsWhole() throws {
        let (rig, _) = try rig()
        let feed = try #require(rig.model.page.homeFeed as? FakeListing)
        feed.completeness = .partial

        #expect(rig.model.page.homeCount(of: feed) == nil)
        #expect(rig.model.page.homeSummary == ShellWords.stillFilling.string)
    }

    @Test func onceTheCatchUpIsWholeEveryCountShowsAsBefore() throws {
        let (rig, overview) = try rig()
        overview.completeness = .partial
        #expect(rig.model.page.homeCount(of: overview) == nil)

        overview.completeness = .complete

        #expect(rig.model.page.homeCount(of: overview) == 2)
        #expect(rig.model.page.homeSummary == ShellWords.itemCount(2))
    }

    @Test func aHomeWhoseListsShowOnlyTheirFirstRowsCountsNothingAndDoesNotSayTheMarfaIsCatchingUp() throws {
        let (rig, overview) = try rig()
        let library = try #require(rig.model.page.homeLibrary as? FakeListing)
        let allItems = try #require(rig.model.page.homeAllItems as? FakeListing)
        for listing in [overview, library, allItems] { listing.listFirst(45) }

        #expect(rig.model.page.homeCount(of: library) == nil)
        #expect(rig.model.page.homeSummary == nil)
        #expect(SyncStatus(model: rig.model) == nil)

        for listing in [overview, library, allItems] { listing.listAll(50_000) }
        #expect(rig.model.page.homeCount(of: library) == 50_000)
        #expect(rig.model.page.homeSummary == ShellWords.itemCount(50_000))
    }

    @Test func aListWhoseReadFailedDoesNotSayTheMarfaIsCatchingUp() throws {
        let (rig, overview) = try rig()
        overview.listFirst(45)
        overview.error = CocoaError(.fileReadUnknown)
        overview.isLoading = false

        #expect(rig.model.page.homeCount(of: overview) == nil)
        #expect(rig.model.page.homeSummary == nil)
        #expect(SyncStatus(model: rig.model) == nil)
    }

    /// A list of a filling copy reads its items again as more come, so it is loading too.
    @Test func theFooterSaysTheMarfaIsCatchingUpWhileTheFirstCatchUpRunsEvenAsAListReadsAgain() throws {
        let changes = RenderChanges(catchUp: CatchUp(have: 2_000, expected: 50_000))
        let rig = try Rig(world: [.make("a")], place: .home, changes: changes)
        rig.model.sync()
        try #require(rig.marfa.overview as? FakeListing).listFirst(45)

        #expect(rig.model.page.homeSummary == ShellWords.stillFilling.string)
        #expect(SyncStatus(model: rig.model) == .catchingUp)
    }

    @Test func aListReadAPageAtATimeShowsNoCountUntilItsLastPage() throws {
        let (rig, _) = try rig()
        let library = try #require(rig.model.page.homeLibrary as? FakeListing)
        library.hasMore = true
        #expect(rig.model.page.homeCount(of: library) == nil)
    }

    @Test func theFooterCountsWhatAllItemsListsWithoutTheAttachedItems() throws {
        let rig = try Rig(world: [.make("a"), .make("b"), .make("c")], place: .home)
        rig.source.parts = ["c"]
        rig.model.sync()

        #expect(rig.marfa.overview.count == 3)
        #expect(rig.model.page.homeCount(of: rig.model.page.homeAllItems) == 2)
        #expect(rig.model.page.homeSummary == ShellWords.itemCount(2))
    }
}
