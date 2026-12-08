import AppKit
import Testing

@testable import BrowserCore

@MainActor
struct BrowserWindowsTests {
    private func makeWindow() -> NSWindow {
        let frame = NSRect(x: 0, y: 0, width: 100, height: 100)
        let window = NSWindow(contentRect: frame, styleMask: [.titled, .closable], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        return window
    }

    @Test func onlyAddedWindowsAreBrowserWindows() {
        let windows = BrowserWindows()
        let browser = makeWindow()
        let item = makeWindow()
        windows.add(browser)
        #expect(windows.window(ordered: [item, browser]) === browser)
        #expect(windows.window(ordered: [item]) === browser)
    }

    @Test func aBrowserWindowNeverJoinsWindowTabs() {
        let windows = BrowserWindows()
        let browser = makeWindow()
        windows.add(browser)
        #expect(browser.tabbingMode == .disallowed)
        #expect(makeWindow().tabbingMode != .disallowed)
    }

    @Test func theFrontMostBrowserWindowWins() {
        let windows = BrowserWindows()
        let first = makeWindow()
        let second = makeWindow()
        windows.add(first)
        windows.add(second)
        #expect(windows.window(ordered: [second, first]) === second)
    }

    @Test func noBrowserWindowMeansNone() {
        let windows = BrowserWindows()
        #expect(windows.window(ordered: [makeWindow()]) == nil)
    }

    @Test func aClosedWindowLeavesTheList() {
        let windows = BrowserWindows()
        let browser = makeWindow()
        windows.add(browser)
        windows.add(browser)
        NotificationCenter.default.post(name: NSWindow.willCloseNotification, object: browser)
        #expect(windows.window(ordered: [browser]) == nil)
    }
}
