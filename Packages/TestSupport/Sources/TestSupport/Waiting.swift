import Foundation
import Observation
import Testing

/// Waits until `condition` holds, polling, and says whether it did before `timeout`.
///
/// The limit counts only the time the wait had its turns on the main actor. The tests run side by side there, and one
/// that holds the main actor up holds up the work `condition` waits for as much as the wait itself: counting the stall
/// would end the wait with that work a few turns from done.
///
/// Use it as `#expect(await eventually { … })` where a missed wait is the result under test, and `reach` otherwise.
@MainActor
public func eventually(timeout: Duration = .seconds(10), _ condition: @MainActor () -> Bool) async -> Bool {
    let poll = Duration.milliseconds(10)
    var left = timeout
    while left > .zero, !Task.isCancelled {
        if condition() { return true }
        let asleep = ContinuousClock.now
        try? await Task.sleep(for: poll)
        left -= min(ContinuousClock.now - asleep, poll * 5)
    }
    return condition()
}

/// Waits as `eventually` does, and fails the test, naming the line of the wait, when `condition` never holds.
@MainActor
public func reach(
    _ condition: @MainActor () -> Bool, sourceLocation: SourceLocation = #_sourceLocation
) async throws {
    let reached = await eventually(condition)
    try #require(
        reached, "The wait at \(sourceLocation.fileName):\(sourceLocation.line) never reached its condition.",
        sourceLocation: sourceLocation)
}

/// Waits until `condition` holds, looking again each time an observable value it reads changes.
///
/// It has no limit of its own: a condition that never holds ends when the test's time limit cancels it, so every test
/// that waits here has one.
///
/// `condition` must read an observable value before it reads anything else, because a condition that stops at its first
/// false part tracks only what it read, and a value that changes with no observable change goes unseen.
@MainActor
public func until(_ condition: @MainActor () -> Bool) async {
    while !condition(), !Task.isCancelled {
        let (changes, change) = AsyncStream.makeStream(of: Void.self)
        withObservationTracking({ _ = condition() }, onChange: { change.finish() })
        for await _ in changes {}
    }
}

/// A speed guard's limit: `local` on a developer's Mac, or `ci` on the CI runner, which is several times slower.
///
/// The CI workflow sets `CI` for the tests (`TEST_RUNNER_CI`, since `xcodebuild` passes on only variables with that
/// prefix).
public func speedLimit(_ local: Duration, ci: Duration) -> Duration {
    ProcessInfo.processInfo.environment["CI"] == nil ? local : ci
}
