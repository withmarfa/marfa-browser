import BrowserCore
import Foundation
import Observation

/// The changes the Marfa has not taken, as the bar and the popover describe them.
///
/// It reads them from the copy each time the copy's counts change, so the bar's words, the popover's head and its
/// sections all come from one list and agree with its rows. The counts only say when to read and whether anything is
/// held.
@MainActor
@Observable
final class HeldChangeList {
    private let reading: any ChangeReading
    /// The changes as last read.
    private(set) var changes: [HeldChange] = []
    /// The time the list was last judged against: it moves on when a waiting change has waited long enough to show.
    private(set) var now = Date.now
    @ObservationIgnored private var reveal: Task<Void, Never>?

    init(reading: any ChangeReading) {
        self.reading = reading
    }

    /// Reads the changes again.
    ///
    /// A read that fails keeps the list as it was.
    func refresh() async {
        guard let read = try? await reading.heldChanges() else { return }
        changes = read
        now = .now
        scheduleReveal()
    }

    /// Keeps the list current until the caller's task ends: it reads at once and again whenever the counts change.
    func run() async {
        for await _ in Observations({ [reading] in reading.counts }) {
            await refresh()
        }
    }

    /// Whether the bar shows its button: with the link not fine, for `setAside` changes set aside, or for a change
    /// that needs the person or has waited.
    func showsButton(status: SyncStatus?, setAside: Int) -> Bool {
        if status != nil || setAside > 0 { return true }
        guard !reading.counts.isNone else { return false }
        return StatusRows.showsButton(status: nil, held: changes, now: now)
    }

    private func scheduleReveal() {
        reveal?.cancel()
        reveal = nil
        guard let due = StatusRows.nextReveal(held: changes, now: now) else { return }
        reveal = Task { [weak self] in
            try? await Task.sleep(for: .seconds(due.timeIntervalSinceNow))
            guard !Task.isCancelled else { return }
            self?.now = .now
        }
    }
}
