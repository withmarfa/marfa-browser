import Foundation
import Marfa
import Observation

/// What the shell shows of the copy's sync with its Marfa: the connection, when the copy last caught up, and how many
/// writes are unsent, waiting or refused.
///
/// Every value is read from the package: the connection and the fill from the copy's updates, and the counts from the
/// keeper's stream. Nothing here keeps a queue, a clock or a retry of its own.
@MainActor
@Observable
public final class SyncStatus {
    /// What the copy is doing with its Marfa, as its latest update said; `.connecting` before the first.
    public private(set) var connection = CopyConnection.connecting
    /// When the copy last finished a pull from its Marfa, by this Mac's clock; `nil` when it never has.
    public private(set) var lastCaughtUp: Date?
    /// How far a fill has got, while one runs.
    public private(set) var fill: FillProgress?
    /// The writes the Marfa has not taken, those waiting behind another, and the ones it refused.
    public private(set) var counts = SyncCounts.none
    /// Whether ``catchUpNow()`` is running.
    public private(set) var isCatchingUp = false

    /// Writes the Marfa has not answered yet, ``waiting`` ones included.
    public var unsent: Int { counts.unsent }
    /// The unsent writes held behind another write, which go once that one is answered.
    public var waiting: Int { counts.waiting }
    /// Writes the Marfa refused or could not take, which are not sent again until the person acts.
    public var refused: Int { counts.stuck }

    private let keeper: any CopyKeeping
    @ObservationIgnored private var follow: Task<Void, Never>?
    @ObservationIgnored private var counting: Task<Void, Never>?

    /// Follows `copy` and the counts `keeper` publishes until the copy closes or the status is released.
    public init(copy: WorkingCopy, keeper: any CopyKeeping) {
        self.keeper = keeper
        counts = keeper.counts
        let updates = copy.updates()
        follow = Task { [weak self] in
            if let synced = try? await copy.status().lastSynced { self?.setLastCaughtUp(synced) }
            for await update in updates {
                guard let status = self else { return }
                status.heard(update)
            }
        }
        let changes = keeper.countChanges()
        counting = Task { [weak self] in
            for await counts in changes {
                guard let status = self else { return }
                if status.counts != counts { status.counts = counts }
            }
        }
    }

    isolated deinit {
        follow?.cancel()
        counting?.cancel()
    }

    /// Sends what the app wrote, then asks the Marfa for what changed, or fills a copy that needs it.
    public func catchUpNow() async {
        guard !isCatchingUp else { return }
        isCatchingUp = true
        defer { isCatchingUp = false }
        if let synced = await keeper.catchUpNow() { setLastCaughtUp(synced) }
    }

    private func setLastCaughtUp(_ date: Date) {
        if lastCaughtUp.map({ $0 < date }) ?? true { lastCaughtUp = date }
    }

    private func heard(_ update: CopyUpdate) {
        if connection != update.connection { connection = update.connection }
        if fill != update.fill { fill = update.fill }
        if let synced = update.lastSynced { setLastCaughtUp(synced) }
    }
}
