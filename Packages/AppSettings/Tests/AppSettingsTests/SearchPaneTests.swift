import BrowserCore
import Foundation
import Testing

@testable import AppSettings

@MainActor
struct SearchPaneTests {
    @Test func searchIsAPaneOfItsOwnBeforeShortcuts() {
        #expect(SettingsPane.allCases == [.general, .account, .appearance, .editor, .search, .shortcuts])
        #expect(SettingsPane(stored: "search") == .search)
    }

    @Test func everyOrderAndScopeHasWords() {
        #expect(SearchOrder.allCases.allSatisfy { !$0.title.isEmpty })
        #expect(SearchScope.allCases.allSatisfy { !$0.title.isEmpty })
        #expect(Set(SearchOrder.allCases.map(\.title)).count == SearchOrder.allCases.count)
    }

    @Test func theCountIsTheOpenMarfasOwnAndClearForgetsOnlyThem() {
        let scratch = ScratchDefaults()
        defer { scratch.remove() }
        let mine = RecentItems(instanceID: "a", defaults: scratch.defaults)
        let other = RecentItems(instanceID: "b", defaults: scratch.defaults)
        for id in ["1", "2", "3"] { mine.record(id) }
        other.record("9")
        let model = RecentlyOpenedModel(instanceID: { "a" }, defaults: scratch.defaults)
        #expect(model.count == nil)
        model.refresh()
        #expect(model.count == 3)
        #expect(model.canClear)
        model.clear()
        #expect(model.count == 0)
        #expect(!model.canClear)
        #expect(mine.ids.isEmpty)
        #expect(other.ids == ["9"])
    }

    @Test func aRecordMadeElsewhereShowsAtTheNextRead() {
        let scratch = ScratchDefaults()
        defer { scratch.remove() }
        let model = RecentlyOpenedModel(instanceID: { "a" }, defaults: scratch.defaults)
        model.refresh()
        #expect(model.count == 0)
        RecentItems(instanceID: "a", defaults: scratch.defaults).record("1")
        model.refresh()
        #expect(model.count == 1)
    }

    @Test func withNoMarfaOpenThereIsNoCountAndNothingToClear() {
        let scratch = ScratchDefaults()
        defer { scratch.remove() }
        RecentItems(instanceID: "a", defaults: scratch.defaults).record("1")
        let model = RecentlyOpenedModel(instanceID: { nil }, defaults: scratch.defaults)
        model.refresh()
        #expect(model.count == nil)
        #expect(!model.canClear)
        model.clear()
        #expect(RecentItems(instanceID: "a", defaults: scratch.defaults).count == 1)
    }

    @Test func reopeningWindowsHasItsWords() {
        #expect(!Words.reopenWindows.isEmpty)
        #expect(Words.itemCount(24).hasPrefix("24 "))
    }

    /// The count of recently opened items takes the catalog's plural rule, so one reads "1 item".
    @Test func oneRecentlyOpenedItemIsOneItem() {
        #expect(Words.itemCount(1) == "1 item")
        #expect(Words.itemCount(2) == "2 items")
    }
}
