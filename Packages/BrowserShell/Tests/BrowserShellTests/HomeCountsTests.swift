import BrowserCore
import Testing

import enum Marfa.Completeness

@testable import BrowserShell

@MainActor
struct HomeCountsTests {
    private func rig() throws -> (Rig, FakeListing) {
        let rig = Rig(world: [.make("a"), .make("b")], place: .home)
        rig.model.sync()
        return (rig, try #require(rig.model.overview as? FakeListing))
    }

    @Test func noCountShowsWhileTheFirstCatchUpFillsAndTheFooterSaysSo() throws {
        let (rig, overview) = try rig()
        overview.completeness = .partial
        let library = try #require(rig.model.homeLibrary as? FakeListing)

        for count in [1_995, 985, 1_300] {
            overview.fixedCount = count
            library.fixedCount = count / 2
            #expect(rig.model.homeCount(of: overview) == nil)
            #expect(rig.model.homeCount(of: library) == nil)
            #expect(rig.model.homeSummary == Words.stillFilling)
        }
    }

    @Test func aListThatIsStillPartialKeepsEveryCountBackEvenWhenTheOverviewIsWhole() throws {
        let (rig, _) = try rig()
        let feed = try #require(rig.model.homeFeed as? FakeListing)
        feed.completeness = .partial

        #expect(rig.model.homeCount(of: feed) == nil)
        #expect(rig.model.homeSummary == Words.stillFilling)
    }

    @Test func onceTheCatchUpIsWholeEveryCountShowsAsBefore() throws {
        let (rig, overview) = try rig()
        overview.completeness = .partial
        #expect(rig.model.homeCount(of: overview) == nil)

        overview.completeness = .complete

        #expect(rig.model.homeCount(of: overview) == 2)
        #expect(rig.model.homeSummary == Words.itemCount(2))
    }
}
