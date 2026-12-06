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

    @Test func aFoldedListLosesItsTabsOnlyWhereThePlaceHasThem() {
        for place in [Place.allItems, .library, .feed, .tag("a"), .view("v")] {
            #expect(ListHeaderRules.foldsToTitle(place, besideItem: true))
            #expect(!ListHeaderRules.foldsToTitle(place, besideItem: false))
        }
        for place in [Place.bin, .collection("c"), .type("core.note"), .home] {
            #expect(!ListHeaderRules.foldsToTitle(place, besideItem: true))
        }
    }
}
