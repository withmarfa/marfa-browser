import Foundation
import Marfa
import Synchronization

/// Finds the new items a sign-out's Discard Changes left on the Marfa.
///
/// Withdrawing a create whose first send landed settles it as accepted instead of putting the item back, so the item
/// stays in the copy and on the Marfa. Right after a discard, a create that is no longer unsent and whose item the
/// copy still holds is such an item.
final class DiscardedCreates: Sendable {
    private struct State {
        var pending: [String: String] = [:]
        var reached: [ReachedItem] = []
    }

    private let state = Mutex(State())

    /// The items the discards found on the Marfa, once.
    var reached: [ReachedItem] { state.withLock { $0.reached } }

    /// Notes the creates among `writes` that a discard of `ids` is about to take out.
    func expect(discarding ids: Set<String>, from writes: [QueuedWrite]) {
        let creates = writes.filter { ids.contains($0.id) && $0.kind == .createItem }
        state.withLock { state in
            for write in creates {
                if let item = write.itemId { state.pending[write.id] = item }
            }
        }
    }

    /// Checks the creates a discard took out against the copy, which has not closed yet.
    func settle(in copy: WorkingCopy) async {
        let pending = state.withLock { state in
            defer { state.pending = [:] }
            return state.pending
        }
        guard !pending.isEmpty, let queue = try? await copy.queue.all() else { return }
        for (write, item) in pending.sorted(by: { $0.value < $1.value }) {
            if let left = queue.first(where: { $0.id == write }), HeldWrite.isUnsent(left) { continue }
            guard let held = try? await copy.items.get(item) else { continue }
            state.withLock { $0.reached.append(ReachedItem(id: item, title: held.title ?? "")) }
        }
    }
}
