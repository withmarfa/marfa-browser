import BrowserCore
import Foundation
import TestSupport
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
    /// Puts back a list left at `spot` that lists only its first 45 items so far.
    private func returning(to spot: ListSpot) throws -> (listing: FakeListing, target: Returned) {
        let rig = try Rig()
        rig.model.sync()
        let listing = try #require(rig.source.made.last)
        listing.listFirst(45)
        rig.model.page.listSpots[.allItems] = spot
        let target = Returned()
        Task {
            target.found = await rig.model.page.listSpotToPutBack()
            target.isDone = true
        }
        return (listing, target)
    }

    @MainActor private final class Returned {
        var found: ListScrollTarget?
        var isDone = false
    }

    @Test func aListThatShowsOnlyItsFirstRowsIsPutBackOnceItListsThePlaceItWasLeftAt() async throws {
        let (listing, target) = try returning(to: ListSpot(itemID: "id-2000", index: 2_000, isOpened: false))
        #expect(!(await eventually(timeout: .milliseconds(100)) { target.isDone }), "Row 2,000 is not listed yet.")
        listing.listAll(50_000)
        #expect(await eventually { target.isDone })
        #expect(target.found == ListScrollTarget(index: 2_000, atTop: true))
    }

    @Test func aListLeftAmongItsFirstRowsIsPutBackAtOnce() async throws {
        let (listing, target) = try returning(to: ListSpot(itemID: "id-30", index: 30, isOpened: true))
        #expect(await eventually { target.isDone })
        #expect(target.found == ListScrollTarget(index: 30, atTop: false))
        #expect(listing.isListingMore)
    }

    @Test func aReadThatEndsWithOnlyTheFirstRowsIsNotWaitedForAnyLonger() async throws {
        let (listing, target) = try returning(to: ListSpot(itemID: "id-2000", index: 2_000, isOpened: false))
        listing.isLoading = false
        #expect(await eventually { target.isDone })
        #expect(target.found == ListScrollTarget(index: 44, atTop: true))
    }
}
