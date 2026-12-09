import BrowserCore
import Foundation
import Observation
import Synchronization
import Testing

@testable import ItemEditor

/// An item document that models what the data layer does against a Marfa, so the editor's saves meet realistic answers.
///
/// A save is based on the version it was read at. A stale save, one based on a version the item no longer holds, is
/// judged field by field, as the Marfa judges a write with `conflict=auto`:
///
/// - A field the save sends with the text it read is an echo: the item keeps its own text.
/// - A field another writer changed since the save read it collides, even where both wrote the same text. The field's
///   merge policy (``titlePolicy``, ``bodyPolicy``) settles it. Under `lastWriterWins` the item takes the text sent and
///   the answer is `.merged(version:fields:)`. Under `keepBothCopies` the item keeps its own text and the text sent
///   goes into a conflicted copy, answered `.keptAsCopy(copyID:fields:copied:version:)`, which names every colliding
///   field, kept or not, and gives the part of the save that went to the copy. The copy is the item as it stood, with
///   only the kept fields taken from the save.
/// - Any other field takes the text sent, beside the other writer's changes to fields the save did not send. It takes
///   it even when another field was kept as a copy.
///
/// A save that changes the item writes it at the version after the one it holds, so a stale save lands more than one
/// version past the one it read. A save that changes nothing leaves the version where it is. Nothing is merged inside
/// a field. Texts are compared by their UTF-8 bytes. The tests
/// choose other answers with ``answer``.
final class FakeDocument: ItemDocument, Sendable {
    struct Save: Equatable, Sendable {
        var edit: DocumentEdit
        var readAt: Int64
    }

    /// How the item type settles a field that a stale save and another writer both changed.
    enum MergePolicy: Sendable {
        case lastWriterWins
        case keepBothCopies
    }

    enum Answer: Sendable {
        /// Answer as a Marfa does, from the versions.
        case server
        /// Take the save as a Marfa does, but answer with the version the save was based on, as an answer that gives no
        /// version of its own is reported.
        case serverWithoutVersion
        /// Take the save as a Marfa does, but answer that it is queued, as a save that outlasts the data layer's
        /// patience is reported. The test settles it.
        case slow
        case queued
        case held(String)
        case refused(String)
        case failure
    }

    private struct State {
        var versions: [Int64: ItemText] = [:]
        var current: ItemText?
        var saves: [Save] = []
        var answers: [SaveOutcome] = []
        var copies: [String: DocumentEdit] = [:]
        var answer = Answer.server
        var titlePolicy = MergePolicy.lastWriterWins
        var bodyPolicy = MergePolicy.keepBothCopies
        var sizeLimit: Int?
        var pause: Duration?
        var answerGate: Gate?
        var tellsSaves = true
        var readPause: Duration?
        var readGate: Gate?
        var readFailure: (any Error & Sendable)?
        var reads = 0
        var otherWriterAfterSave: String?
        var readsSentAfterCopy = false
        var shownAfterCopy: ItemText?
        var updates: [Feed<ItemText>] = []
        var settlements: [Feed<SaveSettlement>] = []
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
    /// What each save that reached the Marfa was answered, in order.
    var answers: [SaveOutcome] { state.withLock { $0.answers } }
    var current: ItemText? { state.withLock { $0.current } }
    var copies: [String: DocumentEdit] { state.withLock { $0.copies } }

    var answer: Answer {
        get { state.withLock { $0.answer } }
        set { state.withLock { $0.answer = newValue } }
    }

    /// How the item type settles a colliding title.
    var titlePolicy: MergePolicy {
        get { state.withLock { $0.titlePolicy } }
        set { state.withLock { $0.titlePolicy = newValue } }
    }

    /// How the item type settles a colliding body.
    var bodyPolicy: MergePolicy {
        get { state.withLock { $0.bodyPolicy } }
        set { state.withLock { $0.bodyPolicy = newValue } }
    }

    var sizeLimit: Int? {
        get { state.withLock { $0.sizeLimit } }
        set { state.withLock { $0.sizeLimit = newValue } }
    }

