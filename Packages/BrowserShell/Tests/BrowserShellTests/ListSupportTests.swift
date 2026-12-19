import BrowserCore
import BrowserDesign
import Foundation
import Testing

import struct Marfa.FilterExpression
import enum Marfa.ItemState
import struct Marfa.ListFilters
import struct Marfa.Sort
import enum Marfa.SortDirection
import enum Marfa.SortField
import enum Marfa.Tier

@testable import BrowserShell

struct PlaceQueryTests {
    @Test func aTypePlaceSelectsThatTypeAndIgnoresTheRowOfTypes() {
        var narrowing = ListNarrowing()
        narrowing.choose(type: "core.task")
        let query = PlaceQuery.query(for: .type("core.note"), narrowing: narrowing)
        #expect(query?.filters.types == ["core.note"])
    }

    @Test func theLibraryAndTheFeedFixTheirTierWhateverWasChosen() {
        let narrowing = ListNarrowing(tier: .feed)
        #expect(PlaceQuery.query(for: .library, narrowing: narrowing)?.filters.tier == .library)
        #expect(PlaceQuery.query(for: .feed, narrowing: narrowing)?.filters.tier == .feed)
        #expect(PlaceQuery.query(for: .allItems, narrowing: narrowing)?.filters.tier == .feed)
    }

    @Test func aTagPlaceListsItsTagFirstAndKeepsEachTagOnce() {
        let narrowing = ListNarrowing(tags: ["b", "a"])
        let query = PlaceQuery.query(for: .tag("a"), narrowing: narrowing)
        #expect(query?.filters.tags == ["a", "b"])
    }

    @Test func aCollectionSelectsItsMembersByTheEdge() {
        let query = PlaceQuery.query(for: .collection("c1"), narrowing: ListNarrowing())
        #expect(query?.filters.filter == "edge[in-collection] eq \"c1\"")
    }

    @Test func aCollectionsIDIsOneValueOfItsFilterWhateverItHolds() throws {
        let query = PlaceQuery.query(for: .collection("a\"b"), narrowing: ListNarrowing())
        let filter = try #require(query?.filters.filter)
        let expression = try FilterExpression(decoding: filter)
        #expect(expression.conditions.count == 1)
        guard case .condition(let member)? = expression.conditions.first else { return }
        #expect(member.field == .edge(type: "in-collection", direction: .outbound))
        #expect(member.value == .text("a\"b"))
    }

    @Test func aCollectionsPageOpensWithTheQueryItsCardReads() {
        let opening = PlaceQuery.query(for: .collection("c1"), narrowing: ListNarrowing())
        #expect(opening != nil)
        #expect(opening == ItemQuery.collectionPage("c1"))
    }

    @Test func aSortChosenOnACollectionsPageChangesOnlyThePagesOrder() {
        var narrowing = ListNarrowing()
        narrowing.sort = .edited
        let chosen = PlaceQuery.query(for: .collection("c1"), narrowing: narrowing)
        #expect(chosen?.filters == ItemQuery.collectionPage("c1")?.filters)
        #expect(chosen?.sort == Sort(field: .updatedAt, direction: .descending))
    }

    @Test func archivedItemsAreHiddenByDefaultAndAddedOrAloneWhenAsked() {
        #expect(ListNarrowing().archived == .hide)
        #expect(PlaceQuery.query(for: .allItems, narrowing: ListNarrowing())?.filters.states == nil)
        let shown = PlaceQuery.query(for: .allItems, narrowing: ListNarrowing(archived: .show))
        #expect(shown?.filters.states == [.active, .archived])
        let only = PlaceQuery.query(for: .allItems, narrowing: ListNarrowing(archived: .only))
        #expect(only?.filters.states == [.archived])
    }

    @Test func onlyArchivedKeepsThePlaceAndTheOtherNarrowing() {
        let narrowing = ListNarrowing(tags: ["a"], archived: .only)
        let query = PlaceQuery.query(for: .library, narrowing: narrowing)
        #expect(query?.filters.states == [.archived])
        #expect(query?.filters.tier == .library)
        #expect(query?.filters.tags == ["a"])
    }

    @Test func clearingTheNarrowingKeepsTheArchivedChoice() {
        #expect(ListNarrowing(tags: ["a"], archived: .only).cleared.archived == .only)
    }

