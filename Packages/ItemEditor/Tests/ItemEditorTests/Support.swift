import BrowserCore
import Foundation
import Synchronization

@testable import ItemEditor

/// An item document that models what the data layer does against a Marfa, so the editor's saves meet realistic answers.
///
/// A save is based on the version it was read at. Where the part changed since, a body becomes a copy and the item keeps
/// its own text, and a title is merged, as the Marfa does. The tests choose other answers with ``answer``.
final class FakeDocument: ItemDocument, Sendable {
    struct Save: Equatable, Sendable {
        var edit: DocumentEdit
        var readAt: Int64
    }

    enum Answer: Sendable {
        /// Answer as a Marfa does, from the versions.
        case server
        case queued
        case held(String)
        case refused(String)
        case failure
    }

    private struct State {
        var versions: [Int64: ItemText] = [:]
        var current: ItemText?
        var saves: [Save] = []
        var copies: [String: DocumentEdit] = [:]
        var answer = Answer.server
        var sizeLimit: Int?
        var updates: [AsyncStream<ItemText>.Continuation] = []
        var settlements: [AsyncStream<SaveSettlement>.Continuation] = []
        var deleted = false
    }

    struct Failure: Error, LocalizedError {
        var errorDescription: String? { "The connection dropped." }
    }

    let id: String
    private let state = Mutex(State())

    init(_ item: ItemText) {
        id = item.id
        state.withLock {
            $0.current = item
            $0.versions[item.version] = item
        }
    }

    var saves: [Save] { state.withLock { $0.saves } }
    var current: ItemText? { state.withLock { $0.current } }
    var copies: [String: DocumentEdit] { state.withLock { $0.copies } }

    var answer: Answer {
        get { state.withLock { $0.answer } }
        set { state.withLock { $0.answer = newValue } }
    }

    var sizeLimit: Int? {
        get { state.withLock { $0.sizeLimit } }
        set { state.withLock { $0.sizeLimit = newValue } }
    }

    func read() async throws -> ItemText? {
        state.withLock { $0.deleted ? nil : $0.current }
    }

    func updates() -> AsyncStream<ItemText> {
        let (stream, continuation) = AsyncStream<ItemText>.makeStream()
        state.withLock { $0.updates.append(continuation) }
        return stream
    }

    func settlements() -> AsyncStream<SaveSettlement> {
        let (stream, continuation) = AsyncStream<SaveSettlement>.makeStream()
        state.withLock { $0.settlements.append(continuation) }
        return stream
    }

    func save(_ edit: DocumentEdit, readAt version: Int64) async throws -> SaveOutcome {
        enum Step {
            case answered(SaveOutcome)
            case failed
            case applied(ItemText)
        }
        let step: Step = state.withLock { state in
            state.saves.append(Save(edit: edit, readAt: version))
            guard !state.deleted, var item = state.current else {
                return .answered(.refused(UnsentEdit(edit: edit, reason: "The item was deleted.")))
            }
            switch state.answer {
            case .failure: return .failed
            case .held(let reason): return .answered(.held(UnsentEdit(edit: edit, reason: reason)))
            case .refused(let reason): return .answered(.refused(UnsentEdit(edit: edit, reason: reason)))
            case .queued:
                return .answered(.queued)
            case .server:
                if let limit = state.sizeLimit, let body = edit.body, body.count > limit {
                    return .answered(
                        .held(UnsentEdit(edit: edit, reason: "The text is too large to send. Shorten it to save it.")))
                }
                let read = state.versions[version]
                if let body = edit.body, item.version > version, item.body != read?.body, item.body != body {
                    let copy = "copy-\(state.copies.count + 1)"
                    state.copies[copy] = DocumentEdit(title: edit.title, body: body)
                    return .answered(.keptAsCopy(copyID: copy, fields: ["body"]))
                }
                if let title = edit.title { item.title = title }
                if let body = edit.body { item.body = body }
                item.version += 1
                state.current = item
                state.versions[item.version] = item
                return .applied(item)
            }
        }
        switch step {
        case .answered(let outcome): return outcome
        case .failed: throw Failure()
        case .applied(let item):
            send(item)
            return .saved(version: item.version)
        }
    }

    /// Changes the item as another writer would, and tells every editor of it.
    func change(title: String? = nil, body: String? = nil, tell: Bool = true) {
        let item: ItemText? = state.withLock { state in
            guard var item = state.current else { return nil }
            if let title { item.title = title }
            if let body { item.body = body }
            item.version += 1
            state.current = item
            state.versions[item.version] = item
            return item
        }
        if tell, let item { send(item) }
    }

    func delete() {
        state.withLock { $0.deleted = true }
    }

    func send(_ item: ItemText) {
        let continuations = state.withLock { $0.updates }
        for continuation in continuations { continuation.yield(item) }
    }

    func settle(_ settlement: SaveSettlement) {
        let continuations = state.withLock { $0.settlements }
        for continuation in continuations { continuation.yield(settlement) }
    }
}

@MainActor
final class FakePage: EditorPageDriving {
    var shown: [String] = []
    var held = PageHandOver.nothing

    func show(_ markdown: String) { shown.append(markdown) }
    func handOver() async -> PageHandOver { held }
}

/// A folder for rescued text that the test removes afterwards.
struct Scratch {
    let directory = FileManager.default.temporaryDirectory.appending(path: "ItemEditorTests \(UUID().uuidString)")
    var rescue: TextRescue { TextRescue(directory: directory) }

    func remove() {
        try? FileManager.default.removeItem(at: directory)
    }
}

func item(
    _ id: String = "item-1", title: String = "Plan", body: String = "Old", version: Int64 = 1, readOnly: Bool = false
)
    -> ItemText
{
    ItemText(id: id, title: title, body: body, version: version, readOnly: readOnly)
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

/// A session with typing saved only when the test says so.
@MainActor
func session(
    _ document: any ItemDocument, unsavedText: UnsavedText? = nil, rescue: TextRescue,
    presence: AsyncStream<ItemPresence>? = nil, settlementWait: Duration = .milliseconds(200)
) -> EditorSession {
    EditorSession(
        document: document, unsavedText: unsavedText, rescue: rescue, presence: presence, saveDelay: .seconds(3600),
        settlementWait: settlementWait)
}