    /// How long a save takes to answer, after the Marfa has taken it.
    var pause: Duration? {
        get { state.withLock { $0.pause } }
        set { state.withLock { $0.pause = newValue } }
    }

    /// A gate a save's answer waits on once the Marfa has taken the save, so the test acts while the save is out.
    var answerGate: Gate? {
        get { state.withLock { $0.answerGate } }
        set { state.withLock { $0.answerGate = newValue } }
    }

    /// Whether a save the Marfa takes is sent on ``updates()`` at once.
    ///
    /// When it is not, the test sends it.
    var tellsSaves: Bool {
        get { state.withLock { $0.tellsSaves } }
        set { state.withLock { $0.tellsSaves = newValue } }
    }

    /// How long a read takes to answer, after it has taken the item.
    var readPause: Duration? {
        get { state.withLock { $0.readPause } }
        set { state.withLock { $0.readPause = newValue } }
    }

    /// A gate a read's answer waits on once it has taken the item, so the test acts while the read is out.
    var readGate: Gate? {
        get { state.withLock { $0.readGate } }
        set { state.withLock { $0.readGate = newValue } }
    }

    /// An error the next reads throw once their gate opens, in place of the item.
    var readFailure: (any Error & Sendable)? {
        get { state.withLock { $0.readFailure } }
        set { state.withLock { $0.readFailure = newValue } }
    }

    /// How many reads have started.
    var reads: Int { state.withLock { $0.reads } }

    /// A body another writer saves just after the next save that applies, before that save answers.
    var otherWriterAfterSave: String? {
        get { state.withLock { $0.otherWriterAfterSave } }
        set { state.withLock { $0.otherWriterAfterSave = newValue } }
    }

    /// Whether a read after a save kept as a copy shows the item with every field the save sent, as the working copy
    /// shows a queued edit until it reads the item back, until the next save or change.
    var readsSentAfterCopy: Bool {
        get { state.withLock { $0.readsSentAfterCopy } }
        set { state.withLock { $0.readsSentAfterCopy = newValue } }
    }

    /// The fewest updates any reader of ``updates()`` has finished handling.
    var handledUpdates: Int { state.withLock { $0.updates.map(\.handled).min() ?? 0 } }

    /// The fewest settlements any reader of ``settlements()`` has finished handling.
    var handledSettlements: Int { state.withLock { $0.settlements.map(\.handled).min() ?? 0 } }

    func read() async throws -> ItemText? {
        let (item, pause, gate) = state.withLock { state in
            state.reads += 1
            return (state.deleted ? nil : state.shownAfterCopy ?? state.current, state.readPause, state.readGate)
        }
        if let pause { try? await Task.sleep(for: pause) }
        await gate?.wait()
        if let failure = state.withLock({ $0.readFailure }) { throw failure }
        return item
    }

    func updates() -> AsyncStream<ItemText> {
        let feed = Feed<ItemText>()
        state.withLock { $0.updates.append(feed) }
        return feed.stream
    }

    func settlements() -> AsyncStream<SaveSettlement> {
        let feed = Feed<SaveSettlement>()
        state.withLock { $0.settlements.append(feed) }
        return feed.stream
    }

