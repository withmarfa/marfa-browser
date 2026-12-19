import BrowserCore
import BrowserDesign
import Foundation
import TestSupport
import Testing

import enum Marfa.ItemState
import struct Marfa.ListFilters
import struct Marfa.Sort
import enum Marfa.Tier

@testable import BrowserShell

@MainActor
struct LongListTests {
    @Test func aListOfFiftyThousandAsksOnlyForTheVisibleRowsAndAMargin() throws {
        let rig = try Rig()
        rig.source.longList = 50_000
        rig.model.sync()
        let listing = rig.source.made.last { $0.fixedCount == 50_000 }
        #expect(listing != nil)

        rig.model.page.rowsOnScreen(Set(0..<30))
        let asked = listing?.prefetched ?? []
        #expect(!asked.isEmpty)
        #expect(asked.allSatisfy { $0.count <= 30 + ListViewport.margin })
        #expect(asked.last == 0..<(30 + ListViewport.margin))
        #expect(listing?.rowReads.isEmpty == true)
    }

    @Test func scrollingFarDownMovesTheWindowAndStillAsksForAFewRows() throws {
        let rig = try Rig()
        rig.source.longList = 50_000
        rig.model.sync()
        let listing = rig.source.made.last { $0.fixedCount == 50_000 }
        rig.model.page.rowsOnScreen(Set(0..<30))
        rig.model.page.rowsOnScreen([])
        rig.model.page.rowsOnScreen(Set(40_000..<40_030))
        let last = listing?.prefetched.last
        #expect(last == (40_000 - ListViewport.margin)..<(40_030 + ListViewport.margin))
        #expect(listing?.prefetched.allSatisfy { $0.count < 200 } == true)
    }

    @Test func goingBackOnAFiftyThousandRowListKeepsThePlaceAndAsksForNoRowsBeyondTheWindow() throws {
        let rig = try Rig()
        rig.source.longList = 50_000
        rig.model.sync()
        let listing = try #require(rig.source.made.last { $0.fixedCount == 50_000 })
        rig.model.page.restoredListSpot()
        rig.model.page.rowsOnScreen(Set(40_000..<40_030))
        rig.model.page.click(40_012, command: false, shift: false)
        rig.model.openRow(at: 40_012)
        let window = (40_000 - ListViewport.margin)..<(40_030 + ListViewport.margin)

        rig.model.back()
        let reads = listing.idReads
        let spot = rig.model.page.listSpotToRestore()

        #expect(spot?.index == 40_012, "The opened row is where the list returns to.")
        #expect(spot?.atTop == false)
        #expect(listing.idReads - reads <= 2, "The item is found where it was, with no search.")
        #expect(listing.rowReads.isEmpty, "No row is read to find the place.")
        #expect(
            listing.prefetched.allSatisfy { $0.lowerBound >= window.lowerBound && $0.upperBound <= window.upperBound })
    }

    @Test func aPlaceLeftAndEnteredAgainIsPutBackToItsTopRow() throws {
        let rig = try Rig()
        rig.source.longList = 50_000
        rig.model.sync()
        rig.model.page.restoredListSpot()
        rig.model.page.rowsOnScreen(Set(30_000..<30_030))
        rig.model.go(to: .library)
        rig.model.go(to: .allItems)

        let spot = rig.model.page.listSpotToRestore()
        #expect(spot?.index == 30_000)
        #expect(spot?.atTop == true)
        #expect(rig.model.page.isRestoringListSpot, "The first rows drawn do not replace the place.")
    }

    @Test func theSameWindowIsNotAskedForTwice() throws {
        let rig = try Rig()
        rig.source.longList = 1_000
        rig.model.sync()
        let listing = rig.source.made.last { $0.fixedCount == 1_000 }
        rig.model.page.rowsOnScreen([5])
        rig.model.page.rowsOnScreen([5])
        #expect(listing?.prefetched.count == 1)
    }

    @Test func theRowsOnScreenAreAskedForAgainEachTimeTheListingReads() async throws {
        let rig = try Rig()
        rig.source.longList = 1_000
        rig.model.sync()
        let listing = try #require(rig.source.made.last { $0.fixedCount == 1_000 })
        rig.model.page.rowsOnScreen([5])
        let keeping = Task { await rig.model.page.keepScreenRead() }
        defer { keeping.cancel() }
        let window = try #require(listing.prefetched.last)
        #expect(await eventually { listing.prefetched.count == 2 }, "Starting asks for the screen once.")

        listing.isLoading = true
        await Task.yield()
        listing.isLoading = false
        #expect(await eventually { listing.prefetched.count == 3 }, "A read's end asks for the same rows again.")
        #expect(listing.prefetched.last == window)

        listing.fixedCount = 1_200
        #expect(await eventually { listing.prefetched.count == 4 }, "A new count asks again.")

        for _ in 0..<20 { await Task.yield() }
        #expect(listing.prefetched.count == 4, "Asking for rows already held changes nothing, so nothing asks again.")
    }

    @Test func nothingIsAskedWhileTheListingReads() async throws {
        let rig = try Rig()
        rig.source.longList = 1_000
        rig.model.sync()
        let listing = try #require(rig.source.made.last { $0.fixedCount == 1_000 })
        listing.isLoading = true
        rig.model.page.rowsOnScreen([5])
        let keeping = Task { await rig.model.page.keepScreenRead() }
        defer { keeping.cancel() }
        listing.fixedCount = 900
        for _ in 0..<20 { await Task.yield() }
        #expect(listing.prefetched.count == 1)
        listing.isLoading = false
        #expect(await eventually { listing.prefetched.count == 2 })
    }
}

