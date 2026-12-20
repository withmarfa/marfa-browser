import BrowserCore
import Foundation
import TestSupport
import Testing

import enum Marfa.ItemState

@testable import BrowserShell

/// The list of every collection, the collections nested in one, the ones opened lately, and one collection's page.
@MainActor
struct CollectionsTests {
    private static let type = BarPlace.collectionType

    private func collection(_ id: String, state: ItemState = .active) -> ItemRow {
        .make(id, type: Self.type, state: state)
    }

    /// Answers the reads of collections from `world`, where `parents` names each nested collection's parent.
    private func answering(_ world: [ItemRow], parents: [String: String]) -> (ItemQuery) -> [ItemRow]? {
        { query in
            let filters = query.filters
            let states = filters.states ?? [.active]
            let held = world.filter { states.contains($0.state) && (filters.types?.contains($0.type) ?? true) }
            guard let filter = filters.filter else { return held }
            if filter.hasPrefix("backref[parent-of] eq ") {
                return held.filter { parents[$0.id].map { filter.hasSuffix("\"\($0)\"") } ?? false }
            }
            if filter.hasPrefix("id in ") { return held.filter { filter.contains("\"\($0.id)\"") } }
            return nil
        }
    }

    // MARK: The list of every collection

    @Test func theCollectionsPageListsEveryCollectionWithNoEdgeFilter() throws {
        let query = try #require(PlaceQuery.query(for: .type(Self.type), narrowing: ListNarrowing()))
        #expect(query.filters.types == [Self.type])
        #expect(query.filters.filter == nil, "The copy answers the list a page at a time, as any type's list.")
    }

    @Test func aFilterThePersonSetsNarrowsTheCollections() throws {
        var narrowing = ListNarrowing()
        narrowing.conditions = [
            FilterCondition(field: .tag, value: "trip"), FilterCondition(field: .tag, value: "home"),
        ]
        narrowing.matchesAny = true
        let query = try #require(PlaceQuery.query(for: .type(Self.type), narrowing: narrowing))
        #expect(query.filters.filter == "(tags contains \"trip\" OR tags contains \"home\")")
    }

    @Test func anotherTypeListsEveryItemOfIt() throws {
        let query = try #require(PlaceQuery.query(for: .type("core.note"), narrowing: ListNarrowing()))
        #expect(query.filters.filter == nil)
    }

    @Test func theCollectionsListShowsEachOnesCountAndDateAndSelectsAsAnyList() throws {
        let world = ["c1", "c2", "c3"].map { collection($0) }
        let rig = try Rig(world: world, place: .type(Self.type))
        rig.model.sync()
        let listing = try #require(rig.model.page.listing)
        #expect(listing.count == 3, "The title counts every collection.")
        #expect(RowColumns(model: rig.model).shown == [.count, .time])

        rig.model.page.click(0, command: false, shift: false)
        #expect(rig.model.page.selection.contains("c1"))
        rig.model.page.moveSelection(.by(1), extending: true)
        #expect(rig.model.page.selection.count == 2)
        rig.model.page.selectAll()
        #expect(rig.model.page.selection.count == 3)
    }

    @Test func openingACollectionFromTheListGoesToItsPage() throws {
        let world = ["c1", "c2"].map { collection($0) }
        let rig = try Rig(world: world, place: .type(Self.type))
        rig.model.sync()
        rig.model.page.click(1, command: false, shift: false)
        rig.model.perform(.openItem)
        #expect(rig.model.place == .collection("c2"), "Return opens the page.")
        #expect(rig.model.navigation.openItemID == nil)

        rig.model.go(to: .type(Self.type))
        rig.model.openRow(at: 0)
        #expect(rig.model.place == .collection("c1"), "A double-click opens the page.")
    }

    @Test func openingAnItemFromAnotherListOpensTheItem() throws {
        let rig = try Rig(world: [.make("n1")], place: .allItems)
        rig.model.sync()
        rig.model.openRow(at: 0)
        #expect(rig.model.place == .allItems)
        #expect(rig.model.navigation.openItemID == "n1")
    }

