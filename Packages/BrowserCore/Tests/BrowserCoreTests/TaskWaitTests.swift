import Foundation
import Synchronization
import TestSupport
import Testing

@testable import BrowserCore

/// A task that finishes only when the test opens its gate.
private struct Gated {
    let task: Task<Int, Never>
    private let open: AsyncStream<Void>.Continuation

    init(answering value: Int = 7) {
        let (stream, open) = AsyncStream<Void>.makeStream()
        self.open = open
        task = Task {
            for await _ in stream {}
            return value
        }
    }

    func release() { open.finish() }
}

/// A sleep the test controls: it ends when told to, and records that it was cancelled instead.
private final class Sleeper: Sendable {
    private let started = Mutex(0)
    private let cancelled = Mutex(0)
    private let wake: AsyncStream<Void>
    private let waking: AsyncStream<Void>.Continuation
    private let begun: AsyncStream<Void>
    private let begin: AsyncStream<Void>.Continuation

    init() {
        (wake, waking) = AsyncStream.makeStream()
        (begun, begin) = AsyncStream.makeStream()
    }

    var sleep: TaskWait.Sleep {
        { [self] _ in
            started.withLock { $0 += 1 }
            begin.yield()
            await withTaskCancellationHandler {
                for await _ in wake {}
            } onCancel: {
                waking.finish()
            }
            if Task.isCancelled {
                cancelled.withLock { $0 += 1 }
                throw CancellationError()
            }
        }
    }

    var starts: Int { started.withLock { $0 } }
    var cancellations: Int { cancelled.withLock { $0 } }
    func ring() { waking.finish() }

    /// Waits up to five seconds for a sleep to be cancelled, so a timer left running fails a test, not hangs it.
    func waitForCancellation(sourceLocation: SourceLocation = #_sourceLocation) async {
        #expect(
            await eventually(timeout: .seconds(5)) { cancellations > 0 }, "No sleep was cancelled.",
            sourceLocation: sourceLocation)
    }
    func hasStarted() async { for await _ in begun { return } }
}

@Suite("Waiting for a task or a time limit")
struct TaskWaitTests {
    @Test("The task wins when it finishes before the limit")
    func taskWins() async {
        let sleeper = Sleeper()
        let gate = Gated()
        gate.release()
        let value = await TaskWait.value(of: gate.task, within: .seconds(3600), sleeping: sleeper.sleep)
        #expect(value == 7)
    }

    @Test("The limit wins when the task has not finished, and the task is left running")
    func limitWins() async {
        let sleeper = Sleeper()
        let gate = Gated()
        let waiting = Task { await TaskWait.value(of: gate.task, within: .seconds(3600), sleeping: sleeper.sleep) }
        await sleeper.hasStarted()
        sleeper.ring()
        #expect(await waiting.value == nil)
        #expect(!gate.task.isCancelled)
        gate.release()
        #expect(await gate.task.value == 7)
    }

    @Test("Both finishing at once answers once, with either")
    func both() async {
        let gate = Gated()
        gate.release()
        let value = await TaskWait.value(of: gate.task, within: .zero, sleeping: { _ in })
        #expect(value == 7 || value == nil)
    }

    @Test("A cancelled caller still waits for the task, and does not cancel it")
    func callerCancelled() async {
        let sleeper = Sleeper()
        let gate = Gated()
        let waiting = Task { await TaskWait.value(of: gate.task, within: .seconds(3600), sleeping: sleeper.sleep) }
        await sleeper.hasStarted()
        waiting.cancel()
        gate.release()
        #expect(await waiting.value == 7)
        #expect(!gate.task.isCancelled)
    }

    @Test("A caller that asks to end when cancelled gets no value at once, and the task goes on")
    func callerCancelledEndsTheWait() async {
        let sleeper = Sleeper()
        let gate = Gated()
        let waiting = Task {
            await TaskWait.value(
                of: gate.task, within: .seconds(3600), endsWhenCancelled: true, sleeping: sleeper.sleep)
        }
        await sleeper.hasStarted()
        waiting.cancel()
        // A wait that ignored the cancellation would answer with the task's value once this opens, not hang the run.
        let watchdog = Task {
            try? await Task.sleep(for: .seconds(5))
            gate.release()
        }
        #expect(await waiting.value == nil)
        watchdog.cancel()
        await sleeper.waitForCancellation()
        #expect(sleeper.cancellations == 1)
        #expect(!gate.task.isCancelled)
        gate.release()
    }

    @Test("On the main actor, the limit is reached on the main actor, so it waits its turn there")
    @MainActor func theLimitRunsOnTheCallersActor() async {
        let onMain = Mutex<Bool?>(nil)
        let gate = Gated()
        let answer = await TaskWait.value(
            of: gate.task, within: .zero,
            sleeping: { _ in onMain.withLock { $0 = pthread_main_np() != 0 } })
        #expect(answer == nil)
        #expect(onMain.withLock { $0 } == true)
        gate.release()
    }

    @Test("The timer is cancelled once the task has won")
    func timerCancelled() async {
        let sleeper = Sleeper()
        let gate = Gated()
        let waiting = Task { await TaskWait.value(of: gate.task, within: .seconds(3600), sleeping: sleeper.sleep) }
        await sleeper.hasStarted()
        gate.release()
        #expect(await waiting.value == 7)
        // The timer ends with the cancellation; a sleep left running would never ring.
        await sleeper.waitForCancellation()
        #expect(sleeper.cancellations == 1)
    }

    @Test("With the limit on cancellation, nothing times out before the caller is cancelled")
    func noLimitUntilCancelled() async {
        let sleeper = Sleeper()
        let gate = Gated()
        let waiting = Task {
            await TaskWait.value(of: gate.task, limitOnceCancelled: .seconds(3600), sleeping: sleeper.sleep)
        }
        for _ in 0..<50 { await Task.yield() }
        #expect(sleeper.starts == 0)
        gate.release()
        #expect(await waiting.value == 7)
        #expect(sleeper.starts == 0)
    }

    @Test("With the limit on cancellation, a cancelled caller gives up once the limit passes")
    func limitAfterCancel() async {
        let sleeper = Sleeper()
        let gate = Gated()
        let waiting = Task {
            await TaskWait.value(of: gate.task, limitOnceCancelled: .seconds(3600), sleeping: sleeper.sleep)
        }
        for _ in 0..<50 { await Task.yield() }
        waiting.cancel()
        await sleeper.hasStarted()
        sleeper.ring()
        #expect(await waiting.value == nil)
        #expect(!gate.task.isCancelled)
        gate.release()
    }

    @Test("With the limit on cancellation, a task that finishes first cancels the timer")
    func cancelledThenTaskWins() async {
        let sleeper = Sleeper()
        let gate = Gated()
        let waiting = Task {
            await TaskWait.value(of: gate.task, limitOnceCancelled: .seconds(3600), sleeping: sleeper.sleep)
        }
        for _ in 0..<50 { await Task.yield() }
        waiting.cancel()
        await sleeper.hasStarted()
        gate.release()
        #expect(await waiting.value == 7)
        await sleeper.waitForCancellation()
        #expect(sleeper.cancellations == 1)
    }
}
