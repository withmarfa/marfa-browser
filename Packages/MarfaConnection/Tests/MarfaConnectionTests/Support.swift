import BrowserCore
import Foundation
import Marfa
import MarfaTesting
import Observation
import Synchronization

@testable import MarfaConnection

/// A `CopyKeeping` that writes to its copy, records what it was asked and answers from a script.
///
/// It sends nothing unless a test says what a send does, so a test sees exactly which writes the app made through it.
final class RecordingKeeper: CopyKeeping {
    private struct State {
        var writes = 0
        var keyChanges = 0
        var sends = 0
        var catchUps = 0
        var counts = SyncCounts.none
        var caughtUpAt: Date?
        var whenSending: (@MainActor @Sendable () -> Void)?
        var gate: Gate?
        var sinks: [UUID: AsyncStream<SyncCounts>.Continuation] = [:]
    }

    private let copy: WorkingCopy
    private let state = Mutex(State())

    init(copy: WorkingCopy) {
        self.copy = copy
    }

    /// How many writes the app made through the keeper.
    var writes: Int { state.withLock { $0.writes } }
    var sends: Int { state.withLock { $0.sends } }
    var catchUps: Int { state.withLock { $0.catchUps } }

    /// Has the next `count` writes throw `keyChanging` before they reach the copy, as a copy taking a new sign-in does.
    func changeKey(forWrites count: Int) {
        state.withLock { $0.keyChanges = count }
    }

    /// What a send does besides being counted, such as a scripted server clearing its waiting writes.
    func whenSending(_ action: @escaping @MainActor @Sendable () -> Void) {
        state.withLock { $0.whenSending = action }
    }

    /// Holds each send until `gate` opens.
    func hold(until gate: Gate) {
        state.withLock { $0.gate = gate }
    }

    /// Sets the counts, and tells every ``countChanges()`` stream.
    func script(counts: SyncCounts, caughtUpAt: Date? = nil) {
        let sinks = state.withLock {
            $0.counts = counts
            $0.caughtUpAt = caughtUpAt
            return Array($0.sinks.values)
        }
        for sink in sinks { sink.yield(counts) }
    }

    @concurrent func write<T: Sendable>(_ body: @concurrent @Sendable (WorkingCopy) async throws -> T) async throws -> T
    {
        let changing = state.withLock { state in
            guard state.keyChanges > 0 else { return false }
            state.keyChanges -= 1
            return true
        }
        if changing { throw MarfaError.keyChanging(message: "The copy is changing its sign-in.") }
        let result = try await body(copy)
        state.withLock { $0.writes += 1 }
        return result
    }

    @concurrent func writeKeepingAnswer(_ body: @concurrent @Sendable (WorkingCopy) async throws -> QueuedWrite)
        async throws -> QueuedWrite
    {
        try await write(body)
    }

    /// Sends nothing unless a test says so, so no answer reaches the queue to clear.
    @concurrent func stopKeepingAnswers(for ids: some Sequence<String>) async {}

    @concurrent func sendNow() async -> SyncCounts {
        let (action, gate) = state.withLock {
            $0.sends += 1
            return ($0.whenSending, $0.gate)
        }
        await action?()
        await gate?.wait()
        return counts
    }

    var counts: SyncCounts { state.withLock { $0.counts } }

    func countChanges() -> AsyncStream<SyncCounts> {
        let (stream, sink) = AsyncStream<SyncCounts>.makeStream(bufferingPolicy: .bufferingNewest(1))
        let id = UUID()
        let counts = state.withLock {
            $0.sinks[id] = sink
            return $0.counts
        }
        sink.yield(counts)
        return stream
    }

    @concurrent func catchUpNow() async -> Date? {
        _ = await sendNow()
        return state.withLock {
            $0.catchUps += 1
            return $0.caughtUpAt
        }
    }
}

/// A `CopyDriver` over `fake`, as the connection makes one.
func driver(_ fake: FakeCopy) -> CopyDriver {
    CopyDriver(copy: fake.copy, hydrating: .everything)
}

