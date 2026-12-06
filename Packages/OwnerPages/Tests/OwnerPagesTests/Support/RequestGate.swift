import Foundation
import Synchronization

/// Holds a scripted answer until the test opens the gate, so the test can act while a model's call is under way.
final class RequestGate: Sendable {
    private let arrived = Mutex(false)
    private let release = DispatchSemaphore(value: 0)

    /// Called from the script: marks the request as arrived and waits until ``open()``.
    func hold() {
        arrived.withLock { $0 = true }
        release.wait()
    }

    /// Answers once the request has reached the script.
    func waitForArrival() async throws {
        while !arrived.withLock({ $0 }) { try await Task.sleep(for: .milliseconds(5)) }
    }

    func open() { release.signal() }
}
