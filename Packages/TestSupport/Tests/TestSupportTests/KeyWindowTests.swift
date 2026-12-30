import AppKit
import TestSupport
import Testing

@MainActor struct KeyWindowTests {
    @Test func aKeyNothingTakesFailsTheTestEvenPastAResponderThatJoinedTheWindow() throws {
        let window = KeyWindow(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let joined = NSResponder()
        window.nextResponder = joined
        let press = try #require(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                context: nil, characters: "s", charactersIgnoringModifiers: "s", isARepeat: false, keyCode: 1))

        withKnownIssue { window.sendEvent(press) }
        window.leavingUntaken(1) { window.sendEvent(press) }
    }
}
