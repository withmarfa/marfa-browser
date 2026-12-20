import BrowserCore
import BrowserDesign
import Foundation
import TestSupport
import Testing

import struct Marfa.ListFilters

@testable import BrowserShell

struct FilterConditionTests {
    @Test func eachFieldIsWrittenInMarfasFilterLanguage() {
        #expect(FilterCondition(field: .tier, value: "feed").filterText == #"tier eq "feed""#)
        #expect(FilterCondition(field: .tier, isNegated: true, value: "feed").filterText == #"tier neq "feed""#)
        let notNote = FilterCondition(field: .type, isNegated: true, value: "core.note")
        #expect(notNote.filterText == #"type neq "core.note""#)
        #expect(FilterCondition(field: .tag, value: "lisbon").filterText == #"tags contains "lisbon""#)
    }

    @Test func aTagCannotBeNegatedBecauseContainsCannotBeTurnedRound() {
        #expect(!FilterCondition(field: .tag, isNegated: true, value: "a").isNegated)
    }

    @Test func anEmptyOrUnquotableValueFiltersNothing() {
        #expect(FilterCondition(field: .type, value: "").filterText == nil)
        #expect(FilterCondition(field: .type, value: "a\"b").filterText == nil)
    }

    @Test func anyOneOfSeveralIsGroupedSoItCanStandBesideAnotherCondition() {
        let conditions = [
            FilterCondition(field: .type, value: "core.note"), FilterCondition(field: .tag, value: "a"),
        ]
        #expect(FilterCondition.joined(conditions, any: true) == #"(type eq "core.note" OR tags contains "a")"#)
        #expect(FilterCondition.joined(conditions, any: false) == #"type eq "core.note" AND tags contains "a""#)
        #expect(FilterCondition.joined(Array(conditions.prefix(1)), any: true) == #"type eq "core.note""#)
        #expect(FilterCondition.joined([], any: true) == nil)
    }

    @Test func aCollectionsConditionsAreAddedToItsEdgeWithAnd() {
        var narrowing = ListNarrowing()
        narrowing.conditions = [
            FilterCondition(field: .type, value: "a"), FilterCondition(field: .type, value: "b"),
        ]
        narrowing.matchesAny = true
        let filter = PlaceQuery.query(for: .collection("c1"), narrowing: narrowing)?.filters.filter
        #expect(filter?.hasSuffix(#" AND (type eq "a" OR type eq "b")"#) == true)
    }
}

struct FilterDraftTests {
    @Test func theTierAndTagsAreReadAsConditions() {
        let draft = FilterDraft(ListNarrowing(tier: .feed, tags: ["a", "b"]))
        #expect(draft.conditions.map(\.field) == [.tier, .tag, .tag])
        #expect(draft.conditions.map(\.value) == ["feed", "a", "b"])
    }

    @Test func whenEveryConditionMustHoldTheTierAndTagsGoBackToTheirOwnFields() {
        var draft = FilterDraft(ListNarrowing(types: ["core.note"]))
        draft.conditions = [
            FilterCondition(field: .tier, value: "library"), FilterCondition(field: .tag, value: "a"),
            FilterCondition(field: .type, value: "core.file"), FilterCondition(field: .tag, value: ""),
        ]
        let applied = draft.applied(to: ListNarrowing(types: ["core.note"]))
        #expect(applied.tier == .library)
        #expect(applied.tags == ["a"])
        #expect(applied.conditions.map(\.field) == [.type])
        #expect(applied.types == ["core.note"])
        #expect(!applied.matchesAny)
    }

    @Test func whenAnyOneMayHoldEveryConditionStaysAConditionAndTheTierAndTagsAreCleared() {
        var draft = FilterDraft(ListNarrowing(tier: .feed, tags: ["a"]))
        draft.matchesAny = true
        let applied = draft.applied(to: ListNarrowing(tier: .feed, tags: ["a"]))
        #expect(applied.tier == nil)
        #expect(applied.tags.isEmpty)
        #expect(applied.conditions.count == 2)
        #expect(applied.matchesAny)
    }

    @Test func anyOfOneIsAll() {
        var draft = FilterDraft(ListNarrowing(tags: ["a"]))
        draft.matchesAny = true
        #expect(!draft.applied(to: ListNarrowing()).matchesAny)
    }