/// A gate that holds whoever waits on it until a test opens it.
final class Gate: Sendable {
    private struct State {
        var isOpen = false
        var waiting: [CheckedContinuation<Void, Never>] = []
    }

    private let state = Mutex(State())

    func wait() async {
        await withCheckedContinuation { continuation in
            let isOpen = state.withLock { state in
                if !state.isOpen { state.waiting.append(continuation) }
                return state.isOpen
            }
            if isOpen { continuation.resume() }
        }
    }

    func open() {
        let waiting = state.withLock { state in
            state.isOpen = true
            defer { state.waiting = [] }
            return state.waiting
        }
        for continuation in waiting { continuation.resume() }
    }
}

enum Fixtures {
    static let note = ItemType(
        id: "core.note", label: "Note",
        fields: [
            TypeField(name: "title", type: "string", declaredBy: "core.note"),
            TypeField(name: "body", type: "string", declaredBy: "core.note"),
            TypeField(name: "cover", type: "thumbnail", declaredBy: "core.note"),
        ], titleField: "title", bodyField: "body")

    static func item(
        _ id: String, title: String? = nil, body: String? = nil, version: Int64 = 1, tier: Tier? = .library,
        tags: [String] = [], source: String = "marfa", updated: String = "2026-01-03T03:04:05Z",
        extra: JSONObject = [:], unreadable: String? = nil, state: ItemState = .active
    ) -> Item {
        var properties: JSONObject = extra
        if let title { properties["title"] = .string(title) }
        if let body { properties["body"] = .string(body) }
        return Item(
            id: id, type: "core.note", properties: properties, state: state, tier: tier, version: version,
            schemaVersion: 1, source: source, sourceId: nil, occurredAt: "2026-01-02T03:04:05Z",
            createdAt: "2026-01-02T03:04:05Z", updatedAt: updated, tags: tags, title: title, body: body,
            unreadableProperties: unreadable)
    }

    static func fake(_ items: [Item], displays: (@Sendable (ItemDisplayInput) -> ItemDisplay)? = nil) -> FakeCopy {
        WorkingCopy.fake(items: items, itemTypes: [note], displays: displays)
    }
}

/// Waits until `condition` holds, polling, and says whether it did before `timeout`.
///
/// The limit counts only the time the wait had its turns on the main actor, so a test that holds the main actor up
/// does not end the wait with the work it waits for a few turns from done.
@MainActor
func eventually(timeout: Duration = .seconds(10), _ condition: @MainActor () -> Bool) async -> Bool {
    let poll = Duration.milliseconds(10)
    var left = timeout
    while left > .zero {
        if condition() { return true }
        let asleep = ContinuousClock.now
        try? await Task.sleep(for: poll)
        left -= min(ContinuousClock.now - asleep, poll * 5)
    }
    return condition()
}

/// The first value of `stream` that satisfies `matching`, or `nil` when none arrives before `timeout`.
func first<Element: Sendable>(
    of stream: AsyncStream<Element>, timeout: Duration = .seconds(10), matching: @escaping @Sendable (Element) -> Bool
) async -> Element? {
    await withTaskGroup(of: Element?.self) { group in
        group.addTask {
            for await element in stream where matching(element) { return element }
            return nil
        }
        group.addTask {
            try? await Task.sleep(for: timeout)
            return nil
        }
        let found = await group.next() ?? nil
        group.cancelAll()
        return found
    }
}

/// Waits until `condition` holds, looking again each time an observable value it reads changes.
///
/// It has no limit of its own: a condition that never holds ends when the test's time limit cancels it, so every test
/// that waits here has one.
///
/// `condition` must read an observable value before it reads anything else, because a condition that stops at its first
/// false part tracks only what it read, and a value that changes with no observable change goes unseen.
@MainActor
func until(_ condition: @MainActor () -> Bool) async {
    while !condition(), !Task.isCancelled {
        let (changes, change) = AsyncStream.makeStream(of: Void.self)
        withObservationTracking({ _ = condition() }, onChange: { change.finish() })
        for await _ in changes {}
    }
}
