import Foundation
import Testing

@testable import BrowserCore

@MainActor
struct WindowOrderTests {
    @Test(arguments: [true, false])
    func theOnlyWindowIsTheOneUsedLastWhicheverWayItAppeared(active: Bool) {
        let order = WindowOrder()
        let only = UUID()
        order.appeared(only, active: active)
        #expect(order.last == only)
    }

    @Test func aWindowThatAppearsActiveIsUsedLastAndOneThatAppearsInactiveGoesBehind() {
        let order = WindowOrder()
        let (used, newer, waiting) = (UUID(), UUID(), UUID())
        order.appeared(used, active: true)
        order.appeared(waiting, active: false)
        #expect(order.last == used)
        order.appeared(newer, active: true)
        #expect(order.last == newer)

        order.closed(newer)
        order.closed(used)
        #expect(order.last == waiting)
    }

    @Test func appearingInactiveAgainLeavesAListedWindowWhereItIs() {
        let order = WindowOrder()
        let (first, second) = (UUID(), UUID())
        order.appeared(first, active: true)
        order.appeared(second, active: true)
        order.appeared(first, active: false)
        #expect(order.last == second)
    }

    @Test func activatingAnOlderWindowMakesItTheOneUsedLast() {
        let order = WindowOrder()
        let (first, second) = (UUID(), UUID())
        order.appeared(first, active: true)
        order.appeared(second, active: true)
        order.activated(first)
        #expect(order.last == first)
        order.activated(first)
        order.closed(first)
        #expect(order.last == second)
    }

    @Test func closingTheLastWindowLeavesNoneAndClosingAnUnlistedOneDoesNothing() {
        let order = WindowOrder()
        let only = UUID()
        order.appeared(only, active: true)
        #expect(!order.closed(UUID()))
        #expect(order.last == only)
        #expect(order.closed(only))
        #expect(order.last == nil)
        #expect(!order.closed(only))
    }
}
