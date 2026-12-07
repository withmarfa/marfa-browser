import Foundation
import Marfa

/// How many writes the copy's queue holds, as the package reports them.
public struct QueueCounts: Sendable, Hashable {
    /// Writes the Marfa has not answered yet, including those waiting behind another.
    public var unsent: Int
    /// Writes the Marfa refused, and writes it cannot take without the person: blocked, dead or refused.
    public var refused: Int

    public init(unsent: Int = 0, refused: Int = 0) {
        self.unsent = unsent
        self.refused = refused
    }

    public static let none = QueueCounts()
}

/// What the data layer needs from whatever keeps the working copy in step with its Marfa.
///
/// It is shaped on the acceptance criteria of marfa-swift#683, the package's shared sync driver: hydrate when the copy
/// needs it, send what the app wrote, say how much is unsent, and catch up when asked. The data layer calls this and
/// nothing else to do those things.
///
/// - Important: ``PackageCopyKeeper`` is a stopgap until that driver is released. It adds no retry, backoff, watcher or
///   queue state of its own.
///   See https://github.com/withmarfa/marfa-swift/issues/683.
public protocol CopyKeeping: Sendable {
    /// Fills the copy when the copy says it must be filled, and does nothing otherwise.
    func hydrateIfNeeded(_ connection: CopyConnection) async

    /// Sends what the app wrote, once, and answers how the queue stands afterwards.
    ///
    /// It never throws: a write the Marfa could not take stays in the queue, where ``counts()`` reports it.
    @discardableResult
    func sendWrites() async -> QueueCounts

    /// Lets the write `id` go again, when the queue still holds it as blocked or dead, then sends once as
    /// ``sendWrites()`` does.
    ///
    /// A write blocked is released only if it is still blocked for the reason it was read with. For any other write,
    /// or one the queue no longer holds, nothing is released and nothing is sent.
    @discardableResult
    func sendAgain(_ id: String) async -> QueueCounts

    /// The queue's counts, read now.
    func counts() async -> QueueCounts

    /// Asks the Marfa for what changed, once, and answers the time the copy last caught up, or `nil` when it could not.
    func catchUpNow() async -> Date?
}

/// The bare package calls behind ``CopyKeeping``: one `hydrate` when the copy needs one, one `drain()` after the app's
/// own writes, and the queue's counts.
///
/// ``sendWrites()`` is the app's only path that sends the queue. It is called after an editor save (`MarfaDocument`),
/// after each write the browser window makes (`MarfaShellBackend`: tier, archive, unarchive, Bin, restore, tags, new
/// item and added file), once inside a delete the package refused for a waiting write (`MarfaShellBackend.delete`),
/// before a sign-out (`Connection`), by Sync Now (`SyncStatus`) and by Send Again in the status popover (`MarfaChanges`).
///
/// Replace the stopgap hydrate and drain with the shared sync driver: withmarfa/marfa-browser#6, linked to
/// withmarfa/marfa-swift#683. The driver drains only writes made through it, so each caller above moves to the driver's
/// writes or `sendNow()` in the same change.
public struct PackageCopyKeeper: CopyKeeping {
    private let copy: WorkingCopy

    public init(copy: WorkingCopy) {
        self.copy = copy
    }

    public func hydrateIfNeeded(_ connection: CopyConnection) async {
        guard case .needsHydration = connection else { return }
        _ = try? await copy.hydrate(types: ["*"], tier: .all)
    }

    @discardableResult
    public func sendWrites() async -> QueueCounts {
        _ = try? await copy.queue.drain()
        return await counts()
    }

    @discardableResult
    public func sendAgain(_ id: String) async -> QueueCounts {
        guard let write = (try? await copy.queue.all())?.first(where: { $0.id == id }) else { return await counts() }
        switch write.verdict {
        case .blocked(let reason, _)?: _ = try? await copy.queue.release(id, ifBlockedFor: reason)
        case .dead?: _ = try? await copy.queue.release(id)
        default: return await counts()
        }
        return await sendWrites()
    }

    public func counts() async -> QueueCounts {
        guard let writes = try? await copy.queue.all() else { return .none }
        return Self.counts(of: writes)
    }

    public func catchUpNow() async -> Date? {
        guard (try? await copy.catchUp()) != nil else { return nil }
        return try? await copy.status().lastSynced
    }

    /// The counts of `writes`: those without an answer are unsent, and those the Marfa could not take are refused.
    static func counts(of writes: [QueuedWrite]) -> QueueCounts {
        var counts = QueueCounts()
        for write in writes {
            switch write.verdict {
            case nil: counts.unsent += 1
            case .accepted?, .merged?, .conflicted?: break
            case .refused?, .blocked?, .dead?: counts.refused += 1
            }
        }
        return counts
    }
}