    @Test(arguments: [Place.feed, .library, .allItems])
    func theFeedTheLibraryAndAllItemsLeavePartsOutUntilAskedFor(place: Place) {
        #expect(PlaceQuery.query(for: place, narrowing: ListNarrowing())?.filters.filter == "part eq false")
        var shown = ListNarrowing()
        shown.showsParts = true
        #expect(PlaceQuery.query(for: place, narrowing: shown)?.filters.filter == nil)
    }

    @Test(arguments: [Place.type("core.note"), .tag("a"), .tag(ItemDetail.favouriteTag), .bin])
    func otherPlacesListTheirParts(place: Place) {
        #expect(PlaceQuery.query(for: place, narrowing: ListNarrowing())?.filters.filter == nil)
    }

    @Test func aCollectionAndAViewListTheirParts() {
        let collection = PlaceQuery.query(for: .collection("c1"), narrowing: ListNarrowing())
        #expect(collection?.filters.filter?.contains("part") == false)
        let view = ItemQuery(filters: ListFilters(types: ["core.note"]))
        #expect(PlaceQuery.query(for: .view("v"), narrowing: ListNarrowing(), view: view)?.filters.filter == nil)
    }

    @Test func partsAreLeftOutWhicheverOfTheConditionsAnItemMeets() {
        var narrowing = ListNarrowing()
        narrowing.conditions = [
            FilterCondition(field: .type, value: "core.note"), FilterCondition(field: .type, value: "core.task"),
        ]
        narrowing.matchesAny = true
        #expect(
            PlaceQuery.query(for: .feed, narrowing: narrowing)?.filters.filter
                == #"(type eq "core.note" OR type eq "core.task") AND part eq false"#)
    }

    @Test func everyItemHoldsTheParts() {
        #expect(PlaceQuery.everyItem()?.filters.filter == nil)
        let narrowed = PlaceQuery.everyItem(narrowing: ListNarrowing(tags: ["a"]))
        #expect(narrowed?.filters.filter == nil)
        #expect(narrowed?.filters.tags == ["a"])
    }

    @Test func clearingTheNarrowingKeepsThePartsShown() {
        var narrowing = ListNarrowing(tags: ["a"])
        narrowing.showsParts = true
        #expect(narrowing.cleared.showsParts)
        #expect(!narrowing.cleared.isNarrowed)
    }

    @Test func theBinListsOnlyTrashedItems() {
        #expect(PlaceQuery.query(for: .bin, narrowing: ListNarrowing())?.filters.states == [.trashed])
    }

    @Test func homeAndYourMarfaAreNotLists() {
        let narrowing = ListNarrowing()
        #expect(PlaceQuery.query(for: .home, narrowing: narrowing) == nil)
        #expect(PlaceQuery.query(for: .yourMarfa(.overview), narrowing: narrowing) == nil)
    }