    @Test func anAddedConditionStaysInTheDraftUntilItHasAValue() {
        var draft = FilterDraft(ListNarrowing())
        draft.add()
        #expect(draft.conditions.count == 1)
        #expect(draft.applied(to: ListNarrowing()).tags.isEmpty)
        draft.conditions[0].value = "travel"
        #expect(draft.conditions.count == 1)
        #expect(draft.applied(to: ListNarrowing()).tags == ["travel"])
    }

    @Test func tenConditionsIsTheMost() {
        var draft = FilterDraft(ListNarrowing())
        for _ in 0..<12 { draft.add() }
        #expect(draft.conditions.count == FilterDraft.mostConditions)
        #expect(!draft.canAdd)
        draft.remove(draft.conditions[0].id)
        #expect(draft.canAdd)
    }

    @Test func partsAreOfferedOnceAndOnlyWhereThePlaceLeavesThemOut() {
        var plain = FilterDraft(ListNarrowing())
        plain.add()
        #expect(!plain.fields(for: plain.conditions[0].id).contains(.part))

        var draft = FilterDraft(ListNarrowing(), offersParts: true)
        draft.add()
        draft.add()
        let first = draft.conditions[0].id
        #expect(draft.fields(for: first).contains(.part))
        draft.change(first, to: .part)
        #expect(draft.conditions[0].value == FilterCondition.partsShown)
        #expect(draft.fields(for: first).contains(.part))
        #expect(!draft.fields(for: draft.conditions[1].id).contains(.part))
        draft.change(draft.conditions[1].id, to: .part)
        #expect(draft.conditions[1].field == .tag)
    }

    @Test func showingPartsIsKeptAndRemovingTheConditionLeavesThemOutAgain() {
        var draft = FilterDraft(ListNarrowing(), offersParts: true)
        draft.add()
        draft.change(draft.conditions[0].id, to: .part)
        let shown = draft.applied(to: ListNarrowing())
        #expect(shown.showsParts)
        #expect(shown.conditions.isEmpty)

        let reopened = FilterDraft(shown, offersParts: true)
        #expect(reopened.conditions.map(\.field) == [.part])
        var removed = reopened
        removed.remove(removed.conditions[0].id)
        #expect(!removed.applied(to: shown).showsParts)
    }

    @Test func showingPartsWithAnyOfTheConditionsStillShowsThem() {
        var draft = FilterDraft(ListNarrowing(tags: ["a", "b"]), offersParts: true)
        draft.add()
        draft.change(draft.conditions[2].id, to: .part)
        draft.matchesAny = true
        let applied = draft.applied(to: ListNarrowing())
        #expect(applied.showsParts)
        #expect(applied.matchesAny)
        #expect(applied.conditions.map(\.field) == [.tag, .tag])
    }

    @Test func leavingPartsOutTakesOneOfTheTenConditions() {
        var draft = FilterDraft(ListNarrowing(), offersParts: true)
        for _ in 0..<12 { draft.add() }
        #expect(draft.conditions.count == FilterDraft.mostConditions - 1)
        #expect(draft.conditionLimit == FilterDraft.mostConditions - 1)
        #expect(!draft.canAdd)

        draft.change(draft.conditions[0].id, to: .part)
        #expect(draft.conditionLimit == FilterDraft.mostConditions)
        #expect(draft.canAdd)
        draft.add()
        #expect(draft.conditions.count == FilterDraft.mostConditions)
        #expect(!draft.canAdd)
        #expect(draft.fields(for: draft.conditions[0].id) == [.part])
        draft.change(draft.conditions[0].id, to: .tag)
        #expect(draft.conditions[0].field == .part)
    }
}

struct ListLayoutTests {
    @Test func aColumnTurnsOnAndOffAndKeepsItsPlace() {
        let layout = ListLayout()
        let hidden = layout.toggling(.source)
        #expect(hidden.columns == [.type, .tier])
        #expect(hidden.toggling(.source).columns == [.type, .source, .tier])
    }

    @Test func eachMarfaKeepsItsOwnLayout() throws {
        let defaults = try ScratchDefaults.make("layout")
        var layout = ListLayout()
        layout.groupsByDay = false
        layout.write("one", to: defaults)
        #expect(ListLayout.read("one", from: defaults) == layout)
        #expect(ListLayout.read("two", from: defaults) == ListLayout())
    }
}

struct DayGroupTests {
    let calendar = Calendar(identifier: .gregorian)
    let now = Date(timeIntervalSince1970: 1_780_000_000)

