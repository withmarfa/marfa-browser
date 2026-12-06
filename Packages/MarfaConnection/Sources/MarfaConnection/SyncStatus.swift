import Foundation
import Marfa
import Observation

/// What the shell shows of the copy's sync with its Marfa: the connection, when the copy last caught up, and how many
/// writes are unsent or refused.
///
/// Every value is read from the package. Nothing here keeps a queue or a clock of its own.
@MainActor
@Observable
public final class SyncStatus {
    /// What the copy is doing with its Marfa, as its latest update said; `.connecting` before the first.
    public private(set) var connection = CopyConnection.connecting
    /// When the copy last finished a pull from its Marfa, by this Mac's clock; `nil` when it never has.
    public private(set) var lastCaughtUp: Date?
    /// How far a fill has got, while one runs.
    public private(set) var fill: FillProgress?
    /// The writes the Marfa has not taken and the ones it refused.
    public private(set) var counts = QueueCounts.none
    /// Whether ``catchUpNow()`` is running.
    public private(set) var isCatchingUp = false

    /// Writes the Marfa has not answered yet.
    public var unsent: Int { counts.unsent }
    /// Writes the Marfa refused or could not take.
    public var refused: Int { counts.refused }

    private let copy: WorkingCopy
    private let keeper: any CopyKeeping
    @ObservationIgnored private var follow: Task<Void, Never>?
    @ObservationIgnored private var hydration: Task<Void, Never>?
    @ObservationIgnored private var hydrationAsked = false

    /// Follows `copy` until it closes or the status is released.
    public init(copy: WorkingCopy, keeper: any CopyKeeping) {
        self.copy = copy
        self.keeper = keeper
        let updates = copy.updates()
        follow = Task { [weak self] in
            if let synced = try? await copy.status().lastSynced { self?.setLastCaughtUp(synced) }
            for await update in updates {
                guard let status = self else { return }
                await status.heard(update)
            }
        }
    }

    public convenience init(copy: WorkingCopy) {
        self.init(copy: copy, keeper: PackageCopyKeeper(copy: copy))
    }

    isolated deinit {
        follow?.cancel()
        hydration?.cancel()
    }

    /// Sends what the app wrote and asks the Marfa for what changed, once each.
    public func catchUpNow() async {
        guard !isCatchingUp else { return }
        isCatchingUp = true
        defer { isCatchingUp = false }
        counts = await keeper.sendWrites()
        if let synced = await keeper.catchUpNow() { lastCaughtUp = synced }
        counts = await keeper.counts()
    }

    /// Reads the queue's counts again, as after the app's own write.
    public func refreshCounts() async {
        counts = await keeper.counts()
    }

    private func setLastCaughtUp(_ date: Date) {
        if lastCaughtUp.map({ $0 < date }) ?? true { lastCaughtUp = date }
    }

    private func heard(_ update: CopyUpdate) async {
        if connection != update.connection { connection = update.connection }
        if fill != update.fill { fill = update.fill }
        if let synced = update.lastSynced { setLastCaughtUp(synced) }
        if case .following = update.connection { hydrationAsked = false }
        if case .needsHydration = update.connection, !hydrationAsked {
            hydrationAsked = true
            let (keeper, connection) = (keeper, update.connection)
            hydration = Task { await keeper.hydrateIfNeeded(connection) }
        }
        let queueChanged: Bool
        switch update.reread {
        case .everything: queueChanged = true
        case .parts(let parts): queueChanged = parts.queue
        }
        if queueChanged { counts = await keeper.counts() }
    }
}