    @Test func aViewListsWhatItSelectsAndNeedsItsQuery() {
        #expect(PlaceQuery.query(for: .view("v"), narrowing: ListNarrowing()) == nil)
        let selected = ItemQuery(filters: ListFilters(types: ["core.task"]))
        #expect(
            PlaceQuery.query(for: .view("v"), narrowing: ListNarrowing(), view: selected)?.filters.types == [
                "core.task"
            ])
    }

    @Test func aViewThatListsArchivedItemsKeepsThemWhateverTheListShows() {
        let both = ItemQuery(filters: ListFilters(states: [.active, .archived]))
        let listed = PlaceQuery.query(for: .view("v"), narrowing: ListNarrowing(), view: both)
        #expect(listed?.filters.states == [.active, .archived])

        let archived = ItemQuery(filters: ListFilters(states: [.archived]))
        let asked = PlaceQuery.query(for: .view("v"), narrowing: ListNarrowing(archived: .show), view: archived)
        #expect(asked?.filters.states == [.archived])
    }

    @Test func showingArchivedItemsAddsThemToAViewOfActiveItems() {
        let active = ItemQuery(filters: ListFilters(states: [.active]))
        let shown = PlaceQuery.query(for: .view("v"), narrowing: ListNarrowing(archived: .show), view: active)
        #expect(shown?.filters.states == [.active, .archived])
        let hidden = PlaceQuery.query(for: .view("v"), narrowing: ListNarrowing(), view: active)
        #expect(hidden?.filters.states == [.active])
    }

    @Test func onlyArchivedListsArchivedItemsOfAViewAlone() {
        let active = ItemQuery(filters: ListFilters(states: [.active]))
        let only = PlaceQuery.query(for: .view("v"), narrowing: ListNarrowing(archived: .only), view: active)
        #expect(only?.filters.states == [.archived])
    }

    @Test func anArchivedItemShowsArchivedInTheTiersPlaceAsAnOutline() throws {
        let archived = ItemRow.make("a", tier: .feed, state: .archived)
        let label = try #require(RowText.tierLabel(archived))
        #expect(label.name == ShellWords.stateName(.archived))
        #expect(label.style == .outline)
        #expect(RowText.tierLabel(ItemRow.make("b", tier: .feed))?.style == .feed)
        #expect(RowText.tierLabel(ItemRow.make("c", tier: .library))?.style == .library)
        #expect(RowText.tierLabel(ItemRow.make("d", tier: nil)) == nil)
    }

    @Test func theSortFollowsTheChoice() {
        let narrowing = ListNarrowing(sort: .edited, ascending: true)
        let sort = PlaceQuery.query(for: .allItems, narrowing: narrowing)?.sort
        #expect(sort == Sort(field: .updatedAt, direction: .ascending))
    }

    @Test func lastActivitySortsByTheFieldMarfaKeepsForIt() {
        let narrowing = ListNarrowing(sort: .lastActivity)
        #expect(
            PlaceQuery.query(for: .type("core.conversation"), narrowing: narrowing)?.sort
                == Sort(field: .lastActivityAt, direction: .descending))
    }

    @Test(arguments: [Place.allItems, .library, .feed, .tag("a"), .type("core.note"), .collection("c")])
    func aListWithNoOrderChosenIsNewestMadeFirst(place: Place) {
        #expect(
            PlaceQuery.query(for: place, narrowing: ListNarrowing())?.sort
                == Sort(field: .createdAt, direction: .descending))
        #expect(PlaceQuery.order(for: place, narrowing: ListNarrowing()) == .created)
    }

    @Test func aViewKeepsItsOwnOrderUntilOneIsChosen() {
        let view = ItemQuery(sort: Sort(field: .updatedAt, direction: .ascending))
        let own = PlaceQuery.query(for: .view("v"), narrowing: ListNarrowing(), view: view)
        #expect(own?.sort == view.sort)
        #expect(PlaceQuery.order(for: .view("v"), narrowing: ListNarrowing(), view: view) == .edited)

        let narrowing = ListNarrowing(sort: .lastActivity)
        let chosen = PlaceQuery.query(for: .view("v"), narrowing: narrowing, view: view)
        #expect(chosen?.sort == Sort(field: .lastActivityAt, direction: .descending))
        #expect(PlaceQuery.order(for: .view("v"), narrowing: narrowing, view: view) == .lastActivity)
    }

    @Test func aViewThatNamesNoOrderReadsAsNewestMadeFirst() {
        #expect(PlaceQuery.query(for: .view("v"), narrowing: ListNarrowing(), view: ItemQuery())?.sort == nil)
        #expect(PlaceQuery.order(for: .view("v"), narrowing: ListNarrowing(), view: ItemQuery()) == .created)
    }

    @Test func aViewOrderedByAPropertyNamesNoOrder() {
        let view = ItemQuery(sort: Sort(field: .property(name: "due"), direction: .ascending))
        #expect(PlaceQuery.order(for: .view("v"), narrowing: ListNarrowing(), view: view) == nil)
        #expect(PlaceQuery.query(for: .view("v"), narrowing: ListNarrowing(), view: view)?.sort == view.sort)
    }

    @Test func aStoredNarrowingKeepsItsSort() throws {
        let stored =
            #"{"types":[],"tags":[],"sort":"edited","ascending":false,"archived":"hide","#
            + #""conditions":[],"matchesAny":false,"showsParts":false}"#
        let narrowing = try JSONDecoder().decode(ListNarrowing.self, from: Data(stored.utf8))
        #expect(narrowing.sort == .edited)
    }

    @Test func aStoredNarrowingWithNoSortTakesThePlacesOwnOrder() throws {
        let stored =
            #"{"types":[],"tags":[],"ascending":false,"archived":"hide","conditions":[],"matchesAny":false,"#
            + #""showsParts":false}"#
        let narrowing = try JSONDecoder().decode(ListNarrowing.self, from: Data(stored.utf8))
        #expect(narrowing.sort == nil)
    }

    @Test func atMostTenTypesNarrowAList() {
        var narrowing = ListNarrowing()
        for index in 0..<ListNarrowing.mostTypes {
            let added = narrowing.toggle(type: "t\(index)")
            #expect(added)
        }
        let refused = narrowing.toggle(type: "extra")
        #expect(!refused)
        #expect(narrowing.types.count == ListNarrowing.mostTypes)
        let removed = narrowing.toggle(type: "t0")
        let added = narrowing.toggle(type: "extra")
        #expect(removed && added)
    }

    @Test func oneItemIsSelectedInAnyState() {
        #expect(PlaceQuery.item(withID: "x")?.filters.allStates == true)
        #expect(PlaceQuery.item(withID: "a\"b") == nil)
    }
}

