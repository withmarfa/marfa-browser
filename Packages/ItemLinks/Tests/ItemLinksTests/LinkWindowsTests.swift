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

    @Test func theOnlyWindowPrefersLinksOnceActive() {
        let windows = LinkWindows()
        let only = UUID()
        windows.appeared(only)
        #expect(windows.events(for: only) == LinkWindows.Events(preferring: everything, allowing: everything))
    }

    @Test func onlyTheWindowUsedLastPrefersLinks() {
        let windows = LinkWindows()
        let first = UUID()
        let second = UUID()
        windows.appeared(first)
        windows.appeared(second)
        windows.activated(first)
        windows.activated(second)
        #expect(windows.events(for: second).preferring == everything)
        #expect(windows.events(for: first).preferring == nothing)
        #expect(windows.events(for: first).allowing == everything)

        windows.activated(first)
        #expect(windows.events(for: first).preferring == everything)
        #expect(windows.events(for: second).preferring == nothing)
    }

    @Test func activatingAWindowTwiceLeavesOneEntry() {
        let windows = LinkWindows()
        let first = UUID()
        let second = UUID()
        windows.activated(first)
        windows.activated(second)
        windows.activated(second)
        windows.closed(second)
        #expect(windows.events(for: first).preferring == everything)
    }

    @Test func aWindowThatAppearsBehindDoesNotTakeOverTheOneInUse() {
        let windows = LinkWindows()
        let inUse = UUID()
        let restored = UUID()
        windows.activated(inUse)
        windows.appeared(restored)
        #expect(windows.events(for: inUse).preferring == everything)
        #expect(windows.events(for: restored).preferring == nothing)
    }

    @Test func appearingAgainDoesNotMoveAWindowThatIsKnown() {
        let windows = LinkWindows()
        let first = UUID()
        let second = UUID()
        windows.activated(first)
        windows.activated(second)
        windows.appeared(first)
        #expect(windows.events(for: second).preferring == everything)
    }

    @Test func closingTheWindowUsedLastHandsLinksToTheOneBefore() {
        let windows = LinkWindows()
        let first = UUID()
        let second = UUID()
        windows.activated(first)
        windows.activated(second)
        windows.closed(second)
        #expect(windows.events(for: first).preferring == everything)
        #expect(windows.events(for: second).preferring == nothing)
    }

    @Test func noWindowPrefersLinksOnceAllHaveClosed() {
        let windows = LinkWindows()
        let only = UUID()
        windows.activated(only)
        windows.closed(only)
        #expect(windows.events(for: only).preferring == nothing)
    }
}
