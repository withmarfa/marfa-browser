import Foundation
import Marfa

/// What the data layer needs from whatever keeps the working copy in step with its Marfa: the package's `CopyDriver`.
///
/// The calls are `@concurrent`, as the driver's are, so they never run on the caller's actor.
///
/// Every write the app makes goes through ``write(_:)``, which queues it on the copy and has the driver send it soon
/// after. The driver hydrates the copy, sends the queue, releases a write blocked on a spent key and catches up on wake
/// and when the network returns. The app keeps no queue, timer or retry of its own.
///
/// The driver clears a write from the queue once the Marfa accepts, merges or conflicts it. A write whose answer the app
/// reads from the queue is made with ``writeKeepingAnswer(_:)``, and stays until ``stopKeepingAnswers(for:)``.
public protocol CopyKeeping: Sendable {
    /// Runs a write on the copy, updates ``counts`` and has the write sent soon after.
    ///
    /// Throws what the copy throws, and `closed` once the copy is closing or signing out, except while a sign-out saves
    /// the text fields.
    @concurrent func write<T: Sendable>(_ body: @concurrent @Sendable (WorkingCopy) async throws -> T) async throws -> T

    /// Runs a write as ``write(_:)`` does, and keeps its answer in the queue until ``stopKeepingAnswers(for:)``, even
    /// an answer that arrives before this returns.
    @concurrent func writeKeepingAnswer(_ body: @concurrent @Sendable (WorkingCopy) async throws -> QueuedWrite)
        async throws -> QueuedWrite

    /// Undoes one ``writeKeepingAnswer(_:)`` for each write, and clears those answered and kept no longer.
    ///
    /// A refused, blocked or dead write stays in the queue.
    @concurrent func stopKeepingAnswers(for ids: some Sequence<String>) async

    /// Sends the queue once, and answers the counts afterwards.
    ///
    /// It never throws: a write the Marfa could not take stays in the queue, where the counts report it.
    @discardableResult
    @concurrent func sendNow() async -> SyncCounts

    /// The counts as they stand.
    var counts: SyncCounts { get }

    /// The counts now and again each time they change, until the copy closes.
    func countChanges() -> AsyncStream<SyncCounts>

    /// Where each unsent write in `writes` stands, keyed by its ID, by the same reckoning as ``counts``.
    ///
    /// Pass every write of one read of the queue: a write held behind one that is not in `writes` is not held.
    func standings(of writes: [QueuedWrite]) -> [String: WriteStanding]

    /// Sends the queue, then asks the Marfa for what changed, or hydrates a copy that needs it.
    ///
    /// Answers the time the copy last caught up, or `nil` when it could not or hydrates instead.
    @discardableResult
    @concurrent func catchUpNow() async -> Date?
}

extension CopyDriver: CopyKeeping {}

extension CopyHydration {
    /// What the app fills a copy with: every type, in every tier, and the saved views, which `*` leaves out as hidden.
    public static let everything = CopyHydration(types: ["*", "system.view"], tier: .all)
}