@MainActor
struct SelectionUnderChangeTests {
    @Test func theSelectionFollowsItemIDsWhenRowsAreInsertedAndRemoved() throws {
        let rows = (0..<20).map { ItemRow.make("r\($0)") }
        let rig = try Rig(world: rows)
        rig.model.sync()
        let listing = try #require(rig.model.page.listing as? FakeListing)
        rig.model.page.click(5, command: false, shift: false)
        rig.model.page.click(7, command: true, shift: false)
        #expect(rig.model.page.selection.ids == ["r5", "r7"])

        listing.rows.insert(contentsOf: [.make("new1"), .make("new2")], at: 0)
        listing.rows.removeAll { $0.id == "r2" }
        #expect(rig.model.page.selection.ids == ["r5", "r7"])
        #expect(rig.model.targets == ["r5", "r7"])

        rig.model.page.click(10, command: false, shift: true)
        let expected = Set(listing.rows[listing.rows.firstIndex { $0.id == "r7" }!...10].map(\.id))
        #expect(rig.model.page.selection.ids == expected)
    }

    @Test func anActionNamesTheSelectedIDsNotTheirPositions() async throws {
        let rows = (0..<5).map { ItemRow.make("r\($0)") }
        let rig = try Rig(world: rows)
        rig.model.sync()
        let listing = try #require(rig.source.made.last { $0.query.sort != nil })
        rig.model.page.click(3, command: false, shift: false)
        listing.rows.insert(.make("top"), at: 0)
        rig.model.perform(.archive)
        try await reach { rig.backend.applied.count == 1 }
        #expect(rig.backend.applied.first?.0 == .archive)
        #expect(rig.backend.applied.first?.1 == ["r3"])
    }

    @Test func changingThePlaceClearsTheSelection() throws {
        let rig = try Rig(world: (0..<3).map { .make("r\($0)") })
        rig.model.sync()
        rig.model.page.click(1, command: false, shift: false)
        rig.model.go(to: .library)
        #expect(rig.model.page.selection.isEmpty)
    }

    @Test func aFailureOnOneItemKeepsTheOthersDoneAndSaysSo() async throws {
        let rig = try Rig(world: (0..<3).map { .make("r\($0)") })
        rig.backend.failing = ["r1"]
        rig.model.sync()
        rig.model.page.selectAll()
        await rig.model.apply(.archive, to: ["r0", "r1", "r2"])
        #expect(rig.model.notice?.kind == .problem)
        #expect(rig.model.notice?.text.contains("1 of 3") == true)
        #expect(rig.model.page.selection.ids == ["r1"])
    }

