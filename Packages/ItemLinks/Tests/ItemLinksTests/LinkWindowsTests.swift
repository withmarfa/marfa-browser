import BrowserCore
import Foundation
import Testing

@testable import ItemLinks

@MainActor
struct LinkWindowsTests {
    private let everything: Set<String> = ["*"]
    private let nothing: Set<String> = []

    @Test func aWindowTheOrderHasNotSeenAllowsLinksAndDoesNotPreferThem() {
        let windows = LinkWindows()
        let events = windows.events(for: UUID())
        #expect(events.allowing == everything)
        #expect(events.preferring == nothing)
    }

    @Test func onlyTheWindowUsedLastPrefersLinks() {
        let windows = LinkWindows()
        let first = UUID()
        let second = UUID()
        windows.order.appeared(first, active: true)
        windows.order.appeared(second, active: true)
        #expect(windows.events(for: second).preferring == everything)
        #expect(windows.events(for: first).preferring == nothing)
        #expect(windows.events(for: first).allowing == everything)

        windows.order.activated(first)
        #expect(windows.events(for: first).preferring == everything)
        #expect(windows.events(for: second).preferring == nothing)
    }

    @Test func closingTheWindowUsedLastHandsLinksToTheOneBefore() {
        let windows = LinkWindows()
        let first = UUID()
        let second = UUID()
        windows.order.appeared(first, active: true)
        windows.order.appeared(second, active: true)
        windows.order.closed(second)
        #expect(windows.events(for: first).preferring == everything)
        #expect(windows.events(for: second).preferring == nothing)
    }
}
