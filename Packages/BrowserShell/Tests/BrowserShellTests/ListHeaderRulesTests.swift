import BrowserCore
import Foundation
import Marfa
import Testing

@testable import BrowserShell

struct ListHeaderRulesTests {
    private let types = [
        TypeEntry(id: "core.note", label: "Note", plural: "Notes"),
        TypeEntry(id: "core.task", label: "Task", plural: "Tasks"),
    ]

    @Test func anEmptyListShowsOnlyTheAllTab() {
        #expect(ListHeaderRules.typeTabs(types, itemCount: 0, isNarrowed: false).isEmpty)
    }

    @Test func aListWithItemsShowsEveryTypeTab() {
        #expect(ListHeaderRules.typeTabs(types, itemCount: 3, isNarrowed: false) == types)
    }

    @Test func aNarrowedListKeepsItsTabsSoThePersonCanSwitchType() {
        #expect(ListHeaderRules.typeTabs(types, itemCount: 0, isNarrowed: true) == types)
    }

    @Test func aTypeWithNoItemsIsNotShownOnceTheCountsAreKnownUnlessItIsChosen() {
        let counts = ["core.note": 3, "core.task": 0]
        #expect(ListHeaderRules.typeTabs(types, itemCount: 3, isNarrowed: false, counts: counts) == [types[0]])
        #expect(
            ListHeaderRules.typeTabs(types, itemCount: 3, isNarrowed: true, counts: counts, chosen: "core.task")
                == types)
        #expect(ListHeaderRules.typeTabs(types, itemCount: 3, isNarrowed: false, counts: nil) == types)
    }

    @Test func aFoldedListLosesItsTabsOnlyWhereThePlaceHasThem() {
        for place in [Place.allItems, .library, .feed, .tag("a"), .view("v"), .collection("c"), .type("core.note")] {
            #expect(ListHeaderRules.foldsToTitle(place, besideItem: true))
            #expect(!ListHeaderRules.foldsToTitle(place, besideItem: false))
        }
        for place in [Place.bin, .home, .yourMarfa(.overview)] {
            #expect(!ListHeaderRules.foldsToTitle(place, besideItem: true))
        }
    }

    @Test func aFoldedCollectionOrTypeGoesUpToItsKind() {
        #expect(ListHeaderRules.parent(of: .collection("c")) == .type(BarPlace.collectionType))
        #expect(ListHeaderRules.parent(of: .type("core.note")) == .allItems)
        #expect(ListHeaderRules.parent(of: .type(BarPlace.collectionType)) == nil)
        #expect(ListHeaderRules.parent(of: .allItems) == nil)
    }

    // MARK: What a title counts

    @MainActor private func listing(
        rows count: Int, hasMore: Bool = false, completeness: Completeness = .complete
    ) -> FakeListing {
        let listing = FakeListing(rows: (0..<count).map { .make("i\($0)") })
        listing.hasMore = hasMore
        listing.completeness = completeness
        return listing
    }

    @MainActor @Test func aListThatIsStillFillingHasNoTotal() {
        #expect(listing(rows: 40, completeness: .partial).total == nil)
        #expect(listing(rows: 40, completeness: .complete).total == 40)
    }

    @MainActor @Test func aListWithMoreToReadHasNoTotal() {
        #expect(listing(rows: 30, hasMore: true).total == nil)
    }

    @MainActor @Test func theAllTabCountsOnlyWhatIsKnown() {
        let paged = listing(rows: 30, hasMore: true)
        #expect(ListHeaderRules.allCount(counted: nil, chosen: nil, total: paged.total) == nil)
        #expect(ListHeaderRules.allCount(counted: 90, chosen: nil, total: paged.total) == 90)
        let whole = listing(rows: 30)
        #expect(ListHeaderRules.allCount(counted: nil, chosen: nil, total: whole.total) == 30)
        #expect(ListHeaderRules.allCount(counted: nil, chosen: "core.note", total: whole.total) == nil)
    }

    @MainActor @Test func theChosenTypeTabCountsOnlyWhatIsKnown() {
        let paged = listing(rows: 30, hasMore: true)
        #expect(ListHeaderRules.typeCount(of: "core.note", counts: nil, chosen: "core.note", total: paged.total) == nil)
        let whole = listing(rows: 30)
        #expect(ListHeaderRules.typeCount(of: "core.note", counts: nil, chosen: "core.note", total: whole.total) == 30)
        #expect(ListHeaderRules.typeCount(of: "core.task", counts: nil, chosen: "core.note", total: whole.total) == nil)
        #expect(ListHeaderRules.typeCount(of: "core.task", counts: ["core.note": 4], chosen: nil, total: nil) == 0)
    }

    @MainActor @Test func aCollectionNamesItsItemsOnlyWhenTheListKnowsHowManyThereAre() {
        #expect(ListHeaderRules.collectionCount(total: listing(rows: 30, hasMore: true).total) == nil)
        #expect(ListHeaderRules.collectionCount(total: listing(rows: 40, completeness: .partial).total) == nil)
        #expect(ListHeaderRules.collectionCount(total: listing(rows: 30).total) == Words.itemCount(30))
    }
}