    func save(_ edit: DocumentEdit, readAt version: Int64) async throws -> SaveOutcome {
        enum Step {
            case answered(SaveOutcome)
            case failed
            case applied(ItemText, SaveOutcome)
        }
        let step: Step = state.withLock { state in
            state.saves.append(Save(edit: edit, readAt: version))
            state.shownAfterCopy = nil
            guard !state.deleted, var item = state.current else {
                return .answered(.refused(UnsentEdit(edit: edit, reason: "The item was deleted.")))
            }
            switch state.answer {
            case .failure: return .failed
            case .held(let reason): return .answered(.held(UnsentEdit(edit: edit, reason: reason)))
            case .refused(let reason): return .answered(.refused(UnsentEdit(edit: edit, reason: reason)))
            case .queued:
                return .answered(.queued)
            case .server, .serverWithoutVersion, .slow:
                if let limit = state.sizeLimit, let body = edit.body, body.count > limit {
                    return .answered(
                        .held(UnsentEdit(edit: edit, reason: "The text is too large to send. Shorten it to save it.")))
                }
                let stale = item.version > version
                let read = state.versions[version]
                var merged: [String] = []
                var kept: [String] = []
                var colliding: [String] = []
                func judge(_ name: String, sent: String?, read: String?, holds: String?, policy: MergePolicy) -> Bool {
                    guard let sent else { return false }
                    guard stale else { return true }
                    if sameBytes(sent, read) { return false }
                    guard !sameBytes(holds, read) else { return true }
                    colliding.append(name)
                    switch policy {
                    case .lastWriterWins:
                        merged.append(name)
                        return true
                    case .keepBothCopies:
                        kept.append(name)
                        return false
                    }
                }
                let takesTitle = judge(
                    "title", sent: edit.title, read: read?.title, holds: item.title, policy: state.titlePolicy)
                let takesBody = judge(
                    "body", sent: edit.body, read: read?.body, holds: item.body, policy: state.bodyPolicy)
                var copyID: String?
                if !kept.isEmpty {
                    let copy = "copy-\(state.copies.count + 1)"
                    state.copies[copy] = DocumentEdit(
                        title: kept.contains("title") ? edit.title : item.title,
                        body: kept.contains("body") ? edit.body : item.body)
                    copyID = copy
                }
                let before = item
                if takesTitle { item.title = edit.title }
                if takesBody { item.body = edit.body }
                let changed = !sameBytes(item.title, before.title) || !sameBytes(item.body, before.body)
                if changed {
                    item.version += 1
                    state.current = item
                    state.versions[item.version] = item
                }
                if copyID != nil, state.readsSentAfterCopy {
                    var shown = item
                    if let title = edit.title { shown.title = title }
                    if let body = edit.body { shown.body = body }
                    state.shownAfterCopy = shown
                }
                // The version this write made, which a later change does not move.
                let outcome: SaveOutcome
                if let copyID {
                    if case .serverWithoutVersion = state.answer {
                        outcome = .keptAsCopy(copyID: copyID, fields: colliding, copied: edit, version: version)
                    } else {
                        let copied = DocumentEdit(
                            title: kept.contains("title") ? edit.title : nil,
                            body: kept.contains("body") ? edit.body : nil)
                        outcome = .keptAsCopy(
                            copyID: copyID, fields: colliding, copied: copied, version: item.version)
                    }
                } else {
                    switch state.answer {
                    case .slow: outcome = .queued
                    case .serverWithoutVersion:
                        outcome = merged.isEmpty ? .saved(version: version) : .merged(version: version, fields: merged)
                    default:
                        outcome =
                            merged.isEmpty
                            ? .saved(version: item.version) : .merged(version: item.version, fields: merged)
                    }
                }
                state.answers.append(outcome)
                return changed ? .applied(item, outcome) : .answered(outcome)
            }
        }
        let pause = self.pause
        switch step {
        case .answered(let outcome):
            if let pause { try? await Task.sleep(for: pause) }
            return outcome
        case .failed: throw Failure()
        case .applied(let item, let outcome):
            let (tells, gate) = state.withLock { ($0.tellsSaves, $0.answerGate) }
            if tells { send(item) }
            await gate?.wait()
            if let other = state.withLock({ state -> String? in
                defer { state.otherWriterAfterSave = nil }
                return state.otherWriterAfterSave
            }) {
                change(body: other)
            }
            if let pause { try? await Task.sleep(for: pause) }
            return outcome
        }
    }

