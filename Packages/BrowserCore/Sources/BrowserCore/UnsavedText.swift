import Foundation
import Observation

/// What one text field did when asked to save.
public enum FlushOutcome: Hashable, Sendable {
    /// The field held nothing that was not saved.
    case nothingToSave
    /// The field's text is saved, or kept where the person can get it back.
    case kept
    /// The field could not keep its text. The reason is in words to show the person.
    case failed(reason: String)
}

/// What every registered text field did when asked to save.
public struct FlushReport: Hashable, Sendable {
    /// One field that could not keep its text.
    public struct Failure: Hashable, Sendable {
        /// The name the field registered with.
        public var name: String
        public var reason: String

        public init(name: String, reason: String) {
            self.name = name
            self.reason = reason
        }
    }

    public var failures: [Failure]

    public init(failures: [Failure] = []) {
        self.failures = failures
    }

    /// Whether every field kept its text, so the app may quit or sign out.
    public var canProceed: Bool { failures.isEmpty }
}

/// The app-wide list of text fields that write Marfa data, so the app can save them all before it quits or signs out.
///
/// Every text field that writes to Marfa registers when it appears and unregisters when it goes. A field that is
/// missing from this list loses its text on quit, so a field never writes without registering.
///
/// It also says whether the app is quitting, so a window does not ask its own question on closing while the quit's
/// alert asks about every field instead.
@MainActor
@Observable
public final class UnsavedText {
    /// Saves one field's text now, and says what became of it.
    public typealias Flush = @MainActor @Sendable () async -> FlushOutcome

    /// A field's place in the list, to give back when the field goes.
    public struct Registration: Hashable, Sendable {
        fileprivate let id: UUID
    }

    private struct Entry {
        var name: String
        var flush: Flush
        var wentAhead: (@MainActor () -> Void)?
        var quitStopped: (@MainActor () -> Void)?
        var reported: (@MainActor () -> Void)?
    }

    /// Whether the app's own Quit command is quitting, until the person chooses Don't Quit or the quit stops.
    ///
    /// A window that asks before it closes reads it, and asks nothing while it is set.
    public private(set) var quitting = false

    @ObservationIgnored private var entries: [UUID: Entry] = [:]
    @ObservationIgnored private let timeout: Duration

    /// How long a quit or a disconnect waits for a field, or for a sign-out, before it goes on without the answer.
    public static let patience: Duration = .seconds(15)

    /// A list whose flush gives up on a field that has not answered after `timeout`.
    public init(timeout: Duration = UnsavedText.patience) {
        self.timeout = timeout
    }

    /// How many fields are registered.
    public var count: Int { entries.count }

    /// Adds a field. `name` says which field it is, for the words shown if it cannot keep its text.
    ///
    /// - Parameters:
    ///   - wentAhead: Runs when the person reads a flush's failures and goes ahead anyway (``wentAhead()``).
    ///   - quitStopped: Runs when a quit does not happen (``quitStopped()``).
    ///   - reported: Runs when the field's failure is in the report a flush gives back, before the flush returns. A
    ///     failure that answers after the time ran out is not in the report, so this does not run for it.
    public func register(
        _ name: String, flush: @escaping Flush, wentAhead: (@MainActor () -> Void)? = nil,
        quitStopped: (@MainActor () -> Void)? = nil, reported: (@MainActor () -> Void)? = nil
    ) -> Registration {
        let registration = Registration(id: UUID())
        entries[registration.id] = Entry(
            name: name, flush: flush, wentAhead: wentAhead, quitStopped: quitStopped, reported: reported)
        return registration
    }

    /// Gives a field a new name, such as when the item it belongs to is renamed.
    public func rename(_ registration: Registration, to name: String) {
        entries[registration.id]?.name = name
    }

    /// The person read the failures of the last flush and chose to go ahead anyway, such as with Quit Anyway.
    public func wentAhead() {
        for entry in entries.values { entry.wentAhead?() }
    }

    /// The app's own Quit command starts a quit, and says whether it did.
    ///
    /// A quit asked for while one is under way starts nothing, so it never quits without the first quit's answer.
    @discardableResult
    public func quitStarted() -> Bool {
        guard !quitting else { return false }
        quitting = true
        return true
    }

    /// A quit did not happen: the person chose Don't Quit, or something stopped it before it asked.
    ///
    /// Calling it when no quit is under way still tells each field, which does nothing a second time.
    public func quitStopped() {
        quitting = false
        for entry in entries.values { entry.quitStopped?() }
    }

    /// Removes a field.
    ///
    /// Unregistering twice does nothing.
    public func unregister(_ registration: Registration) {
        entries[registration.id] = nil
    }

    /// Asks every registered field to save, all at once.
    ///
    /// A field that has not answered when the time runs out counts as failed, so a stuck field never lets the app quit
    /// as if its text were safe.
    public func flushAll() async -> FlushReport {
        await flush(entries)
    }

    /// Asks the fields of `registrations` that are still registered to save, all at once, as ``flushAll()`` does.
    ///
    /// An editor that has closed flushes only the fields it left registered, to tell the person at once.
    public func flush(_ registrations: [Registration]) async -> FlushReport {
        let asked = Set(registrations.map(\.id))
        return await flush(entries.filter { asked.contains($0.key) })
    }

    private func flush(_ pending: [UUID: Entry]) async -> FlushReport {
        guard !pending.isEmpty else { return FlushReport() }
        let race = FlushRace(expected: pending.count)
        for entry in pending {
            Task { race.record(entry.key, await entry.value.flush()) }
        }
        let timer = Task { [timeout] in
            try? await Task.sleep(for: timeout)
            race.timeOut()
        }
        let answers = await race.answers()
        timer.cancel()
        let failures = pending.sorted { $0.value.name < $1.value.name }.compactMap {
            id, entry -> FlushReport.Failure? in
            switch answers[id] {
            case .nothingToSave, .kept: nil
            case .failed(let reason): FlushReport.Failure(name: entry.name, reason: reason)
            case nil: FlushReport.Failure(name: entry.name, reason: "It did not finish saving in time.")
            }
        }
        for (id, entry) in pending {
            if case .failed = answers[id] { entry.reported?() }
        }
        return FlushReport(failures: failures)
    }
}

/// Gathers the answers of a flush, and ends the wait when every field has answered or the time has run out.
@MainActor
private final class FlushRace {
    private let expected: Int
    private var received: [UUID: FlushOutcome] = [:]
    private var waiting: CheckedContinuation<[UUID: FlushOutcome], Never>?
    private var finished = false

    init(expected: Int) {
        self.expected = expected
    }

    func record(_ id: UUID, _ outcome: FlushOutcome) {
        received[id] = outcome
        if received.count == expected { finish() }
    }

    func timeOut() {
        finish()
    }

    func answers() async -> [UUID: FlushOutcome] {
        if finished { return received }
        return await withCheckedContinuation { waiting = $0 }
    }

    private func finish() {
        finished = true
        waiting?.resume(returning: received)
        waiting = nil
    }
}
