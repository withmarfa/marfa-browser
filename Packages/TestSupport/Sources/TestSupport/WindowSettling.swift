import AppKit
import Testing

/// What AppKit does between two events: the update, layout and drawing of what changed.
@MainActor
public func pass(_ window: NSWindow) {
    window.layoutIfNeeded()
    window.displayIfNeeded()
}

/// `pass(_:)` for several windows.
@MainActor
public func pass(_ windows: [NSWindow]) {
    for window in windows { pass(window) }
}

/// Lets the windows' own tasks and AppKit's layout run, then waits until `reached` holds.
///
/// It fails, naming the line of the wait, when `reached` never holds. AppKit runs between the polls, so a condition
/// that needs a drawn window can hold.
@MainActor
public func settle(
    _ windows: [NSWindow], until reached: () -> Bool = { true }, sourceLocation: SourceLocation = #_sourceLocation
) async throws {
    // A pause: the first passes start the window's own tasks, which nothing reports as done.
    for _ in 0..<5 {
        pass(windows)
        try await Task.sleep(for: .milliseconds(20))
    }
    pass(windows)
    try await reach(
        {
            if reached() { return true }
            pass(windows)
            return false
        }, sourceLocation: sourceLocation)
}

/// `settle(_:until:)` for one window.
@MainActor
public func settle(
    _ window: NSWindow, until reached: () -> Bool = { true }, sourceLocation: SourceLocation = #_sourceLocation
) async throws {
    try await settle([window], until: reached, sourceLocation: sourceLocation)
}
