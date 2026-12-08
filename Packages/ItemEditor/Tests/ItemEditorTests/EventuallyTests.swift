import Foundation
import Testing

/// The wait every suite here leans on.
@MainActor
struct EventuallyTests {
    /// A wait goes on past a stall for the turns the work it waits for still needs.
    ///
    /// The tests run side by side on the main actor, so one of them can hold it up past another's limit. The work the
    /// other waits for is held up as much as its wait.
    @Test func aStallLongerThanTheLimitLeavesTheWaitTimeForTheWorkItHeldUp() async {
        // The work takes three turns: the first before the stall, the second just after it, the third after the wait
        // has woken from the stall past its limit.
        var turns = 0
        Task {
            for _ in 0..<3 {
                turns += 1
                await Task.yield()
            }
        }
        Task { holdUpTheMainActor(seconds: 0.3) }

        #expect(await eventually(timeout: .milliseconds(200)) { turns == 3 })
    }

    @Test func aConditionThatNeverHoldsEndsTheWait() async {
        #expect(await !eventually(timeout: .milliseconds(100)) { false })
    }
}

/// Keeps the main actor without giving it up, as a test doing heavy work on it does.
@MainActor
private func holdUpTheMainActor(seconds: TimeInterval) {
    Thread.sleep(forTimeInterval: seconds)
}