    /// Changes the item as another writer would, and tells every editor of it.
    func change(title: String? = nil, body: String? = nil, tell: Bool = true) {
        let item: ItemText? = state.withLock { state in
            guard var item = state.current else { return nil }
            state.shownAfterCopy = nil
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

    /// Puts a deleted item back from the Bin.
    func putBack() {
        state.withLock { $0.deleted = false }
    }

    func send(_ item: ItemText) {
        for feed in state.withLock({ $0.updates }) { feed.send(item) }
    }

    func settle(_ settlement: SaveSettlement) {
        for feed in state.withLock({ $0.settlements }) { feed.send(settlement) }
    }
}

/// A stream that knows how many of its elements its reader has finished handling: a reader that asks for the next
/// element has finished with every one before it.
final class Feed<Element: Sendable>: Sendable {
    private struct State {
        var pending: [Element] = []
        var waiting: CheckedContinuation<Element?, Never>?
        var delivered = 0
        var handled = 0
    }

    private let state = Mutex(State())

    var stream: AsyncStream<Element> { AsyncStream(unfolding: { await self.next() }) }

    var handled: Int { state.withLock { $0.handled } }

    func send(_ element: Element) {
        let waiting = state.withLock { state -> CheckedContinuation<Element?, Never>? in
            guard let waiting = state.waiting else {
                state.pending.append(element)
                return nil
            }
            state.waiting = nil
            state.delivered += 1
            return waiting
        }
        waiting?.resume(returning: element)
    }

    private func next() async -> Element? {
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                let ready = state.withLock { state -> Element?? in
                    state.handled = state.delivered
                    if Task.isCancelled { return .some(nil) }
                    guard !state.pending.isEmpty else {
                        state.waiting = continuation
                        return nil
                    }
                    state.delivered += 1
                    return state.pending.removeFirst()
                }
                if let ready { continuation.resume(returning: ready) }
            }
        } onCancel: {
            let waiting = state.withLock { state in
                defer { state.waiting = nil }
                return state.waiting
            }
            waiting?.resume(returning: nil)
        }
    }
}

@MainActor
final class FakePage: EditorPageDriving {
    var shown: [String] = []
    var held = PageHandOver<HandedOverText>.nothing
    private var holding: (handOver: Gate, handedOver: Gate)?
    /// The number of the latest showing, which the page's reports carry.
    private(set) var generation = 0

    func show(_ markdown: String) -> Int {
        shown.append(markdown)
        generation += 1
        return generation
    }

    /// How many times the session asked for the page's text.
    private(set) var handOvers = 0

    func handOver() async -> PageHandOver<HandedOverText> {
        handOvers += 1
        if let holding {
            await holding.handOver.wait()
            holding.handedOver.open()
        }
        return held
    }

    /// Holds the page's text when the session asks for it, until ``release()``.
    func hold() {
        holding = (Gate(), Gate())
    }

    /// Lets the held text go, and returns once the page has handed it over.
    func release() async {
        guard let holding else { return }
        holding.handOver.open()
        await holding.handedOver.wait()
    }
}

/// A wait that ends only when the test opens it, so an answer comes before or after a time limit by the test's choice
/// rather than by which of two sleeps wakes first.
@MainActor
final class Gate {
    private var isOpen = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        guard !isOpen else { return }
        await withCheckedContinuation { waiting.append($0) }
    }

    func open() {
        isOpen = true
        for continuation in waiting { continuation.resume() }
        waiting = []
    }
}

/// A speed guard's limit: `local` on a developer's Mac, or `ci` on the CI runner, which is several times slower.
///
/// The CI workflow sets `CI` for the tests (`TEST_RUNNER_CI`, since `xcodebuild` passes on only variables with that
/// prefix).
func speedLimit(_ local: Duration, ci: Duration) -> Duration {
    ProcessInfo.processInfo.environment["CI"] == nil ? local : ci
}

/// A folder for rescued text that the test removes afterwards.
struct Scratch {
    let directory = FileManager.default.temporaryDirectory.appending(path: "ItemEditorTests \(UUID().uuidString)")
    var rescue: TextRescue { TextRescue(directory: directory) }

    /// A rescue that cannot write, since its folder would be inside a file.
    var blocked: TextRescue {
        let file = directory.appending(path: "a file")
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: file.path, contents: Data())
        return TextRescue(directory: file.appending(path: "Unsaved Text"))
    }

    /// The files in the folder, by name.
    var files: [URL] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        return names.sorted().map { directory.appending(path: $0) }
    }

    /// The text of every file in the folder.
    var texts: [String] {
        files.compactMap { try? String(contentsOf: $0, encoding: .utf8) }.sorted()
    }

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
///
/// The limit counts only the time the wait had its turns on the main actor. The tests run side by side there, and one
/// that holds the main actor up holds up the work `condition` waits for as much as the wait itself: counting the stall
/// would end the wait with that work a few turns from done.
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

