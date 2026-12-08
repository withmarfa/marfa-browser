import AppKit
import SwiftUI
import Testing

@testable import BrowserDesign

/// The window's buttons in a real window, which is made but never shown.
@MainActor @Suite(.serialized) struct WindowButtonsTests {
    private struct Bar: View {
        @State private var room: CGFloat = 0

        var body: some View {
            Color.clear
                .frame(height: PartSize.bar)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .windowButtons(centredIn: PartSize.bar, room: $room)
        }
    }

    private func makeWindow() -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 900, height: 600),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.title = "Home"
        window.contentView = NSHostingView(rootView: Bar())
        return window
    }

    /// Lets the placement's own tasks and AppKit's layout run, then waits up to ten seconds for `reached`.
    private func settle(_ window: NSWindow, until reached: () -> Bool = { true }) async throws {
        for _ in 0..<5 {
            window.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(20))
        }
        window.layoutIfNeeded()
        let end = ContinuousClock.now + .seconds(10)
        while ContinuousClock.now < end, !reached() {
            try await Task.sleep(for: .milliseconds(10))
            window.layoutIfNeeded()
        }
    }

    private func isCentred(_ window: NSWindow) -> Bool {
        let middles = middles(in: window)
        return middles.count == 3 && middles.allSatisfy { abs($0 - PartSize.bar / 2) <= 1 }
    }

    /// How far the middle of each button is below the window's top.
    private func middles(in window: NSWindow) -> [CGFloat] {
        [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].compactMap { kind in
            guard let button = window.standardWindowButton(kind) else { return nil }
            return window.frame.height - button.convert(button.bounds, to: nil).midY
        }
    }

    private func expectCentred(_ window: NSWindow, sourceLocation: SourceLocation = #_sourceLocation) {
        let middles = middles(in: window)
        #expect(middles.count == 3, sourceLocation: sourceLocation)
        for middle in middles {
            #expect(abs(middle - PartSize.bar / 2) <= 1, "\(middles)", sourceLocation: sourceLocation)
        }
    }

    @Test func theButtonsSitInTheMiddleOfTheBar() async throws {
        let window = makeWindow()
        defer { window.close() }
        try await settle(window) { isCentred(window) }
        expectCentred(window)
    }

    @Test func theButtonsStayInTheMiddleWhenTheTitleChanges() async throws {
        let window = makeWindow()
        defer { window.close() }
        try await settle(window) { isCentred(window) }
        for title in ["All Items", "A long title for an item that has been opened", "Home"] {
            window.title = title
            try await settle(window) { isCentred(window) }
            expectCentred(window)
        }
    }

    @Test func nothingMovesOnceTheButtonsArePlaced() async throws {
        let window = makeWindow()
        defer { window.close() }
        try await settle(window) { isCentred(window) }
        window.title = "All Items"
        let views = [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].compactMap {
            window.standardWindowButton($0)
        }
        try await settle(window) { isCentred(window) }
        let frames = views.map(\.frame)
        var moves = 0
        let observers = views.map { view in
            NotificationCenter.default.addObserver(
                forName: NSView.frameDidChangeNotification, object: view, queue: nil
            ) { _ in
                MainActor.assumeIsolated { moves += 1 }
            }
        }
        defer { observers.forEach(NotificationCenter.default.removeObserver) }
        try await settle(window)
        try await settle(window)
        #expect(moves == 0)
        #expect(views.map(\.frame) == frames)
        expectCentred(window)
    }

    @Test func theButtonsStayInTheMiddleWhenTheAppearanceChanges() async throws {
        let window = makeWindow()
        defer { window.close() }
        try await settle(window) { isCentred(window) }
        for name in [NSAppearance.Name.darkAqua, .aqua] {
            window.appearance = NSAppearance(named: name)
            try await settle(window) { isCentred(window) }
            expectCentred(window)
        }
    }

    @Test func theButtonsGoBackWhenTheBarGoes() async throws {
        let window = makeWindow()
        defer { window.close() }
        try await settle(window) { isCentred(window) }
        window.contentView = NSView()
        try await settle(window) { middles(in: window).allSatisfy { $0 < PartSize.bar / 2 - 1 } }
        for middle in middles(in: window) {
            #expect(middle < PartSize.bar / 2 - 1)
        }
    }
}
