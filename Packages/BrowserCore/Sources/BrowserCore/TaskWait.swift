import Synchronization

/// Waits for a task or for a time limit, whichever comes first.
///
/// Every wait that guards a person's text on a close, a sign-out or a quit goes through here, so a fault fixed once is
/// fixed for all of them. The answer comes through a stream that holds only its first element, so a wait ends exactly
/// once however the task and the limit finish, even at the same moment.
///
/// None of these cancel the task they wait for: a task that outlasts the limit goes on running, as a save does that
/// settles after the person was told. A caller that cancels the waiting task does not end the wait early either, since
/// the wait guards text that must not be given up on because a task above it ended, unless it asks to
/// (`endsWhenCancelled`): a save whose outcome is read from the queue afterwards then reads it at once.
///
/// The timer and the task that hands on the value run on the caller's actor. A wait on the main actor then counts only
/// the time it had its turns there: when the main actor is busy, the limit waits its turn as the task's answer does, so
/// a busy Mac does not make a close, a quit or a title read give up sooner.
public enum TaskWait {
    /// The value of `task`, or `nil` once `limit` has passed without it, or, with `endsWhenCancelled`, once the calling
    /// task is cancelled.
    // periphery:ignore:parameters isolation - the default `#isolation` makes the call run on the caller's actor
    public static func value<Value: Sendable>(
        of task: Task<Value, Never>, within limit: Duration, endsWhenCancelled: Bool = false,
        isolation: isolated (any Actor)? = #isolation
    ) async -> Value? {
        await value(of: task, within: limit, endsWhenCancelled: endsWhenCancelled, sleeping: sleep)
    }

    /// The value of `task`, or `nil` once the calling task has been cancelled and `limit` has then passed without it.
    ///
    /// The limit does not start before the cancellation, so a wait that is never cancelled lasts as long as `task`.
    public static func value<Value: Sendable>(
        of task: Task<Value, Never>, limitOnceCancelled limit: Duration
    ) async -> Value? {
        await value(of: task, limitOnceCancelled: limit, sleeping: sleep)
    }

    typealias Sleep = @Sendable (Duration) async throws -> Void

    static let sleep: Sleep = { try await Task.sleep(for: $0) }

    private enum Answer<Value: Sendable>: Sendable {
        case value(Value)
        case limit
    }

    /// Where a timer that starts on cancellation stands.
    private enum Timer: Sendable {
        case waiting
        case running(Task<Void, Never>)
        case finished
    }

    static func value<Value: Sendable>(
        of task: Task<Value, Never>, within limit: Duration, endsWhenCancelled: Bool = false,
        sleeping: @escaping Sleep, isolation: isolated (any Actor)? = #isolation
    ) async -> Value? {
        let (answers, give) = AsyncStream<Answer<Value>>.makeStream(bufferingPolicy: .bufferingOldest(1))
        // Capturing `isolation` runs each task on the caller's actor.
        Task {
            _ = isolation
            give.yield(.value(await task.value))
        }
        let timer = Task {
            _ = isolation
            do { try await sleeping(limit) } catch { return }
            give.yield(.limit)
        }
        let first = await withTaskCancellationHandler {
            await firstAnswer(of: answers)
        } onCancel: {
            if endsWhenCancelled { give.yield(.limit) }
        }
        timer.cancel()
        give.finish()
        return first
    }

    static func value<Value: Sendable>(
        of task: Task<Value, Never>, limitOnceCancelled limit: Duration, sleeping: @escaping Sleep
    ) async -> Value? {
        let (answers, give) = AsyncStream<Answer<Value>>.makeStream(bufferingPolicy: .bufferingOldest(1))
        Task { give.yield(.value(await task.value)) }
        let timer = Mutex(Timer.waiting)
        let first = await withTaskCancellationHandler {
            await firstAnswer(of: answers)
        } onCancel: {
            timer.withLock { state in
                guard case .waiting = state else { return }
                state = .running(
                    Task {
                        do { try await sleeping(limit) } catch { return }
                        give.yield(.limit)
                    })
            }
        }
        timer.withLock { state in
            if case .running(let running) = state { running.cancel() }
            state = .finished
        }
        give.finish()
        return first
    }

    /// The first answer, read by a task of its own so that the caller's cancellation does not cut the wait short.
    private static func firstAnswer<Value: Sendable>(of answers: AsyncStream<Answer<Value>>) async -> Value? {
        let first = await Task {
            var iterator = answers.makeAsyncIterator()
            return await iterator.next()
        }.value
        if case .value(let value) = first { return value }
        return nil
    }
}
