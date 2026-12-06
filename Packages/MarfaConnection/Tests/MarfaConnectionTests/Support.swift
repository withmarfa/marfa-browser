import BrowserCore
import Foundation
import Marfa
import MarfaTesting
import Synchronization

@testable import MarfaConnection

/// A `CopyKeeping` that records what it was asked and answers from a script.
final class RecordingKeeper: CopyKeeping {
    private struct State {
        var hydrations = 0
        var sends = 0
        var catchUps = 0
        var sentAgain: [String] = []
        var counts = QueueCounts.none
        var caughtUpAt: Date?
        var whenSending: (@MainActor @Sendable () -> Void)?
        var gate: Gate?
        var running = 0
        var mostRunning = 0
    }

    private let state = Mutex(State())

    var hydrations: Int { state.withLock { $0.hydrations } }
    var sends: Int { state.withLock { $0.sends } }
    var catchUps: Int { state.withLock { $0.catchUps } }
    /// The most sends that ran at once.
    var mostRunning: Int { state.withLock { $0.mostRunning } }

    /// What a send does besides being counted, such as a scripted server clearing its waiting writes.
    func whenSending(_ action: @escaping @MainActor @Sendable () -> Void) {
        state.withLock { $0.whenSending = action }
    }

    /// Holds each send until `gate` opens.
    func hold(until gate: Gate) {
        state.withLock { $0.gate = gate }
    }

    func script(counts: QueueCounts, caughtUpAt: Date? = nil) {
        state.withLock {
            $0.counts = counts
            $0.caughtUpAt = caughtUpAt
        }
    }

    func hydrateIfNeeded(_ connection: CopyConnection) async {
        state.withLock { $0.hydrations += 1 }
    }

    func sendWrites() async -> QueueCounts {
        let (counts, action, gate) = state.withLock {
            $0.sends += 1
            $0.running += 1
            $0.mostRunning = max($0.mostRunning, $0.running)
            return ($0.counts, $0.whenSending, $0.gate)
        }
        await action?()
        await gate?.wait()
        state.withLock { $0.running -= 1 }
        return counts
    }

    var sentAgain: [String] { state.withLock { $0.sentAgain } }

    func sendAgain(_ id: String) async -> QueueCounts {
        state.withLock { $0.sentAgain.append(id) }
        return await sendWrites()
    }

    func counts() async -> QueueCounts { state.withLock { $0.counts } }

    func catchUpNow() async -> Date? {
        state.withLock {
            $0.catchUps += 1
            return $0.caughtUpAt
        }
    }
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
        extra: JSONObject = [:], unreadable: String? = nil
    ) -> Item {
        var properties: JSONObject = extra
        if let title { properties["title"] = .string(title) }
        if let body { properties["body"] = .string(body) }
        return Item(
            id: id, type: "core.note", properties: properties, state: .active, tier: tier, version: version,
            schemaVersion: 1, source: source, sourceId: nil, occurredAt: "2026-01-02T03:04:05Z",
            createdAt: "2026-01-02T03:04:05Z", updatedAt: updated, tags: tags, title: title, body: body,
            unreadableProperties: unreadable)
    }

    static func fake(_ items: [Item], displays: (@Sendable (ItemDisplayInput) -> ItemDisplay)? = nil) -> FakeCopy {
        WorkingCopy.fake(items: items, itemTypes: [note], displays: displays)
    }
}

/// Waits until `condition` holds, polling, and says whether it did before `timeout`.
@MainActor
func eventually(timeout: Duration = .seconds(10), _ condition: @MainActor () -> Bool) async -> Bool {
    let end = ContinuousClock.now + timeout
    while ContinuousClock.now < end {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(10))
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