    @Test func aSuccessfulArchiveOffersToUndoIt() async throws {
        let rig = try Rig(world: [.make("a")])
        rig.model.sync()
        await rig.model.apply(.archive, to: ["a"])
        #expect(rig.model.notice?.undo?.action == .unarchive)
        if let undo = rig.model.notice?.undo { await rig.model.undo(undo) }
        #expect(rig.backend.applied.last?.0 == .unarchive)
    }
}

@MainActor
struct OpenItemTests {
    @Test func anItemDeletedElsewhereIsSaidSoAndTheListMovesOn() throws {
        let rows = [ItemRow.make("a"), .make("b")]
        let rig = try Rig(world: rows)
        rig.preferences.itemOpening = .besideList
        rig.model.sync()
        rig.model.open("a")
        #expect(rig.model.isItemBesideList)
        let watcher = try #require(rig.model.page.watcher)
        #expect(watcher.status == .present(rows[0]))

        let itemListing = try #require(rig.source.itemListing("a"))
        itemListing.rows = []
        #expect(watcher.status == .missing)

        let listing = try #require(rig.source.made.last { $0.query.sort != nil })
        listing.rows.removeAll { $0.id == "a" }
        #expect(listing.count == 1)
        #expect(rig.model.navigation.openItemID == "a")

        rig.model.closeItem()
        #expect(rig.model.page.watcher == nil)
        #expect(rig.model.navigation.openItemID == nil)
    }

    @Test func anItemMovedToTheBinIsShownAsInTheBin() throws {
        var row = ItemRow.make("a")
        let rig = try Rig(world: [row])
        rig.model.sync()
        rig.model.open("a")
        let watcher = try #require(rig.model.page.watcher)
        row.state = .trashed
        try #require(rig.source.itemListing("a")).rows = [row]
        #expect(watcher.status == .inBin(row))
    }

    @Test func theOpenItemStaysShownWhileItsRowIsReadAgain() throws {
        let row = ItemRow.make("a")
        let rig = try Rig(world: [row])
        rig.model.sync()
        rig.model.open("a")
        let watcher = try #require(rig.model.page.watcher)
        let listing = try #require(rig.source.itemListing("a"))
        #expect(watcher.status == .present(row))

        listing.rowsAreRead = false
        #expect(watcher.status == .present(row))

        listing.rows = []
        listing.isLoading = true
        #expect(watcher.status == .present(row))

        var renamed = row
        renamed.title = "Renamed"
        listing.rows = [renamed]
        listing.rowsAreRead = true
        listing.isLoading = false
        #expect(watcher.status == .present(renamed))
        #expect(rig.model.page.watcher === watcher)
    }

    @Test func anItemInTheBinStaysShownAsInTheBinWhileItsRowIsReadAgain() throws {
        let row = ItemRow.make("a", state: .trashed)
        let rig = try Rig(world: [row])
        rig.model.sync()
        rig.model.open("a")
        let watcher = try #require(rig.model.page.watcher)
        #expect(watcher.status == .inBin(row))
        try #require(rig.source.itemListing("a")).rowsAreRead = false
        #expect(watcher.status == .inBin(row))
    }

    @Test func anItemThatIsGoneAfterTheReadIsSaidToBeGone() throws {
        let rig = try Rig(world: [.make("a")])
        rig.model.sync()
        rig.model.open("a")
        let watcher = try #require(rig.model.page.watcher)
        let listing = try #require(rig.source.itemListing("a"))
        _ = watcher.status
        listing.rows = []
        listing.isLoading = true
        listing.completeness = .partial
        #expect(watcher.status != .missing)
        listing.isLoading = false
        #expect(watcher.status == .missing)
    }

    @Test func anItemThatHasNotArrivedYetIsLoadingNotMissing() throws {
        let rig = try Rig(world: [])
        rig.model.sync()
        rig.model.open("late")
        let listing = try #require(rig.source.itemListing("late"))
        listing.completeness = .partial
        #expect(try #require(rig.model.page.watcher).status == .loading)
        listing.completeness = .complete
        #expect(try #require(rig.model.page.watcher).status == .missing)
    }

    @Test func theSettingDecidesWhereAnItemOpens() throws {
        let rig = try Rig(world: [.make("a")])
        rig.model.sync()
        rig.model.open("a")
        #expect(rig.model.itemFillsPage)
        rig.model.closeItem()
        rig.preferences.itemOpening = .besideList
        rig.model.open("a")
        #expect(rig.model.isItemBesideList)
        #expect(!rig.model.itemFillsPage)
    }