struct ListSelectionTests {
    private let rows = (0..<100).map { "i\($0)" }

    @Test func selectionHoldsIDsSoRowsInsertedAboveDoNotMoveIt() {
        var selection = ListSelection()
        selection.select(only: "i10", at: 10)
        var changed = ["new1", "new2", "new3"] + rows
        #expect(selection.contains("i10"))
        let index = selection.anchorIndex(count: changed.count) { changed.indices.contains($0) ? changed[$0] : nil }
        #expect(index == 13)
        changed.removeAll { $0 == "i10" }
        #expect(selection.contains("i10"))
        #expect(selection.anchorIndex(count: changed.count) { changed.indices.contains($0) ? changed[$0] : nil } == nil)
    }

    @Test func aRangeStartsFromTheItemClickedEvenAfterTheListShifted() {
        var selection = ListSelection()
        selection.select(only: "i10", at: 10)
        let shifted = ["x", "y"] + rows
        selection.extend(to: 15, count: shifted.count) { shifted.indices.contains($0) ? shifted[$0] : nil }
        #expect(selection.ids == Set(shifted[12...15]))
    }

    @Test func aRangeWithNothingClickedSelectsOneRow() {
        var selection = ListSelection()
        selection.extend(to: 4, count: rows.count) { rows[$0] }
        #expect(selection.ids == ["i4"])
    }

    @Test func toggleAddsAndRemoves() {
        var selection = ListSelection()
        selection.toggle("i1", at: 1)
        selection.toggle("i2", at: 2)
        selection.toggle("i1", at: 1)
        #expect(selection.ids == ["i2"])
    }

    @Test func arrowsMoveByOneAndStopAtTheEnds() {
        var selection = ListSelection()
        let first = selection.move(by: 1, extending: false, count: 3, idAt: { rows[$0] })
        let second = selection.move(by: 1, extending: false, count: 3, idAt: { rows[$0] })
        let last = selection.move(by: 5, extending: false, count: 3, idAt: { rows[$0] })
        #expect([first, second, last] == [0, 1, 2])
        #expect(selection.ids == ["i2"])
        let none = selection.move(by: 1, extending: true, count: 0, idAt: { _ in nil })
        #expect(none == nil)
    }

    @Test func arrowUpWithNothingSelectedStartsAtTheLastRow() {
        var selection = ListSelection()
        let moved = selection.move(by: -1, extending: false, count: 3, idAt: { rows[$0] })
        #expect(moved == 2)
    }

    @Test func extendingWithTheArrowKeepsTheAnchor() {
        var selection = ListSelection()
        selection.select(only: "i1", at: 1)
        selection.move(by: 1, extending: true, count: 10, idAt: { rows[$0] })
        selection.move(by: 1, extending: true, count: 10, idAt: { rows[$0] })
        #expect(selection.ids == ["i1", "i2", "i3"])
    }

    @Test func selectAllNamesEveryRowOfAShortList() {
        var selection = ListSelection()
        selection.selectAll(count: 5, idAt: { rows[$0] })
        #expect(selection.count == 5)
    }

    @Test func removingGoneItemsLeavesTheRest() {
        var selection = ListSelection()
        selection.select(only: "i1", at: 1)
        selection.toggle("i2", at: 2)
        selection.remove(["i2", "unknown"])
        #expect(selection.ids == ["i1"])
    }

    @Test func locatingAnItemInAHugeListLooksOnlyNearWhereItWas() {
        var asked = 0
        let found = ListSelection.locate("i", near: 0, count: 50_000) { _ in
            asked += 1
            return nil
        }
        #expect(found == nil)
        #expect(asked <= 2_100)
    }
}

struct ListViewportTests {
    @Test func theWindowIsTheVisibleRowsPlusAMarginBothWays() {
        var viewport = ListViewport()
        for index in 100...110 { viewport.appeared(index) }
        #expect(viewport.window(count: 50_000) == (100 - ListViewport.margin)..<(111 + ListViewport.margin))
    }

