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

/// What every registered text field did when asked to save, and which work a quit waited for did not finish.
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
    /// Work in a window that a quit waited for and that did not finish as asked
    /// (``UnsavedText/registerWork(_:outOfTime:finish:)``).
    public var unfinished: [Failure]

    public init(failures: [Failure] = [], unfinished: [Failure] = []) {
        self.failures = failures
        self.unfinished = unfinished
    }

    /// Whether every field kept its text and all work finished, so the app may quit or sign out.
    public var canProceed: Bool { failures.isEmpty && unfinished.isEmpty }
}

/// The app-wide list of text fields that write Marfa data, so the app can save them all before it quits or signs out.
///
/// Every text field that writes to Marfa registers when it appears, and lets go through ``letGo(_:item:text:)`` when
/// its view goes. It unregisters only when it holds nothing left to keep: its text is saved or empty again, the person
/// cancelled it, or they read the report of it. A field that is missing from this list loses its text on quit, so a
/// field never writes without registering.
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
        var kept: (@MainActor () -> Void)?
        /// Whether the field's view went with text it had not kept, so it goes once a flush keeps the text.
        var wentAway = false
    }

    /// Whether the app's own quit (the Quit command or a quit Apple Event) is under way, until the person chooses
    /// Don't Quit or the quit stops.
    ///
    /// A window that asks before it closes reads it, and asks nothing while it is set.
    public private(set) var quitting = false

    @ObservationIgnored private var entries: [UUID: Entry] = [:]
    @ObservationIgnored private var work: [UUID: (name: String, outOfTime: String, finish: Flush)] = [:]
    @ObservationIgnored private let timeout: Duration
    @ObservationIgnored private var quitAnswers: [@MainActor (Bool) -> Void] = []

    /// Shows the person at once text a field could not keep as its view went (``letGo(_:item:text:)``).
    ///
    /// The app's list of reports sets it. With none set, such a field still stays registered, so a quit asks about it.
    @ObservationIgnored public var tellNotKept: (@MainActor (UnkeptTextReport) -> Void)?

    /// How long a quit or a disconnect waits for a field, for a sign-out or for work, before it goes on without the
    /// answer.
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
    ///   - reported: Runs when the field's failure is in the report a flush gives back and the caller shows that report,
    ///     before the flush returns. A failure that answers after the time ran out is not in the report, so this does
    ///     not run for it.
    public func register(
        _ name: String, flush: @escaping Flush, wentAhead: (@MainActor () -> Void)? = nil,
        quitStopped: (@MainActor () -> Void)? = nil, reported: (@MainActor () -> Void)? = nil
    ) -> Registration {
        let registration = Registration(id: UUID())
        entries[registration.id] = Entry(
            name: name, flush: flush, wentAhead: wentAhead, quitStopped: quitStopped, reported: reported)
        return registration
    }

    /// Adds work under way in a window that a quit must not cut short or drop without a word, such as a delete or files
    /// chosen to add. `name` says what the work is, for the words shown if it does not finish.
    ///
    /// Only a quit asks it to finish (``finishWork()``). A flush of text never does, so work that saves text first, as a
    /// delete does, never waits on itself.
    ///
    /// - Parameters:
    ///   - outOfTime: Why the quit stops when the work has not finished in time: that it is still running, and what a
    ///     quit then leaves undone.
    ///   - finish: Waits for the work to end, and says whether it went as asked.
    public func registerWork(_ name: String, outOfTime: String, finish: @escaping Flush) -> Registration {
        let registration = Registration(id: UUID())
        work[registration.id] = (name, outOfTime, finish)
        return registration
    }

    /// Whether work a quit waits for is under way.
    public var hasWork: Bool { !work.isEmpty }

    /// Waits for every piece of work registered to finish, all at once, and gives what did not finish as asked.
    ///
    /// Work that has not finished when the time runs out counts as unfinished, with its own words for that.
    public func finishWork() async -> [FlushReport.Failure] {
        let pending = work
        guard !pending.isEmpty else { return [] }
        let received = FlushAnswers()
        let asking = pending.map { id, work in
            Task { received.record(id, await work.finish()) }
        }
        _ = await TaskWait.value(of: Task { for asked in asking { await asked.value } }, within: timeout)
        let answers = received.outcomes
        return pending.sorted { $0.value.name < $1.value.name }.compactMap { id, work -> FlushReport.Failure? in
            switch answers[id] {
            case .nothingToSave, .kept: nil
            case .failed(let reason): FlushReport.Failure(name: work.name, reason: reason)
            case nil: FlushReport.Failure(name: work.name, reason: work.outOfTime)
            }
        }
    }

    /// Gives a field a new name, such as when the item it belongs to is renamed.
    public func rename(_ registration: Registration, to name: String) {
        entries[registration.id]?.name = name
    }

    /// The person read the failures of the last flush and chose to go ahead anyway, such as with Quit Anyway.
    public func wentAhead() {
        for entry in entries.values { entry.wentAhead?() }
    }

    /// Starts the app's own quit, and says whether it started.
    ///
    /// A quit asked for while one is under way starts nothing, so it never quits without the first quit's answer.
    ///
    /// - Parameter answer: Told once whether the app quits: no from ``quitStopped()``, yes from ``quitEnded()``. A
    ///   quit asked for while one is under way hears that quit's answer.
    @discardableResult
    public func quitStarted(answer: (@MainActor (Bool) -> Void)? = nil) -> Bool {
        if let answer { quitAnswers.append(answer) }
        guard !quitting else { return false }
        quitting = true
        return true
    }

    /// A quit did not happen: the person chose Don't Quit, or something stopped it before it asked.
    ///
    /// Calling it when no quit is under way still tells each field, which does nothing a second time.
    public func quitStopped() {
        quitting = false
        answerQuit(false)
        for entry in entries.values { entry.quitStopped?() }
    }

    /// The app is terminating, so everything that asked to quit hears that it quits.
    public func quitEnded() {
        answerQuit(true)
    }

    private func answerQuit(_ quits: Bool) {
        let answers = quitAnswers
        quitAnswers = []
        for answer in answers { answer(quits) }
    }

    /// Removes a field, or work.
    ///
    /// Unregistering twice does nothing.
    public func unregister(_ registration: Registration) {
        entries[registration.id] = nil
        work[registration.id] = nil
    }

    /// Whether a field is still registered.
    public func holds(_ registration: Registration) -> Bool {
        entries[registration.id] != nil
    }

    /// Adds to what runs for a field when the person goes ahead anyway or a quit stops, such as a report that stands
    /// for the field.
    ///
    /// - Parameter kept: Runs when a field whose view went is kept by a later flush and goes from the list, such as a
    ///   save that lands after its time ran out.
    public func observe(
        _ registration: Registration, wentAhead: (@MainActor () -> Void)? = nil,
        quitStopped: (@MainActor () -> Void)? = nil, kept: (@MainActor () -> Void)? = nil
    ) {
        guard var entry = entries[registration.id] else { return }
        if let wentAhead {
            let earlier = entry.wentAhead
            entry.wentAhead = {
                earlier?()
                wentAhead()
            }
        }
        if let quitStopped {
            let earlier = entry.quitStopped
            entry.quitStopped = {
                earlier?()
                quitStopped()
            }
        }
        if let kept {
            let earlier = entry.kept
            entry.kept = {
                earlier?()
                kept()
            }
        }
        entries[registration.id] = entry
    }

    /// A field's view went, such as when its window closed, its sheet was dismissed or its pane changed: it saves now,
    /// and goes from the list once its text is kept.
    ///
    /// A window close cannot wait for a save, so this runs after the view has gone. A field that cannot keep its text,
    /// or has not answered when the time runs out, stays registered, so a quit, a sign-out or closing the Marfa still
    /// asks about it, and the person is told at once through ``tellNotKept``. It goes when a later flush keeps its text,
    /// even one that answers after its time ran out, which tells the report (``observe(_:wentAhead:quitStopped:kept:)``),
    /// or when the person reads the report.
    ///
    /// A field the person cancelled on purpose holds nothing to keep: it unregisters instead.
    ///
    /// - Parameters:
    ///   - item: The item the field belongs to, for the report's title, or `nil`.
    ///   - text: What the field holds, in words the person can copy from the report, or `nil` where the text stays
    ///     somewhere the person can reach, or is a secret.
    @discardableResult
    public func letGo(
        _ registration: Registration, item: String? = nil, text: @escaping @MainActor () -> String? = { nil }
    ) -> Task<Void, Never> {
        guard entries[registration.id] != nil else { return Task {} }
        entries[registration.id]?.wentAway = true
        return Task {
            let (report, failed) = await flushing(entries.filter { $0.key == registration.id })
            guard !report.canProceed, holds(registration), let tellNotKept else { return }
            for entry in failed { entry.reported?() }
            tellNotKept(
                UnkeptTextReport(
                    item: item, failures: report.failures, files: [], text: text(), fields: [registration]))
        }
    }

    /// Waits for `task` for as long as a flush waits for a field, and answers `nil` when it has not finished by then.
    public func withinPatience<Value: Sendable>(_ task: Task<Value, Never>) async -> Value? {
        await TaskWait.value(of: task, within: timeout)
    }

    /// Asks every registered field to save, all at once.
    ///
    /// A field that has not answered when the time runs out counts as failed, so a stuck field never lets the app quit
    /// as if its text were safe.
    ///
    /// - Parameter reportShown: Whether the caller shows the person the report. Only then is a failing field told that
    ///   its failure reached the person (`reported` in ``register(_:flush:wentAhead:quitStopped:reported:)``).
    public func flushAll(reportShown: Bool) async -> FlushReport {
        await flush(entries, reportShown: reportShown)
    }

    /// Asks the fields of `registrations` that are still registered to save, all at once, as
    /// ``flushAll(reportShown:)`` does.
    ///
    /// An editor that has closed flushes only the fields it left registered, to tell the person at once.
    public func flush(_ registrations: [Registration], reportShown: Bool) async -> FlushReport {
        let asked = Set(registrations.map(\.id))
        return await flush(entries.filter { asked.contains($0.key) }, reportShown: reportShown)
    }

    private func flush(_ pending: [UUID: Entry], reportShown: Bool) async -> FlushReport {
        let (report, failed) = await flushing(pending)
        if reportShown {
            for entry in failed { entry.reported?() }
        }
        return report
    }

    /// Asks the fields of `pending` to save, and gives the report with the fields that answered that they failed.
    private func flushing(_ pending: [UUID: Entry]) async -> (report: FlushReport, failed: [Entry]) {
        guard !pending.isEmpty else { return (FlushReport(), []) }
        let received = FlushAnswers()
        let asking = pending.map { id, entry in
            Task {
                let outcome = await entry.flush()
                received.record(id, outcome)
                forgetIfKept(id, outcome)
            }
        }
        let allAnswered = Task { for asked in asking { await asked.value } }
        // The fields that have not answered by then count as failed, and still save on their own.
        _ = await TaskWait.value(of: allAnswered, within: timeout)
        let answers = received.outcomes
        let failures = pending.sorted { $0.value.name < $1.value.name }.compactMap {
            id, entry -> FlushReport.Failure? in
            switch answers[id] {
            case .nothingToSave, .kept: nil
            case .failed(let reason): FlushReport.Failure(name: entry.name, reason: reason)
            case nil: FlushReport.Failure(name: entry.name, reason: "It did not finish saving in time.")
            }
        }
        let failed = pending.compactMap { id, entry -> Entry? in
            if case .failed = answers[id] { entry } else { nil }
        }
        return (FlushReport(failures: failures), failed)
    }

    /// Takes a field whose view went off the list once a flush keeps its text, whenever the answer comes.
    private func forgetIfKept(_ id: UUID, _ outcome: FlushOutcome) {
        guard let entry = entries[id], entry.wentAway else { return }
        if case .failed = outcome { return }
        entries[id] = nil
        entry.kept?()
    }
}

/// The answers of a flush that have come, kept for ``TaskWait`` to read when the wait ends.
@MainActor
private final class FlushAnswers {
    private(set) var outcomes: [UUID: FlushOutcome] = [:]

    func record(_ id: UUID, _ outcome: FlushOutcome) {
        outcomes[id] = outcome
    }
}