    @Test func openingTheOpenItemOfTheCollectionsListKeepsItAnItem() throws {
        let rig = try Rig(world: [collection("c1"), .make("n1")], place: .type(Self.type))
        rig.model.sync()
        rig.model.open("n1")
        #expect(rig.model.page.selection.isEmpty)
        rig.model.perform(.openItem)
        #expect(rig.model.place == .type(Self.type), "A note opened from the palette is not a collection's page.")
        #expect(rig.model.navigation.openItemID == "n1")
    }

    // MARK: Opening a collection from anywhere

    /// What an item's own window did.
    @MainActor
    final class WindowCalls {
        var closed = 0
        var forwarded = 0
    }

    @Test func aCollectionOpenedFromAnyListGoesToItsPage() throws {
        let rig = try Rig(world: [.make("n1"), collection("c1")], place: .allItems)
        rig.model.sync()
        let index = try #require((0..<2).first { rig.model.page.id(at: $0) == "c1" })
        rig.model.openRow(at: index)
        #expect(rig.model.place == .collection("c1"), "A double-click opens the page.")
        #expect(rig.model.navigation.openItemID == nil)

        rig.model.go(to: .allItems)
        rig.model.page.click(index, command: false, shift: false)
        rig.model.perform(.openItem)
        #expect(rig.model.place == .collection("c1"), "Return opens the page.")
        #expect(rig.model.navigation.openItemID == nil)
    }

    @Test func aTypeBeneathCollectionOpensAsItsCollectionsPage() async throws {
        let rig = try Rig(world: [.make("f1", type: "apple.notes.folder")], place: .home)
        rig.backend.typeList.append(
            TypeEntry(id: "apple.notes.folder", label: "Folder", plural: "Folders", parent: Self.type))
        await rig.marfa.catalog.read()
        rig.model.open("f1", listed: .make("f1", type: "apple.notes.folder"))
        #expect(rig.model.place == .collection("f1"), "Home's cards open the page, as an Apple Notes folder's.")
        #expect(rig.model.navigation.openItemID == nil)
    }

    @Test func anItemFoundToBeACollectionOnceReadGivesWayToItsPage() async throws {
        let rig = try Rig(world: [collection("c1")], place: .allItems)
        rig.model.sync()
        rig.model.open("c1")
        #expect(rig.model.navigation.openItemID == "c1", "Search and links open an item whose type they do not hold.")
        try await reach { rig.model.openCollectionID == "c1" }
        rig.model.showCollectionInstead()
        #expect(rig.model.place == .collection("c1"))
        #expect(rig.model.navigation.openItemID == nil)

        rig.model.back()
        #expect(rig.model.place == .allItems, "Back skips the item it gave way from.")
        #expect(rig.model.navigation.openItemID == nil)
    }

    @Test func anItemThatIsNoCollectionStaysOpen() async throws {
        let rig = try Rig(world: [.make("n1")], place: .allItems)
        rig.model.sync()
        rig.model.open("n1")
        try await reach { rig.model.page.watcher?.row != nil }
        #expect(rig.model.openCollectionID == nil)
        rig.model.showCollectionInstead()
        #expect(rig.model.navigation.openItemID == "n1")
    }

    @Test func anItemsOwnWindowHandsACollectionToABrowserWindowAndCloses() async throws {
        let rig = try Rig(world: [collection("c1")], place: .allItems)
        let calls = WindowCalls()
        rig.model.windowItem = WindowItem(
            id: "c1", watcher: ItemWatcher(itemID: "c1", source: rig.source), close: { calls.closed += 1 },
            bringBrowserForward: { calls.forwarded += 1 })
        try await reach { rig.model.openCollectionID == "c1" }
        rig.model.showCollectionInstead()
        #expect(calls.closed == 1)
        #expect(calls.forwarded == 1)

        let browser = Rig(sharing: rig)
        browser.model.sync()
        try await reach { browser.model.openCollectionID == "c1" }
        browser.model.showCollectionInstead()
        #expect(browser.model.place == .collection("c1"), "The browser window shows the collection's page.")
    }

