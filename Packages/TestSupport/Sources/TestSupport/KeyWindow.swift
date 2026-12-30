import AppKit
import Testing

/// A window that counts as key without being shown, as the window a person types in is.
///
/// A key press that nothing takes would play the alert sound. Here it is silent, and fails the test unless it was sent
/// through `leavingUntaken`. Only presses that arrive through `sendEvent(_:)` are watched.
public final class KeyWindow: NSWindow {
    private let chainEnd = ChainEnd()

    public override var isKeyWindow: Bool { true }
    public override var canBecomeKey: Bool { true }

    public override func sendEvent(_ event: NSEvent) {
        // Others join the chain after the window, so the last responder is looked for at each press.
        if event.type == .keyDown {
            var last: NSResponder = self
            while let next = last.nextResponder { last = next }
            if last !== chainEnd { last.nextResponder = chainEnd }
        }
        super.sendEvent(event)
    }

    /// Runs `presses`, of which exactly `count` key presses are to be taken by nothing.
    public func leavingUntaken(_ count: Int, sourceLocation: SourceLocation = #_sourceLocation, _ presses: () -> Void) {
        let before = chainEnd.untaken
        chainEnd.isExpected = true
        defer { chainEnd.isExpected = false }
        presses()
        #expect(chainEnd.untaken - before == count, "key presses nothing took", sourceLocation: sourceLocation)
    }
}

private final class ChainEnd: NSResponder {
    var untaken = 0
    var isExpected = false

    override func keyDown(with event: NSEvent) {
        untaken += 1
        guard !isExpected else { return }
        Issue.record("Nothing took the key with code \(event.keyCode), so the Mac would play the alert sound.")
    }
}