    @Test func anOpenRequestFromAnotherPackageOpensTheItem() throws {
        let rig = try Rig(world: [.make("a")], place: .home)
        rig.model.sync()
        rig.hub.open("a")
        rig.model.sync()
        #expect(rig.hub.openItemID == "a")
        #expect(rig.model.page.watcher?.itemID == "a")
        #expect(rig.hub.openRequest == nil)
    }

    @Test func aRequestToOpenInItsOwnWindowAsksForAWindowAndLeavesTheHistoryAlone() throws {
        let rig = try Rig(world: [.make("a")])
        rig.model.sync()
        rig.hub.open("a", as: .ownWindow)
        rig.model.sync()
        #expect(rig.model.pendingWindow == ItemWindowValue(instanceID: "instance-a", itemID: "a"))
        #expect(rig.hub.openItemID == nil)
        #expect(!rig.hub.canGoBack)
    }
}

@MainActor
struct HistoryTests {
    @Test func backAndForwardWalkPlacesItemsAndStopAtWindows() throws {
        let rig = try Rig(world: [.make("a")], place: .home)
        rig.model.sync()
        rig.model.go(to: .library)
        rig.model.open("a")
        rig.model.open("a", as: .ownWindow)
        rig.model.go(to: .feed)
        #expect(rig.model.place == .feed)

        rig.model.back()
        #expect(rig.model.place == .library)
        #expect(rig.model.navigation.openItemID == "a")
        #expect(rig.model.page.watcher?.itemID == "a")

        rig.model.back()
        #expect(rig.model.place == .library)
        #expect(rig.model.navigation.openItemID == nil)
        #expect(rig.model.page.watcher == nil)

        rig.model.back()
        #expect(rig.model.place == .home)
        #expect(!rig.model.navigation.canGoBack)

        rig.model.forward()
        rig.model.forward()
        #expect(rig.model.navigation.openItemID == "a")
        rig.model.forward()
        #expect(rig.model.place == .feed)
        #expect(!rig.model.navigation.canGoForward)
    }

    @Test func goingBackToAListKeepsItsNarrowing() throws {
        let rig = try Rig(place: .library)
        rig.model.sync()
        var narrowing = rig.model.page.narrowing
        narrowing.choose(type: "core.note")
        rig.model.page.setNarrowing(narrowing)
        rig.model.go(to: .feed)
        #expect(rig.model.page.narrowing.types.isEmpty)
        rig.model.back()
        #expect(rig.model.page.narrowing.types == ["core.note"])
    }

    @Test func theListIsOneListingWhoseQueryChangesWithThePlace() throws {
        let rig = try Rig(place: .library)
        rig.model.sync()
        let first = rig.model.page.listing
        rig.model.go(to: .feed)
        #expect(rig.model.page.listing === first)
        #expect(rig.model.page.listing?.query.filters.tier == .feed)
        rig.model.go(to: .home)
        #expect(rig.model.page.listing == nil)
    }
}

@MainActor
struct HomeAndFavouritesTests {
    @Test func homeReadsOnlyTheFirstFavourites() throws {
        let rig = try Rig(place: .home)
        rig.source.longList = nil
        rig.model.sync()
        let favourites = try #require(rig.marfa.favourites as? FakeListing)
        favourites.fixedCount = 5_000
        #expect(rig.model.page.homeFavouriteCount == PartSize.homeFavourites)
        favourites.fixedCount = 3
        #expect(rig.model.page.homeFavouriteCount == 3)
    }

    @Test func aMenuAsksWhetherOneItemIsAFavouriteWithoutReadingTheFavourites() throws {
        let world = [ItemRow.make("a"), ItemRow.make("b")]
        let rig = try Rig(world: world)
        rig.source.tagged = [ItemDetail.favouriteTag: ["a"]]
        rig.model.sync()
        let favourites = try #require(rig.marfa.favourites as? FakeListing)
        favourites.completeness = .partial
        favourites.rows = []

        #expect(rig.marfa.isFavourite("a"))
        #expect(!rig.marfa.isFavourite("b"))
        #expect(favourites.rowReads.isEmpty)
        let asked = rig.source.made.filter { $0.query.filters.filter == "id eq \"a\"" }
        #expect(asked.count == 1)
        #expect(asked.first?.query.filters.tags == [ItemDetail.favouriteTag])
    }