    // MARK: One collection's nested ones

    private func nestedReads(_ source: FakeSource) -> [FakeListing] {
        source.made.filter { $0.query.filters.filter?.hasPrefix("backref[parent-of] eq ") == true }
    }

    @Test func aCollectionsPageMakesItsNestedListingOnceWhateverItsItemsDo() throws {
        let rig = try Rig(world: [], place: .collection("c1"))
        rig.model.sync()
        let nested = try #require(rig.model.page.nestedCollections)
        #expect(nestedReads(rig.source).count == 1)

        let items = try #require(rig.model.page.listing as? FakeListing)
        items.rows = [.make("n1"), .make("n2")]
        rig.model.sync()
        items.rows = []
        rig.model.sync()
        rig.model.sync()
        #expect(
            rig.model.page.nestedCollections === nested, "The items going from empty to full and back changes nothing.")
        #expect(nestedReads(rig.source).count == 1)
    }

    @Test func movingToAnotherCollectionMakesItsOwnNestedListing() throws {
        let rig = try Rig(world: [], place: .collection("c1"))
        rig.model.sync()
        let first = try #require(rig.model.page.nestedCollections)
        rig.model.go(to: .collection("c2"))
        let second = try #require(rig.model.page.nestedCollections)
        #expect(second !== first)
        #expect(second.parent == "c2")
        #expect(nestedReads(rig.source).count == 2)
        #expect(nestedReads(rig.source).last?.query.filters.filter == "backref[parent-of] eq \"c2\"")
    }

    @Test func aChosenSortMakesTheNestedListingAgainInThatSort() throws {
        let rig = try Rig(world: [], place: .collection("c1"))
        rig.model.sync()
        let before = try #require(rig.model.page.nestedCollections)
        rig.model.page.setNarrowing(ListNarrowing(ascending: true))
        let after = try #require(rig.model.page.nestedCollections)
        #expect(after !== before)
        #expect(after.listing?.query.sort == rig.model.page.listing?.query.sort)
        #expect(nestedReads(rig.source).count == 2)
    }

    @Test func otherPlacesMakeNoNestedListingAndLeavingACollectionDropsIt() throws {
        let rig = try Rig(world: [], place: .allItems)
        rig.model.sync()
        #expect(rig.model.page.nestedCollections == nil)
        rig.model.go(to: .type(Self.type))
        #expect(rig.model.page.nestedCollections == nil)
        rig.model.go(to: .collection("c1"))
        #expect(rig.model.page.nestedCollections != nil)
        rig.model.go(to: .home)
        #expect(rig.model.page.nestedCollections == nil)
        #expect(nestedReads(rig.source).count == 1)
    }

    @Test func theCollectionsInACollectionAreReadByTheEdgeFromIt() throws {
        let query = try #require(CollectionQueries.nested(in: "c1", sort: nil))
        #expect(query.filters.types == [Self.type])
        #expect(query.filters.filter == "backref[parent-of] eq \"c1\"")
        #expect(CollectionQueries.nested(in: "bad\"id", sort: nil) == nil)
    }

    @Test func aCollectionsNestedOnesAreOneListingReadOnlyAsTheyShow() throws {
        let world = ["top", "a", "b", "a1"].map { collection($0) }
        let source = FakeSource()
        source.answer = answering(world, parents: ["a": "top", "b": "top", "a1": "a"])
        let sort = try #require(PlaceQuery.query(for: .allItems, narrowing: ListNarrowing(ascending: true))?.sort)
        let nested = NestedCollections(source: source, parent: "top", sort: sort)

        #expect(source.made.count == 1, "One read for the page, none for the collections below.")
        let listing = try #require(source.made.first)
        #expect(listing.query.sort == sort)
        #expect(listing.rows.map(\.id) == ["a", "b"], "Only the collections directly inside it.")
        #expect(listing.rowReads.isEmpty && listing.prefetched.isEmpty, "Nothing is read before a row shows.")

        listing.fixedCount = 10_000
        nested.rowAppeared(0)
        nested.rowAppeared(1)
        #expect(listing.prefetched.last == 0..<(2 + ListViewport.margin), "It reads the rows shown and a margin.")
        #expect(listing.prefetched.allSatisfy { $0.upperBound <= 2 + ListViewport.margin })
        let asked = listing.prefetched.count
        nested.rowAppeared(1)
        #expect(listing.prefetched.count == asked, "The same rows are not asked for again.")
    }

    @Test func aNestedReadThatFailsSaysSoAndTryAgainReadsAgain() async throws {
        let source = FakeSource()
        let nested = NestedCollections(source: source, parent: "top", sort: nil)
        let listing = try #require(source.made.first)
        listing.error = FakeFailure()
        var refreshed = 0
        listing.onRefresh = { listing in
            refreshed += 1
            listing.error = nil
        }
        #expect(nested.listing?.error != nil, "The page shows why, with Try Again.")

        await nested.tryAgain()
        #expect(refreshed == 1)
        #expect(nested.listing?.error == nil)
        #expect(source.made.count == 1, "Try Again reads the same listing again.")
    }

    @Test func aParentWhoseIDCannotBeNamedReadsNothing() {
        let source = FakeSource()
        let nested = NestedCollections(source: source, parent: "bad\"id", sort: nil)
        #expect(nested.listing == nil)
        #expect(source.made.isEmpty)
    }

    // MARK: Recent

    @Test func theRecentStripShowsTheCollectionsOpenedLatelyNewestFirstAndSkipsWhatIsGone() throws {
        let world = [
            collection("c1"), collection("c2"), collection("c3"), collection("binned", state: .trashed),
            .make("note"), collection("c4"), collection("c5"), collection("c6"),
        ]
        let source = FakeSource()
        source.answer = answering(world, parents: [:])
        let recent = RecentCollections(
            source: source, ids: ["c3", "gone", "binned", "note", "c1", "c6", "c2", "c5", "c4"])

        #expect(recent.rows.map(\.id) == ["c3", "c1", "c6", "c2", "c5"])
        #expect(source.made.count == 1, "One read for every recent ID.")
        let query = try #require(source.made.first?.query)
        #expect(query.filters.types == [Self.type])
        #expect(query.filters.states == [.active, .archived])
        #expect(query.filters.filter?.hasPrefix("id in [\"c3\", \"gone\"") == true)
    }

    @Test func noRecentCollectionMeansNoStripAndNoRead() {
        let source = FakeSource()
        let recent = RecentCollections(source: source, ids: [])
        #expect(recent.rows.isEmpty)
        #expect(source.made.isEmpty)
    }

    @Test func openingACollectionsPageCountsAsOpeningIt() throws {
        let rig = try Rig(world: [collection("c1")], place: .home)
        rig.model.go(to: .collection("c1"))
        #expect(rig.marfa.recent.ids.first == "c1")
        #expect(rig.model.page.recentCollectionIDs == ["c1"])
    }

    @Test func theStripFindsCollectionsAmongMoreRecentItemsThanThePaletteLists() throws {
        let rig = try Rig(world: [collection("c1")], place: .home)
        rig.model.go(to: .collection("c1"))
        for index in 0..<40 { rig.model.open("n\(index)", as: .fullPane) }
        #expect(rig.model.page.recentCollectionIDs.count == 41)
        #expect(rig.model.page.recentCollectionIDs.last == "c1", "A collection opened 41 items ago is still found.")
        #expect(rig.marfa.recent.ids.count == 41, "The store keeps them all, up to the most.")

        for index in 40..<80 { rig.model.open("n\(index)", as: .fullPane) }
        #expect(rig.model.page.recentCollectionIDs.count == RecentItems.mostLimit)
    }

    @Test func theStripIsReadOnceWhenThePageAppearsAndNotForEachDrawing() throws {
        let rig = try Rig(world: [collection("c1")], place: .home)
        rig.model.go(to: .collection("c1"))
        rig.model.go(to: .type(Self.type))
        let before = rig.source.made.count
        _ = RecentCollectionsHeader(model: rig.model)
        _ = RecentCollectionsHeader(model: rig.model)
        #expect(rig.source.made.count == before, "Making the view reads nothing; it reads as it appears.")
    }

    // MARK: One collection

    @Test func aCollectionsItemsAreNotGroupedByDay() throws {
        let rig = try Rig(
            world: [.make("n1", updated: Date()), .make("n2", updated: .distantPast)], place: .collection("c1"))
        rig.source.answer = { _ in [.make("n1", updated: Date()), .make("n2", updated: .distantPast)] }
        rig.model.go(to: .collection("c2"))
        let listing = try #require(rig.model.page.listing)
        #expect(rig.model.page.dayGroup(startingAt: 0, in: listing) == nil)
        #expect(rig.model.page.dayGroup(startingAt: 1, in: listing) == nil)
        #expect(!rig.model.page.groupsByDay)

        rig.model.go(to: .type(Self.type))
        #expect(!rig.model.page.groupsByDay, "The list of every collection sits under All Collections.")

        rig.model.go(to: .allItems)
        #expect(rig.model.page.groupsByDay)
    }

    @Test func aCollectionsItemsFollowTheChosenColumns() throws {
        let rig = try Rig(world: [.make("n1")], place: .collection("c1"))
        rig.model.sync()
        #expect(RowColumns(model: rig.model).shown != [.count, .time])
        #expect(RowColumns(model: rig.model).shown.contains(.time))
    }
}

