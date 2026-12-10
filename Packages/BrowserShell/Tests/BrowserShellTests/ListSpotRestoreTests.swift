import BrowserCore
import Foundation
import Testing

@testable import BrowserShell

@MainActor
struct ListSpotRestoreTests {
    @Test func aPlaceIsPutBackOnceItsListingHasRowsAndTheRowsDrawnBeforeDoNotReplaceIt() async throws {
        let rig = try Rig()
        rig.model.sync()
        let listing = try #require(rig.source.made.last)
        listing.isLoading = true
        rig.model.page.listSpots[.allItems] = ListSpot(itemID: "r40", index: 40, isOpened: false)
        rig.model.page.isRestoringListSpot = true

        let target = Task { await rig.model.page.listSpotToPutBack() }
        for _ in 0..<5 { await Task.yield() }
        rig.model.page.rowsOnScreen([0])
        #expect(rig.model.page.listSpots[.allItems]?.itemID == "r40", "Rows drawn before the restore leave the place.")

        listing.rows = (0..<100).map { ItemRow.make("r\($0)") }
        listing.isLoading = false
        #expect(await target.value == ListScrollTarget(index: 40, atTop: true))
        #expect(rig.model.page.isRestoringListSpot, "The place is held until the view has scrolled.")
    }

    @Test func aPlaceNotLeftBeforeGoesToTheTopOnceItsListingHasRows() async throws {
        let rig = try Rig()
        rig.model.sync()
        let listing = try #require(rig.source.made.last)
        listing.isLoading = true
        let target = Task { await rig.model.page.listSpotToPutBack() }
        for _ in 0..<5 { await Task.yield() }
        listing.rows = (0..<10).map { ItemRow.make("r\($0)") }
        listing.isLoading = false
        #expect(await target.value == ListScrollTarget(index: 0, atTop: true))
    }

    @Test func aListingThatStopsLoadingEmptyIsNotWaitedForAnyLonger() async throws {
        let rig = try Rig()
        rig.model.sync()
        let listing = try #require(rig.source.made.last)
        listing.isLoading = true
        let target = Task { await rig.model.page.listSpotToPutBack() }
        for _ in 0..<5 { await Task.yield() }
        listing.isLoading = false
        #expect(await target.value == ListScrollTarget(index: 0, atTop: true))
    }
}