    @Test func theAnswerFollowsATagChange() throws {
        let rig = try Rig(world: [.make("a")])
        rig.model.sync()
        #expect(!rig.marfa.isFavourite("a"))
        let probe = try #require(rig.source.made.last { $0.query.filters.filter == "id eq \"a\"" })
        probe.rows = [.make("a")]
        #expect(rig.marfa.isFavourite("a"))
    }

    @Test func theDisplayChoiceIsKeptPerInstance() throws {
        let defaults = try ScratchDefaults.make("display")
        let first = try Rig(instance: "one", defaults: defaults)
        first.model.page.display = .gallery
        #expect(try Rig(instance: "one", defaults: defaults).model.page.display == .gallery)
        #expect(try Rig(instance: "two", defaults: defaults).model.page.display == .list)
    }
}

@MainActor
struct StatesTests {
    @Test func anEmptyCompleteMarfaIsEmptyButAFillingOneIsNot() throws {
        let rig = try Rig()
        #expect(rig.marfa.isEmptyMarfa)
        rig.source.made.first?.completeness = .partial
        #expect(!rig.marfa.isEmptyMarfa)
    }

    @Test func theLinkStateFollowsTheCopy() throws {
        let rig = try Rig(world: [.make("a")])
        rig.source.made.first?.connection = .connecting
        #expect(rig.marfa.link == .connecting)
        #expect(!rig.marfa.link.canAskServer)
        #expect(LinkState(.following).canAskServer)
        #expect(LinkState(.local).canAskServer)
        #expect(LinkState(.stopped(.canceled(message: "test"))) == .stopped)
    }

    @Test func deletingForGoodNeedsTheServerAndAsksFirst() async throws {
        let rig = try Rig(world: [ItemRow.make("a", state: .trashed)], place: .bin)
        rig.model.sync()
        rig.model.page.click(0, command: false, shift: false)
        #expect(rig.model.isEnabled(.moveToBin))
        await rig.model.deletes.preparePurge(["a"])
        let asked = try #require(rig.model.deletes.confirmation)
        #expect(asked.kind == .purge)
        #expect(asked.purge?.items == [.init(id: "a", version: 1)])
        #expect(rig.backend.purged.isEmpty)
        #expect(rig.backend.applied.isEmpty)

        await rig.model.deletes.confirm(asked)
        #expect(rig.backend.purged == [asked.purge])
        #expect(rig.model.notice?.kind == .info)
        #expect(rig.model.page.selection.isEmpty)

        rig.source.made.first?.connection = .offline(.canceled(message: "test"))
        #expect(!rig.model.isEnabled(.moveToBin))
        #expect(!rig.model.isEnabled(.emptyBin))
    }

    @Test func theDeleteCommandMovesAnItemWithNothingElseToTheBinWithoutAsking() async throws {
        let rig = try Rig(world: [.make("a")])
        rig.model.sync()
        rig.model.page.click(0, command: false, shift: false)
        rig.model.perform(.moveToBin)
        try await reach { rig.model.notice?.undo?.action == .restore }
        #expect(rig.model.deletes.confirmation == nil)
        #expect(rig.backend.deleted.first?.named == ["a"])
    }

    @Test func theWindowTitleFollowsTheTypeTab() async throws {
        let rig = try Rig()
        rig.backend.typeList = [TypeEntry(id: "core.task", label: "Task", plural: "Tasks")]
        await rig.marfa.catalog.read()
        #expect(WindowTitle.text(for: rig.model) == "All Items")
        var narrowing = rig.model.page.narrowing
        narrowing.choose(type: "core.task")
        rig.model.page.setNarrowing(narrowing)
        #expect(WindowTitle.text(for: rig.model) == "Tasks")
    }

