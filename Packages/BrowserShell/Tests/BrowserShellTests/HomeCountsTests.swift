import BrowserCore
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

    @Test func theFooterCountsWhatAllItemsListsWithoutTheAttachedItems() throws {
        let rig = try Rig(world: [.make("a"), .make("b"), .make("c")], place: .home)
        rig.source.parts = ["c"]
        rig.model.sync()

        #expect(rig.marfa.overview.count == 3)
        #expect(rig.model.page.homeCount(of: rig.model.page.homeAllItems) == 2)
        #expect(rig.model.page.homeSummary == ShellWords.itemCount(2))
    }
}
