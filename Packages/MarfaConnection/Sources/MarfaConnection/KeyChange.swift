import Foundation
import Marfa

/// Runs a call again while the copy takes a new sign-in.
///
/// While the copy changes its sign-in, every call on it throws `keyChanging` before it does any work, so a single call
/// that threw it was not made and is safe to make again. A call made of several steps on the copy is not, because an
/// earlier step may have been made.
enum KeyChange {
    /// How long to wait before asking again.
    static let pause = Duration.milliseconds(50)

    /// Makes `call` again while it throws `keyChanging`.
    ///
    /// Once `limit` has passed or the task is cancelled, it throws the last `keyChanging`. A `nil` limit asks until the
    /// key change ends. It asks again every `pause`.
    static func retrying<T>(
        for limit: Duration?, pause: Duration = KeyChange.pause, _ call: () async throws -> T
    ) async throws -> T {
        let deadline = limit.map { ContinuousClock.now.advanced(by: $0) }
        while true {
            do {
                return try await call()
            } catch MarfaError.keyChanging(let message) {
                if let deadline, ContinuousClock.now >= deadline { throw MarfaError.keyChanging(message: message) }
                try? await Task.sleep(for: pause)
                if Task.isCancelled { throw MarfaError.keyChanging(message: message) }
            }
        }
    }
}