    @Test func theWindowTitleIsTheCollectionsNameThenTheOpenItemsTitle() async throws {
        let rig = try Rig(
            world: [.make("c1", title: "Lisbon"), .make("a", title: "Book the flights")], place: .collection("c1"))
        rig.model.sync()
        try await reach { WindowTitle.text(for: rig.model) == "Lisbon" }
        rig.hub.show(item: "a")
        rig.model.sync()
        try await reach { WindowTitle.text(for: rig.model) == "Book the flights" }
        #expect(WindowTitle.place(for: rig.model) == "Lisbon", "The page's own title stays the collection's name.")
        rig.hub.show(item: nil)
        rig.model.sync()
        #expect(WindowTitle.text(for: rig.model) == "Lisbon")
    }

    @Test func twoTypesOfOneNameAreToldApartWhereBothCanAppearAndSortedByThatName() {
        let names = TypeNames([
            TypeEntry(id: "core.task", label: "Task", plural: "Tasks"),
            TypeEntry(id: "common.ticket", label: "Ticket", plural: "Tickets"),
            TypeEntry(id: "common.ticket.task", label: "Task", plural: "Tasks", parent: "common.ticket"),
            TypeEntry(id: "rss.entry", label: "Entry", plural: "Entries"),
            TypeEntry(id: "core.note", label: "Note", plural: "Notes"),
        ])
        #expect(names.shownPlural("core.task") == "Tasks (Marfa)")
        #expect(names.shownPlural("common.ticket.task") == "Tasks (Tickets)")
        #expect(names.shownLabel("common.ticket.task") == "Task (Tickets)")
        #expect(names.shownPlural("core.note") == "Notes")
        #expect(names.label("common.ticket.task") == "Task", "A row still names the type by its own name.")

        let mixed = [
            TypeEntry(id: "core.task", label: "Task", plural: "Tasks"),
            TypeEntry(id: "rss.entry", label: "Entry", plural: "Entries"),
            TypeEntry(id: "common.ticket.task", label: "Task", plural: "Tasks"),
            TypeEntry(id: "core.note", label: "Note", plural: "Notes"),
        ]
        #expect(
            names.byShownPlural(mixed).map(\.id) == ["rss.entry", "core.note", "core.task", "common.ticket.task"])

        let same = TypeNames([
            TypeEntry(id: "acme.one.task", label: "Task", plural: "Tasks"),
            TypeEntry(id: "acme.two.task", label: "Task", plural: "Tasks"),
        ])
        #expect(same.shownPlural("acme.one.task") == "Tasks (acme.one.task)")
    }

    @Test func quickLookNeedsOneItemWithAFile() async throws {
        let rig = try Rig(world: [.make("a")])
        rig.model.sync()
        rig.model.page.click(0, command: false, shift: false)
        await rig.model.quickLook("a")
        #expect(!rig.model.quickLook.isShown)
        #expect(rig.model.notice?.kind == .info)

        rig.backend.fileURL = URL(filePath: "/tmp/a.txt")
        await rig.model.quickLook("a")
        #expect(rig.model.quickLook.preview?.url == URL(filePath: "/tmp/a.txt"))
    }

    @Test func aTagIsAddedToTheTargetsOnly() async throws {
        let rig = try Rig(world: [.make("a"), .make("b")])
        rig.model.sync()
        rig.model.page.click(1, command: false, shift: false)
        rig.model.perform(.addTag)
        let picker = await rig.model.sheets.tagPickerModel(for: try #require(rig.model.sheets.tagSheet))
        picker.query = "  later "
        await picker.returnKey {}
        #expect(rig.backend.applied.last?.0 == .addTag("later"))
        #expect(rig.backend.applied.last?.1 == ["b"])
    }
}

@MainActor
struct StartPlaceTests {
    @Test func aNewWindowOpensOnTheStartingChoice() async throws {
        let rig = try Rig(place: .home)
        rig.preferences.startingPlace = .items
        await rig.model.openStartPlace()
        #expect(rig.hub.place == .allItems)
    }

    @Test func theStartPlaceLeavesNothingToGoBackTo() async throws {
        let rig = try Rig(place: .home)
        rig.preferences.startingPlace = .items
        await rig.model.openStartPlace()
        #expect(!rig.hub.canGoBack)
    }

    @Test func homeLeavesTheWindowWhereItIs() async throws {
        let rig = try Rig(place: .home)
        await rig.model.openStartPlace()
        #expect(rig.hub.place == .home)
        #expect(!rig.hub.canGoBack)
    }

