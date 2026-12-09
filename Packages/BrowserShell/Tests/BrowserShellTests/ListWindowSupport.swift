import AppKit
import BrowserCore
import BrowserDesign
import SwiftUI
import Testing

@testable import BrowserShell

/// A window that counts as key without being shown, as the window a person types in is.
final class ListKeyWindow: NSWindow {
    override var isKeyWindow: Bool { true }
    override var canBecomeKey: Bool { true }
}

/// A browser window made and never shown, driven as AppKit drives one: each event follows one display pass.
@MainActor
struct ListWindow {
    let window: NSWindow

    init(
        _ rig: Rig, size: NSSize = NSSize(width: 1440, height: 900), bar: WindowBar = .standard,
        homeAttention: @escaping @MainActor () -> AnyView = { AnyView(EmptyView()) },
        alongside: AnyView = AnyView(EmptyView()), textSize: CGFloat = TextStyle.baseSize
    ) {
        let window = ListKeyWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(
            rootView: ShellWindow(model: rig.model, homeAttention: homeAttention)
                .environment(\.windowBar, bar)
                .interfaceTextSize(textSize)
                .background(alongside))
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: window)
        self.window = window
    }

    func close() { window.close() }

    /// What AppKit does between two events: the update, layout and drawing of what changed.
    func pass() {
        window.layoutIfNeeded()
        window.displayIfNeeded()
    }

    /// Lets the window's tasks and AppKit's layout run, then waits until `reached` holds.
    func settle(until reached: () -> Bool = { true }) async throws {
        for _ in 0..<5 {
            pass()
            try await Task.sleep(for: .milliseconds(20))
        }
        pass()
        try await reach {
            if reached() { return true }
            pass()
            return false
        }
    }

    /// Draws the window until `reached` holds, with no limit of its own.
    ///
    /// For what a busy machine can take long to draw: the test's time limit ends a wait that is never met. A list says
    /// which rows it shows only as it is drawn, so there is no event to wait on instead.
    func draw(until reached: () -> Bool) async throws {
        try await settle()
        while !reached() {
            pass()
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    func press(_ characters: String, _ flags: NSEvent.ModifierFlags = [], code: UInt16 = 0) {
        pass()
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            guard
                let event = NSEvent.keyEvent(
                    with: type, location: .zero, modifierFlags: flags,
                    timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: window.windowNumber, context: nil, characters: characters,
                    charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)
            else { continue }
            if type == .keyDown, flags.contains(.command), window.performKeyEquivalent(with: event) { continue }
            window.sendEvent(event)
        }
    }

    /// The system's key codes for the keys a list answers.
    enum Key {
        static let up: (String, UInt16) = (String(UnicodeScalar(NSUpArrowFunctionKey)!), 126)
        static let down: (String, UInt16) = (String(UnicodeScalar(NSDownArrowFunctionKey)!), 125)
        static let left: (String, UInt16) = (String(UnicodeScalar(NSLeftArrowFunctionKey)!), 123)
        static let right: (String, UInt16) = (String(UnicodeScalar(NSRightArrowFunctionKey)!), 124)
        static let home: (String, UInt16) = (String(UnicodeScalar(NSHomeFunctionKey)!), 115)
        static let end: (String, UInt16) = (String(UnicodeScalar(NSEndFunctionKey)!), 119)
        static let pageUp: (String, UInt16) = (String(UnicodeScalar(NSPageUpFunctionKey)!), 116)
        static let pageDown: (String, UInt16) = (String(UnicodeScalar(NSPageDownFunctionKey)!), 121)
        static let escape: (String, UInt16) = ("\u{1B}", 53)
        static let `return`: (String, UInt16) = ("\r", 36)
    }

    func press(_ key: (String, UInt16), _ flags: NSEvent.ModifierFlags = []) {
        press(key.0, flags, code: key.1)
    }

    /// The scroll views in the window, deepest last.
    var scrollViews: [NSScrollView] {
        func find(in view: NSView) -> [NSScrollView] {
            ((view as? NSScrollView).map { [$0] } ?? []) + view.subviews.flatMap(find(in:))
        }
        return window.contentView.map(find(in:)) ?? []
    }

    /// How far the list's scroll view is scrolled.
    var scrollOffset: CGFloat? {
        scrollViews.first.map { $0.contentView.bounds.origin.y }
    }
}