    @Test func theWindowStaysInsideTheList() {
        var viewport = ListViewport()
        viewport.appeared(0)
        viewport.appeared(1)
        #expect(viewport.window(count: 2) == 0..<2)
    }

    @Test func rowsThatLeaveTheScreenLeaveTheWindow() {
        var viewport = ListViewport()
        viewport.appeared(500)
        viewport.appeared(10)
        viewport.disappeared(10)
        #expect(viewport.window(count: 1_000)?.lowerBound == 500 - ListViewport.margin)
    }

    @Test func nothingVisibleAsksForNothing() {
        #expect(ListViewport().window(count: 100) == nil)
        var viewport = ListViewport()
        viewport.appeared(3)
        #expect(viewport.window(count: 0) == nil)
    }
}

struct RowTextTests {
    @Test func aRowWithNoNameIsUntitled() {
        #expect(RowText.name(.make("1", title: "Plan")) == "Plan")
        var row = ItemRow.make("2")
        row.title = "  \n"
        #expect(RowText.name(row) == "Untitled")
        row.title = nil
        #expect(RowText.name(row) == "Untitled")
    }

    @Test func aTypeNotReadYetIsNamedFromItsIdentifier() {
        let names = TypeNames([TypeEntry(id: "core.note", label: "Note", plural: "Notes")])
        #expect(names.label("core.note") == "Note")
        #expect(names.label("core.web_page") == "Web page")
        #expect(names.plural("acme.invoice") == "Invoice")
    }

    @Test func theDateFollowsTheSort() {
        var row = ItemRow.make("1")
        row.created = Date(timeIntervalSince1970: 1)
        row.updated = Date(timeIntervalSince1970: 2)
        row.occurred = Date(timeIntervalSince1970: 3)
        #expect(RowText.date(of: row, sort: .created) == row.created)
        #expect(RowText.date(of: row, sort: .edited) == row.updated)
        #expect(RowText.date(of: row, sort: .date) == row.occurred)
    }
}

struct ShellDatesTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }

    private func date(_ text: String) -> Date {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: text)!
    }

    private let now = ISO8601DateFormatter().date(from: "2026-12-06T18:00:00Z") ?? .now

    /// When `text` reads in a list, in `region`.
    private func when(_ text: String, in region: String = "en_GB") -> String {
        ShellDates.when(date(text), now: now, calendar: calendar, locale: Locale(identifier: region))
    }

    /// When `text` reads in the Bin, in the UK.
    private func deleted(_ text: String) -> String {
        ShellDates.deleted(date(text), now: now, calendar: calendar, locale: Locale(identifier: "en_GB"))
    }

    @Test func datesFollowTheRegion() {
        #expect(when("2026-12-06T14:05:00Z", in: "en_US") == "2:05\u{202F}PM")
        #expect(when("2026-03-02T09:00:00Z", in: "en_US") == "Mar 2")
        #expect(when("2026-03-02T09:00:00Z", in: "de_DE") == "2. März")
    }

    @Test func todayShowsTheTimeOn24Hours() {
        #expect(when("2026-12-06T14:05:00Z") == "14:05")
    }

    @Test func theBinNamesTodayAndGivesTheDateForOtherDays() {
        #expect(deleted("2026-12-06T08:02:00Z") == "Today, 08:02")
        #expect(deleted("2026-11-28T08:02:00Z") == "28 Nov")
    }

    @Test func yesterdayThisYearAndEarlierEachReadDifferently() {
        #expect(when("2026-12-05T09:00:00Z") == "Yesterday")
        #expect(when("2026-03-02T09:00:00Z") == "2 Mar")
        #expect(when("2025-03-02T09:00:00Z") == "2 Mar 2025")
    }
}

@MainActor
struct ViewOrderTests {
    private let day = Date(timeIntervalSince1970: 1_790_000_000)

    /// A model at a saved view whose query has been read, with one row made days before it was last active.
    private func rig(sortedBy field: SortField, direction: SortDirection = .descending) throws -> (Rig, FakeListing) {
        let rig = try Rig(place: .view("v1"))
        rig.model.page.viewQueries["v1"] = SavedViewQuery(
            query: ItemQuery(sort: Sort(field: field, direction: direction)))
        rig.model.sync()
        let row = ItemRow(
            id: "c", title: "Planning", type: "core.conversation", tier: .library, state: .active, sourceName: nil,
            created: day.addingTimeInterval(-864_000), updated: day.addingTimeInterval(-864_000),
            occurred: day.addingTimeInterval(-864_000), lastActivity: day)
        rig.model.page.now = { day }
        return (rig, FakeListing(rows: [row]))
    }

