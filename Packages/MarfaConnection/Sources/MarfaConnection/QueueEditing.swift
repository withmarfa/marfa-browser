import Marfa

/// The calls on a copy's queue that a sign-out makes, which a test replaces.
public protocol QueueEditing: Sendable {
    func all() async throws -> [QueuedWrite]
    /// As `Queue.withdraw(_:)`: the writes withdrawn, a row write's whole batch included, or none.
    func withdraw(_ id: String) async throws -> [String]
    /// As `Queue.discard(_:)`, which takes a row write's whole batch.
    func discard(_ id: String) async throws -> Bool
}

extension Queue: QueueEditing {}