    func daysAgo(_ days: Int) -> Date { now.addingTimeInterval(TimeInterval(-days * 86_400)) }

    @Test func todayYesterdayEachDayOfTheWeekThenEarlier() {
        #expect(DayGroup(now, now: now, calendar: calendar) == .today)
        #expect(DayGroup(daysAgo(1), now: now, calendar: calendar) == .yesterday)
        #expect(DayGroup(daysAgo(2), now: now, calendar: calendar) == .day(calendar.startOfDay(for: daysAgo(2))))
        #expect(DayGroup(daysAgo(6), now: now, calendar: calendar) == .day(calendar.startOfDay(for: daysAgo(6))))
        #expect(DayGroup(daysAgo(7), now: now, calendar: calendar) == .earlier)
    }

    @Test func aDateAheadOfNowIsToday() {
        #expect(DayGroup(now.addingTimeInterval(86_400), now: now, calendar: calendar) == .today)
    }

    @MainActor @Test func onlyTheFirstRowOfEachDayHasAHeading() async throws {
        let now = Date()
        let rows = [
            ItemRow.make("a", updated: now), ItemRow.make("b", updated: now),
            ItemRow.make("c", updated: now.addingTimeInterval(-86_400 * 30)),
        ]
        let rig = try Rig(world: rows)
        rig.model.page.now = { now }
        rig.model.sync()
        let listing = try #require(rig.model.page.listing)
        listing.prefetch(0..<3)
        #expect(rig.model.page.dayGroup(startingAt: 0, in: listing) == .today)
        #expect(rig.model.page.dayGroup(startingAt: 1, in: listing) == nil)
        #expect(rig.model.page.dayGroup(startingAt: 2, in: listing) == .earlier)
        var layout = rig.model.page.layout
        layout.groupsByDay = false
        rig.model.page.setLayout(layout)
        #expect(rig.model.page.dayGroup(startingAt: 0, in: listing) == nil)
    }
}

@MainActor
struct GalleryLineTests {
    private func rig(_ ages: [Int], now: Date) throws -> (ShellModel, any ItemListing) {
        let rows = ages.enumerated().map { index, days in
            ItemRow.make("r\(index)", updated: now.addingTimeInterval(-86_400 * Double(days)))
        }
        let rig = try Rig(world: rows)
        rig.model.page.now = { now }
        rig.model.sync()
        let listing = try #require(rig.model.page.listing)
        listing.prefetch(0..<rows.count)
        return (rig.model, listing)
    }

    /// Finds the days in each line as the gallery draws it, from the top.
    private func draw(_ model: ShellModel) {
        var line = 0
        while line < model.page.lines(model.page.galleryGrid).lineCount {
            let items = model.page.lines(model.page.galleryGrid).items(ofLine: line)
            if let start = model.page.unfoundDayStart(in: items) { model.page.foundDayStart(start) }
            line += 1
        }
    }

    @Test func aDayThatStartsPartWayAlongALineStartsTheNextLine() throws {
        let now = Date()
        // Three today, then two yesterday, then three from a month ago, in lines of five.
        let (model, listing) = try rig([0, 0, 0, 1, 1, 30, 30, 30], now: now)
        let columns = model.page.galleryColumns
        #expect(columns == 5)
        #expect(model.page.unfoundDayStart(in: 0..<5) == 3)
        draw(model)
        let lines = model.page.lines(model.page.galleryGrid)
        #expect((0..<lines.lineCount).map(lines.items(ofLine:)) == [0..<3, 3..<5, 5..<8])
        #expect([0, 3, 5].map { model.page.dayGroup(startingAt: $0, in: listing) } == [.today, .yesterday, .earlier])
    }

    @Test func aLineThatContinuesADayStaysWholeAndAnUngroupedGalleryHasEvenLines() throws {
        let now = Date()
        let (model, _) = try rig([0, 0, 0, 0, 0, 0, 0, 1], now: now)
        draw(model)
        #expect(model.page.lines(model.page.galleryGrid).items(ofLine: 1) == 5..<7)
        #expect(model.page.lines(model.page.galleryGrid).items(ofLine: 2) == 7..<8)
        var layout = model.page.layout
        layout.groupsByDay = false
        model.page.setLayout(layout)
        #expect(model.page.lines(model.page.galleryGrid).lineCount == 2)
        #expect(model.page.lines(.list).lineCount == 8)
    }