    @Test func aViewSortedByLastActivityShowsAndGroupsByIt() throws {
        let (rig, listing) = try rig(sortedBy: .lastActivityAt)
        #expect(rig.model.page.listOrder == .lastActivity)
        #expect(rig.model.page.dayGroup(startingAt: 0, in: listing) == .today)
        #expect(RowColumns(model: rig.model).sort == .lastActivity)
    }

    @Test func aViewSortedByAPropertyShowsNoDateAndNoDayHeading() throws {
        let (rig, listing) = try rig(sortedBy: .property(name: "due"))
        #expect(rig.model.page.listOrder == nil)
        #expect(rig.model.page.dayGroup(startingAt: 0, in: listing) == nil)
        #expect(!RowColumns(model: rig.model).shown.contains(.time))
    }

    @Test func choosingAnOrderInAViewReordersTheListAndWritesNothingToTheView() throws {
        let (rig, _) = try rig(sortedBy: .createdAt)
        let saved = rig.model.page.viewQueries["v1"]
        var narrowing = rig.model.page.narrowing
        narrowing.sort = .lastActivity
        rig.model.page.setNarrowing(narrowing)
        #expect(rig.model.page.listing?.query.sort == Sort(field: .lastActivityAt, direction: .descending))
        #expect(rig.model.page.viewQueries["v1"] == saved)
        #expect(rig.backend.viewKeys.isEmpty)
        #expect(rig.backend.deletedViews.isEmpty)
    }

    @Test func chooseViewOrderAfterASortBringsBackTheViewsOrderAndDirection() throws {
        let (rig, _) = try rig(sortedBy: .property(name: "due"), direction: .ascending)
        let own = Sort(field: .property(name: "due"), direction: .ascending)
        #expect(rig.model.page.listing?.query.sort == own)
        rig.model.page.chooseSort(.edited)
        #expect(rig.model.page.listing?.query.sort == Sort(field: .updatedAt, direction: .descending))
        #expect(rig.model.page.sortSelection == .edited)
        rig.model.page.chooseSort(nil)
        #expect(rig.model.page.listing?.query.sort == own)
        #expect(rig.model.page.sortSelection == nil)
    }

    @Test func choosingTheTickedSortOfAnAscendingViewDoesNotReverseIt() throws {
        let (rig, _) = try rig(sortedBy: .createdAt, direction: .ascending)
        let own = Sort(field: .createdAt, direction: .ascending)
        // Until a sort is chosen the view's own order is the one ticked, so Created is not.
        #expect(rig.model.page.sortSelection == nil)
        #expect(rig.model.page.listing?.query.sort == own)
        rig.model.page.chooseSort(rig.model.page.sortSelection)
        #expect(rig.model.page.listing?.query.sort == own)
        rig.model.page.chooseSort(.created)
        let newest = Sort(field: .createdAt, direction: .descending)
        #expect(rig.model.page.listing?.query.sort == newest)
        // Now Created is ticked, and choosing it again changes nothing.
        #expect(rig.model.page.sortSelection == .created)
        rig.model.page.chooseSort(rig.model.page.sortSelection)
        #expect(rig.model.page.listing?.query.sort == newest)
        #expect(rig.model.page.narrowing.ascending == false)
    }

    @Test func aPropertySortedViewTicksTheViewsOrder() throws {
        let (rig, _) = try rig(sortedBy: .property(name: "due"))
        #expect(rig.model.page.sortSelection == nil)
        #expect(DisplayChoices(model: rig.model).showsViewOrder)
    }

    @Test func onlyASavedViewOffersTheViewsOrder() throws {
        for place: Place in [.home, .allItems, .library, .feed, .type("core.note"), .tag("a"), .bin] {
            #expect(!DisplayChoices(model: try Rig(place: place).model).showsViewOrder)
        }
        #expect(DisplayChoices(model: try Rig(place: .view("v1")).model).showsViewOrder)
    }

    @Test func elsewhereTheTickFollowsTheListsOrder() throws {
        let rig = try Rig(place: .library)
        #expect(rig.model.page.sortSelection == .created)
        rig.model.page.chooseSort(.edited)
        #expect(rig.model.page.sortSelection == .edited)
    }
}
