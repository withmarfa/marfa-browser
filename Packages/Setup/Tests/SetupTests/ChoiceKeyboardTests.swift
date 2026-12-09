import AppKit
import SwiftUI
import Testing

@testable import Setup

/// The first step's two choices in a real window that is made but never shown: the keyboard is on the first row as the
/// step appears, the arrows move it between the rows, and Return chooses.
@MainActor @Suite(.serialized) struct ChoiceKeyboardTests {
    private func open() async -> (SetupFlow, NSWindow) {
        let flow = flow()
        flow.show(.setUp)
        let window = KeyWindow(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 700), styleMask: [.titled], backing: .buffered,
            defer: false)
        window.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: SetupStepView(flow: flow, browser: FakeBrowser().open))
        window.contentView = host
        for _ in 0..<10 {
            pass(window)
            try? await Task.sleep(for: .milliseconds(20))
        }
        return (flow, window)
    }

    private func pass(_ window: NSWindow) {
        window.layoutIfNeeded()
        window.displayIfNeeded()
    }

    private func press(_ characters: String, code: UInt16, in window: NSWindow) async {
        pass(window)
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            guard
                let event = NSEvent.keyEvent(
                    with: type, location: .zero, modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                    characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)
            else { continue }
            window.sendEvent(event)
        }
        try? await Task.sleep(for: .milliseconds(20))
        pass(window)
    }

    private static let down = String(UnicodeScalar(NSDownArrowFunctionKey) ?? " ")
    private static let up = String(UnicodeScalar(NSUpArrowFunctionKey) ?? " ")

    @Test func returnChoosesTheFirstRowAsTheStepAppears() async {
        let (flow, window) = await open()
        defer { window.close() }

        await press("\r", code: 36, in: window)

        #expect(flow.step == .thisMac)
    }

    @Test func spaceChoosesTheFirstRow() async {
        let (flow, window) = await open()
        defer { window.close() }

        await press(" ", code: 49, in: window)

        #expect(flow.step == .thisMac)
    }

    @Test func downMovesToTheSecondRowAndReturnChoosesIt() async {
        let (flow, window) = await open()
        defer { window.close() }

        await press(Self.down, code: 125, in: window)
        await press("\r", code: 36, in: window)

        #expect(flow.step == .claim)
    }

    @Test func upMovesBackToTheFirstRow() async {
        let (flow, window) = await open()
        defer { window.close() }

        await press(Self.down, code: 125, in: window)
        await press(Self.up, code: 126, in: window)
        await press("\r", code: 36, in: window)

        #expect(flow.step == .thisMac)
    }
}

private final class KeyWindow: NSWindow {
    override var isKeyWindow: Bool { true }
    override var canBecomeKey: Bool { true }
}
