import BrowserCore
import Foundation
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
}
