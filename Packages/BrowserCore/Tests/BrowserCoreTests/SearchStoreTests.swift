import Foundation
import TestSupport
import Testing

@testable import BrowserCore

@MainActor
struct RecentItemsTests {
    private func scratch() throws -> ScratchDefaults {
        try ScratchDefaults.make("RecentItemsTests")
    }

    @Test func theNewestComesFirstAndAnItemOpenedAgainMovesToTheFront() throws {
        let defaults = try scratch()
        let recent = RecentItems(instanceID: "a", defaults: defaults)
        recent.record("1")
        recent.record("2")
        recent.record("3")
        recent.record("1")
        #expect(recent.ids == ["1", "3", "2"])
    }

    @Test func itKeepsFiftyAndNeverFewer() throws {
        let defaults = try scratch()
        let recent = RecentItems(instanceID: "a", defaults: defaults)
        for number in 1...60 { recent.record("\(number)") }
        #expect(recent.ids.count == RecentItems.mostLimit)
        #expect(recent.ids.first == "60")
        #expect(recent.ids.last == "11")
        recent.record("30")
        #expect(recent.ids.count == RecentItems.mostLimit)
        #expect(recent.ids.first == "30")
    }

    @Test func eachMarfaKeepsItsOwn() throws {
        let defaults = try scratch()
        let first = RecentItems(instanceID: "a", defaults: defaults)
        let second = RecentItems(instanceID: "b", defaults: defaults)
        first.record("1")
        second.record("9")
        #expect(first.ids == ["1"])
        #expect(second.ids == ["9"])
        second.clear()
        #expect(second.ids.isEmpty)
        #expect(first.ids == ["1"])
    }

    @Test func itCountsWhatItKeepsAndClearForgetsThem() throws {
        let defaults = try scratch()
        let recent = RecentItems(instanceID: "a", defaults: defaults)
        #expect(recent.count == 0)
        for id in ["1", "2", "2", "3", "4"] { recent.record(id) }
        #expect(recent.count == 4)
        recent.clear()
        #expect(recent.count == 0)
        #expect(RecentItems(instanceID: "a", defaults: defaults).count == 0)
    }

    @Test func everyWindowOfAMarfaReadsTheSame() throws {
        let defaults = try scratch()
        RecentItems(instanceID: "a", defaults: defaults).record("1")
        #expect(RecentItems(instanceID: "a", defaults: defaults).ids == ["1"])
    }
}

@MainActor
struct SearchPreferencesTests {
    @Test func theSearchChoicesStartAtTheirDefaultsAndPersist() throws {
        let defaults = try ScratchDefaults.make("SearchPreferencesTests")
        let first = AppPreferences(defaults: defaults)
        #expect(first.searchOrder == .bestMatch)
        #expect(first.searchScope == .libraryAndFeed)
        #expect(first.showsMatchingLine)
        first.searchOrder = .newestFirst
        first.searchScope = .library
        first.showsMatchingLine = false
        let second = AppPreferences(defaults: defaults)
        #expect(second.searchOrder == .newestFirst)
        #expect(second.searchScope == .library)
        #expect(!second.showsMatchingLine)
    }

    @Test func onlyBestMatchCanOrderResultsYet() {
        #expect(SearchOrder.allCases.filter(\.isAvailable) == [.bestMatch])
    }

    @Test func recentlyOpenedShowsUntilTurnedOff() throws {
        let defaults = try ScratchDefaults.make("SearchPreferencesTests")
        let first = AppPreferences(defaults: defaults)
        #expect(first.showsRecentlyOpened)
        first.showsRecentlyOpened = false
        #expect(!AppPreferences(defaults: defaults).showsRecentlyOpened)
    }
}

@MainActor
struct PaletteRequestTests {
    @Test func aRequestIsTakenOnce() {
        let hub = NavigationHub()
        hub.askForPalette(.items)
        #expect(hub.takePaletteRequest() == .items)
        #expect(hub.takePaletteRequest() == nil)
    }

    @Test func aCommandAskedOfABrowserWindowIsTakenOnce() {
        let hub = NavigationHub()
        hub.askToRun(.newItem)
        #expect(hub.takeCommandRequest() == .newItem)
        #expect(hub.takeCommandRequest() == nil)
    }

    @Test func aProblemToTellIsTakenOnce() {
        let hub = NavigationHub()
        hub.tell("Couldn’t add it.")
        #expect(hub.takeProblemRequest() == "Couldn’t add it.")
        #expect(hub.takeProblemRequest() == nil)
    }
}