    @Test func aDayFoundAtAnItemNoLongerThereIsForgotten() throws {
        let now = Date()
        let (model, _) = try rig([0, 0, 1, 1], now: now)
        model.page.foundDayStart(2)
        #expect(model.page.lines(model.page.galleryGrid).items(ofLine: 0) == 0..<2)
        model.page.setNarrowing(ListNarrowing(sort: .edited, ascending: true))
        #expect(
            model.page.lines(model.page.galleryGrid).items(ofLine: 0) == 0..<4, "A new order forgets the days found.")
    }
}

@MainActor
struct BinGroupingTests {
    @Test func theBinGroupsByTheDateItShowsWhichIsWhenItWasDeleted() async throws {
        let now = Date()
        let day: TimeInterval = 86_400
        var old = ItemRow.make("old", state: .trashed, updated: now)
        old.created = now.addingTimeInterval(-day * 30)
        var recent = ItemRow.make("recent", state: .trashed, updated: now)
        recent.created = now.addingTimeInterval(-day * 40)
        let rig = try Rig(world: [old, recent], place: .bin)
        rig.model.page.now = { now }
        rig.model.sync()
        let listing = try #require(rig.model.page.listing as? FakeListing)
        listing.rows = [old, recent]
        listing.prefetch(0..<2)
        #expect(rig.model.page.dayGroup(startingAt: 0, in: listing) == .today)
        #expect(rig.model.page.dayGroup(startingAt: 1, in: listing) == nil)
    }
}

struct FilterTypingTests {
    @Test func aChangeOnlyInATypedValueIsTyping() {
        let before = FilterDraft(ListNarrowing(tags: ["a"]))
        var after = before
        after.conditions[0].value = "ab"
        #expect(after.isTyping(since: before))
    }

    @Test @MainActor func onlyAValueTypedIntoAFieldWaitsForAPause() throws {
        let model = try Rig(place: .library).model
        let before = FilterDraft(ListNarrowing(tags: ["a"]))
        var typed = before
        typed.conditions[0].value = "ab"
        #expect(model.marfa.catalog.tags.isEmpty)
        #expect(typed.typesFreely(since: before, catalog: model.marfa.catalog))
        var picked = before
        picked.conditions[0] = FilterCondition(id: before.conditions[0].id, field: .tier, value: "library")
        var repicked = picked
        repicked.conditions[0].value = "feed"
        #expect(!repicked.typesFreely(since: picked, catalog: model.marfa.catalog))
    }

    @Test func aChangeOfFieldOperatorOrNumberOfConditionsIsNotTyping() {
        let before = FilterDraft(ListNarrowing(tags: ["a"]))
        var added = before
        added.add()
        #expect(!added.isTyping(since: before))
        var other = before
        other.conditions[0] = FilterCondition(id: other.conditions[0].id, field: .type, value: "a")
        #expect(!other.isTyping(since: before))
        var any = before
        any.matchesAny.toggle()
        #expect(!any.isTyping(since: before))
        #expect(!before.isTyping(since: before))
    }
}

@MainActor
struct DisplayChoicesTests {
    @Test func homeOffersOnlyWhereItemsOpen() throws {
        let choices = DisplayChoices(model: try Rig(place: .home).model)
        #expect(!choices.showsLayout && !choices.showsOrder && !choices.showsColumns)
        #expect(!choices.showsGrouping && !choices.showsArchived)
    }

    @Test func theBinHasNoColumnOrOrderChoiceAndNoArchivedItems() throws {
        let choices = DisplayChoices(model: try Rig(place: .bin).model)
        #expect(!choices.showsColumns && !choices.showsArchived && !choices.showsOrder)
        #expect(choices.showsGrouping && choices.showsLayout)
    }

    @Test func theCollectionsListAndAGalleryHaveNoColumnChoice() throws {
        #expect(!DisplayChoices(model: try Rig(place: .type(BarPlace.collectionType)).model).showsColumns)
        let rig = try Rig(place: .library)
        #expect(DisplayChoices(model: rig.model).showsColumns)
        rig.model.page.display = .gallery
        #expect(!DisplayChoices(model: rig.model).showsColumns)
    }