    @Test func whereYouLeftOffOpensOnTheLastPlaceShown() async throws {
        let rig = try Rig(place: .home)
        rig.preferences.startingPlace = .whereYouLeftOff
        rig.preferences.setLastPlace(.type("core.note"), in: "instance-a")
        rig.marfa.start()
        await rig.model.openStartPlace()
        #expect(rig.hub.place == .type("core.note"))
    }

    @Test func whereYouLeftOffWithNothingStoredOpensOnHome() async throws {
        let rig = try Rig(place: .home)
        rig.preferences.startingPlace = .whereYouLeftOff
        await rig.model.openStartPlace()
        #expect(rig.hub.place == .home)
    }

    @Test func whereYouLeftOffKeepsAPlaceForEachMarfa() async throws {
        let defaults = try ScratchDefaults.make("shell-tests")
        let first = try Rig(place: .home, instance: "instance-a", defaults: defaults)
        first.preferences.startingPlace = .whereYouLeftOff
        first.hub.go(to: .tag("trips"))
        first.model.rememberPlace()
        let second = try Rig(place: .home, instance: "instance-b", defaults: defaults)
        await second.model.openStartPlace()
        #expect(second.hub.place == .home)
    }

    @Test func aPlaceTheMarfaLacksOpensOnHome() async throws {
        for lost in [Place.tag("gone"), .type("custom.gone"), .view("gone")] {
            let rig = try Rig(place: .home)
            rig.preferences.startingPlace = .whereYouLeftOff
            rig.preferences.setLastPlace(lost, in: "instance-a")
            rig.marfa.start()
            await rig.model.openStartPlace()
            #expect(rig.hub.place == .home)
            #expect(rig.preferences.lastPlace(in: "instance-a") == lost)
        }
    }

    @Test func aPageOfYourMarfaThatIsNotBuiltOpensOnHome() async throws {
        let rig = try Rig(place: .home)
        rig.preferences.startingPlace = .whereYouLeftOff
        rig.preferences.setLastPlace(.yourMarfa(.overview), in: "instance-a")
        await rig.model.openStartPlace()
        #expect(rig.hub.place == .home)
    }

    @Test func aPageOfYourMarfaThatIsBuiltIsOpened() async throws {
        let thisMac = YourMarfaSection.thisMac
        let place = YourMarfaPlace(
            thisMac, title: "This Mac", group: .howItRuns, symbol: "desktopcomputer")
        let rig = try Rig(place: .home, panes: PaneProviders(yourMarfaPlaces: [place]))
        rig.preferences.startingPlace = .whereYouLeftOff
        rig.preferences.setLastPlace(.yourMarfa(thisMac), in: "instance-a")
        await rig.model.openStartPlace()
        #expect(rig.hub.place == .yourMarfa(thisMac))
    }

    @Test func aTagTheMarfaHasIsOpened() async throws {
        let rig = try Rig(place: .home)
        rig.backend.tagList = [TagUse(name: "trips")]
        rig.preferences.startingPlace = .whereYouLeftOff
        rig.preferences.setLastPlace(.tag("trips"), in: "instance-a")
        rig.marfa.start()
        await rig.model.openStartPlace()
        #expect(rig.hub.place == .tag("trips"))
    }

    @Test func aWindowThatOpensAfterTheBrowserHasMovedShowsWhereItIs() async throws {
        let rig = try Rig(place: .home)
        rig.preferences.startingPlace = .items
        rig.hub.go(to: .bin)
        await rig.model.openStartPlace()
        #expect(rig.hub.place == .bin)
    }

    @Test func aLinkWaitingAtLaunchIsLeftAlone() async throws {
        let rig = try Rig(place: .home)
        rig.preferences.startingPlace = .items
        rig.hub.open("a")
        await rig.model.openStartPlace()
        #expect(rig.hub.place == .home)
        #expect(rig.hub.openRequest?.itemID == "a")
    }

    @Test func thePlaceShownIsKept() throws {
        let rig = try Rig(place: .home)
        rig.hub.go(to: .feed)
        rig.model.rememberPlace()
        #expect(rig.preferences.lastPlace(in: "instance-a") == .feed)
    }
}
