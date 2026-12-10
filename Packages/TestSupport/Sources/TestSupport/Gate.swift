import Dispatch
import Foundation
import Synchronization

/// A wait that ends only when the test opens it, so an answer comes before or after a time limit by the test's choice
/// rather than by which of two sleeps wakes first.
///
/// A task canceled while it waits goes on at once, as a real call does, and `wait()` answers `false`.
@MainActor
public final class Gate {
    private var waiting: [UUID: CheckedContinuation<Bool, Never>] = [:]

    /// Whether the test has opened the gate.
    public private(set) var opened = false

    /// How many callers have reached `wait()`, whether or not they still wait.
    public private(set) var arrivals = 0

    /// A gate can be made anywhere, such as in a fake that is not on the main actor.
    public nonisolated init() {}

    /// Waits until the gate opens, and answers whether it did: `false` when the task was canceled first.
    @discardableResult
    public func wait() async -> Bool {
        arrivals += 1
        guard !opened else { return true }
        let id = UUID()
        return await withTaskCancellationHandler {
            guard !Task.isCancelled else { return false }
            return await withCheckedContinuation { waiting[id] = $0 }
        } onCancel: {
            Task { @MainActor in self.waiting.removeValue(forKey: id)?.resume(returning: false) }
        }
    }

    public func open() {
        opened = true
        let held = waiting
        waiting = [:]
        for continuation in held.values { continuation.resume(returning: true) }
    }
}

/// A gate for a script that runs synchronously off the main actor and has to block there.
///
/// `hold()` returns once the test opens it. A test waits for the call to arrive with `arrivals`.
public final class BlockingGate: Sendable {
    private struct State {
        var isOpen = false
        var arrivals = 0
    }

    private let state = Mutex(State())
    private let release = DispatchSemaphore(value: 0)

    public init() {}

    /// How many calls have reached `hold()`.
    public var arrivals: Int { state.withLock { $0.arrivals } }

    /// Blocks the calling thread until the gate opens.
    public func hold() {
        let isOpen = state.withLock { state -> Bool in
            state.arrivals += 1
            return state.isOpen
        }
        guard !isOpen else { return }
        release.wait()
        // Each caller passes the signal on, so one `open()` lets every held call go.
        release.signal()
    }

    public func open() {
        state.withLock { $0.isOpen = true }
        release.signal()
    }
}