    @Test func aCollectionsPageChoosesColumnsAndNeitherItNorTheCollectionsListGroupsByDay() throws {
        let collection = DisplayChoices(model: try Rig(place: .collection("c1")).model)
        #expect(collection.showsColumns, "A collection's rows follow the chosen columns.")
        #expect(!collection.showsGrouping)
        #expect(collection.showsArchived && collection.showsOrder)

        let rig = try Rig(place: .type(BarPlace.collectionType))
        #expect(!DisplayChoices(model: rig.model).showsGrouping)
        rig.model.page.display = .gallery
        #expect(!DisplayChoices(model: rig.model).showsGrouping)

        #expect(DisplayChoices(model: try Rig(place: .type("core.note")).model).showsGrouping)
    }
}

struct TimeOfDayTests {
    @Test func theTimeOfDayIsTwentyFourHour() {
        let calendar = Calendar(identifier: .gregorian)
        let date = calendar.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 15, minute: 7)) ?? .now
        #expect(ShellDates.timeOfDay(date, calendar: calendar, locale: Locale(identifier: "en_GB")) == "15:07")
        #expect(ShellDates.timeOfDay(date, calendar: calendar, locale: Locale(identifier: "en_US")) == "3:07\u{202F}PM")
    }
}

@MainActor
struct BarPlaceTests {
    @Test func everyListThatIsNotAViewOrACollectionIsUnderItems() {
        for place: Place in [.allItems, .library, .feed, .type("core.note"), .tag("a"), .bin] {
            #expect(BarPlace(place) == .items)
        }
        #expect(BarPlace(.home) == .home)
        #expect(BarPlace(.view("v")) == .views)
        #expect(BarPlace(.views) == .views)
        #expect(BarPlace(.collection("c")) == .collections)
        #expect(BarPlace(.type(BarPlace.collectionType)) == .collections)
        #expect(BarPlace(.yourMarfa(.overview)) == nil)
    }

    @Test func viewsGoesToViewsItselfUntilThereIsAView() throws {
        let rig = try Rig()
        #expect(BarPlace.views.destination(in: rig.model) == .views)
        #expect(BarPlace.items.destination(in: rig.model) == .allItems)
        #expect(BarPlace.collections.destination(in: rig.model) == .type(BarPlace.collectionType))
    }
}

@MainActor
struct RowColumnsTests {
    @Test func theColumnsFollowThePlaceAndTheLayout() throws {
        #expect(RowColumns(model: try Rig(place: .allItems).model).shown == [.type, .source, .tier, .time])
        #expect(RowColumns(model: try Rig(place: .bin).model).shown == [.type, .deleted])
        #expect(RowColumns(model: try Rig(place: .type(BarPlace.collectionType)).model).shown == [.count, .time])
        let rig = try Rig(place: .library)
        rig.model.page.setLayout(rig.model.page.layout.toggling(.tier).toggling(.type))
        #expect(RowColumns(model: rig.model).shown == [.source, .time])
    }

    @Test func columnsLeaveByRoomSourceThenTypeThenTier() {
        let all: [RowColumns.Column] = [.type, .source, .tier, .time]
        func kept(_ width: CGFloat) -> [RowColumns.Column] { RowColumns.fitting(all, rowWidth: width) }
        #expect(kept(1200) == all)
        // The name's 320 plus the icon, the edges, the gaps and the columns: 850 with all four, 676 without Source,
        // 538 without Type.
        #expect(kept(850) == all)
        #expect(kept(849) == [.type, .tier, .time])
        #expect(kept(676) == [.type, .tier, .time])
        #expect(kept(675) == [.tier, .time])
        #expect(kept(538) == [.tier, .time])
        #expect(kept(537) == [.time])
        #expect(RowColumns.nameRoom(kept(300), rowWidth: 300) < PartSize.nameMinimum)
        for width in stride(from: CGFloat(300), through: 1200, by: 25) {
            let shown = kept(width)
            #expect(shown.last == .time)
            #expect(shown.count == 1 || RowColumns.nameRoom(shown, rowWidth: width) >= PartSize.nameMinimum)
        }
    }

    @Test func theBinAndCollectionsKeepTheirOwnColumns() {
        #expect(RowColumns.fitting([.type, .deleted], rowWidth: 400) == [.deleted])
        #expect(RowColumns.fitting([.count, .time], rowWidth: 300) == [.count, .time])
        #expect(RowColumns.width(.deleted) == ColumnWidth.source)
        #expect(RowColumns.width(.expires) == ColumnWidth.date)
    }
}