/// How long the Bin keeps an item, and when each one goes.
@MainActor
struct BinRetentionTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Lisbon") ?? .gmt
        return calendar
    }()

    private func date(_ text: String) throws -> Date {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = calendar.timeZone
        formatter.formatOptions = [.withFullDate, .withTime, .withColonSeparatorInTime]
        return try #require(formatter.date(from: text))
    }

    @Test func eachItemSaysHowManyDaysItHasLeft() throws {
        let now = try date("2026-12-08T10:00:00")
        func words(_ deleted: String, _ days: Int) throws -> String {
            BinExpiry.words(deleted: try date(deleted), retentionDays: days, now: now, calendar: calendar)
        }
        #expect(try words("2026-12-08T08:02:00", 60) == "In 60 days")
        #expect(try words("2026-11-28T23:30:00", 60) == "In 50 days")
        #expect(try words("2026-10-10T09:00:00", 60) == "Tomorrow")
        #expect(try words("2026-10-09T23:59:00", 60) == "Today")
        #expect(try words("2026-09-01T09:00:00", 60) == "Today", "One past its time goes at the next purge.")
        #expect(try words("2026-12-08T09:00:00", 1) == "Tomorrow")
    }

    @Test func theRuleAndTheColumnShowOnlyForASettingThatWasReadAndExpires() {
        #expect(BinExpiry.shows(60))
        #expect(!BinExpiry.shows(0), "At 0 nothing expires.")
        #expect(!BinExpiry.shows(nil), "A setting that cannot be read is never guessed.")
    }

    @Test func theBinReadsTheSettingAndAddsTheExpiresColumn() async throws {
        let rig = try Rig(world: [.make("t", state: .trashed)], place: .bin)
        rig.backend.retention = 30
        rig.model.sync()
        await rig.model.page.readBinRetention()
        #expect(rig.model.page.binRetentionDays == 30)
        #expect(RowColumns(model: rig.model).shown == [.type, .deleted, .expires])
    }

    @Test func aSettingThatCannotBeReadShowsNoColumn() async throws {
        let rig = try Rig(world: [.make("t", state: .trashed)], place: .bin)
        rig.backend.retention = nil
        rig.model.sync()
        await rig.model.page.readBinRetention()
        #expect(rig.model.page.binRetentionDays == nil)
        #expect(RowColumns(model: rig.model).shown == [.type, .deleted])

        rig.backend.retention = 0
        await rig.model.page.readBinRetention()
        #expect(RowColumns(model: rig.model).shown == [.type, .deleted])
    }
}
