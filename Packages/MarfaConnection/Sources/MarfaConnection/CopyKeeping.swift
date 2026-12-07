import Foundation
import Marfa

/// What the data layer needs from whatever keeps the working copy in step with its Marfa: the package's `CopyDriver`.
///
/// The calls are `@concurrent`, as the driver's are, so they never run on the caller's actor.
///
/// Every write the app makes goes through ``write(_:)``, which queues it on the copy and has the driver send it soon
/// after. The driver hydrates the copy, sends the queue, releases a write blocked on a spent key and catches up on wake
/// and when the network returns. The app keeps no queue, timer or retry of its own.
public protocol CopyKeeping: Sendable {
    /// Runs a write on the copy, updates ``counts`` and has the write sent soon after.
    ///
    /// Throws what the copy throws, and `closed` once the copy is closing or signing out, except while a sign-out saves
    /// the text fields.
    @concurrent func write<T: Sendable>(_ body: @concurrent @Sendable (WorkingCopy) async throws -> T) async throws -> T

    /// Sends the queue once, and answers the counts afterwards.
    ///
    /// It never throws: a write the Marfa could not take stays in the queue, where the counts report it.
    @discardableResult
    @concurrent func sendNow() async -> SyncCounts

    /// The counts as they stand.
    var counts: SyncCounts { get }

    /// The counts now and again each time they change, until the copy closes.
    func countChanges() -> AsyncStream<SyncCounts>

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