/// The Editor settings at their defaults, in a store of their own that the test never writes.
@MainActor
func untouchedPreferences() throws -> AppPreferences {
    AppPreferences(defaults: try #require(UserDefaults(suiteName: "ItemEditorTests.untouched")))
}

/// A session with typing saved only when the test says so.
@MainActor
func session(_ document: any ItemDocument, unsavedText: UnsavedText? = nil, rescue: TextRescue) -> EditorSession {
    EditorSession(document: document, unsavedText: unsavedText, rescue: rescue, saveDelay: .seconds(3600))
}

/// A page with a title's field, as the editor page has: what the person types reaches the session only when the page
/// tells it, so a test can leave typing on its way, as it is for a moment in the app.
@MainActor
final class TitlePage: EditorPageDriving {
    weak var session: EditorSession?
    /// What the field holds.
    private(set) var field = ""
    /// Whether the field holds typing the session has not been told of.
    private(set) var hasTypingOnItsWay = false
    /// Whether the person has typed in the field since the page last showed a title, as the page's own `typed` flag.
    private(set) var typed = false
    /// Whether an input method is composing in the field.
    var isComposing = false
    /// What the page answers when asked for its title, in place of its own answer.
    var titleHandOver: PageHandOver<String>?
    /// What happens in the session while the page answers an offer.
    var whileOffered: (@MainActor () async -> Void)?
    /// What happens once the field has taken an offered title, before the session hears that it did.
    var whenShown: (@MainActor () async -> Void)?
    /// How many offers the page leaves with no answer, as when its process ends under the call.
    var unansweredOffers = 0
    /// The titles the session set without asking, and those it offered.
    private(set) var set: [String] = []
    private(set) var offered: [String] = []
    private(set) var titleHandOvers = 0

    func show(_ markdown: String) -> Int { 1 }
    func handOver() async -> PageHandOver<HandedOverText> { .nothing }

    func setTitle(_ title: String) {
        set.append(title)
        field = title
        hasTypingOnItsWay = false
        typed = false
    }

    /// The person changes the field.
    ///
    /// The session hears of it with ``tell()``, or when it next asks the page.
    func type(_ title: String) {
        field = title
        hasTypingOnItsWay = true
        typed = true
    }

    /// The page's report of the typing reaches the session.
    func tell() {
        guard hasTypingOnItsWay else { return }
        hasTypingOnItsWay = false
        session?.titleEdited(field)
    }

    func offerTitle(_ title: String, replacing expected: String) async -> TitleShown {
        offered.append(title)
        // The answer takes a turn to come back, as it does from the page's own process.
        await Task.yield()
        await whileOffered?()
        if unansweredOffers > 0 {
            unansweredOffers -= 1
            return .unanswered
        }
        if isComposing { return .composing }
        tell()
        // As the page does: the field takes the offer unless the person has typed something else in it.
        let takes =
            !typed || field.utf8.elementsEqual(expected.utf8) || field.utf8.elementsEqual(title.utf8)
        guard takes else { return .typed }
        field = title
        typed = false
        await whenShown?()
        return .shown
    }

    func handOverTitle() async -> PageHandOver<String> {
        titleHandOvers += 1
        await Task.yield()
        if let titleHandOver { return titleHandOver }
        guard hasTypingOnItsWay else { return .nothing }
        hasTypingOnItsWay = false
        return .text(field)
    }
}

extension EditorPageController {
    /// Waits until the page has loaded and holds its text, then gives what it holds that it has not reported, or `nil`
    /// when it did not load within `timeout`.
    func loaded(timeout: Duration = .seconds(60)) async -> PageHandOver<HandedOverText>? {
        guard await eventually(timeout: timeout, { self.showsText }) else { return nil }
        return await handOver()
    }
}
