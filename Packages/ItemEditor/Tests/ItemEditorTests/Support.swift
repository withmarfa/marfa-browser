import BrowserCore
import Foundation
import Synchronization
import Testing

@testable import ItemEditor

/// An item document that models what the data layer does against a Marfa, so the editor's saves meet realistic answers.
///
/// A save is based on the version it was read at. Where the part changed since, a body becomes a copy and the item keeps
/// its own text. With ``merges`` set, a part changed since is merged instead, as the Marfa merges text: where the other
/// change and this one touch different lines of a body, or different stretches of a title, the item keeps both. The
/// merged item is stored, sent on ``updates()`` and answered as `.merged(version:fields:)`. Texts are compared by their
/// UTF-8 bytes. The tests choose other answers with ``answer``.
final class FakeDocument: ItemDocument, Sendable {
    struct Save: Equatable, Sendable {
        var edit: DocumentEdit
        var readAt: Int64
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
        var copies: [String: DocumentEdit] = [:]
        var answer = Answer.server
        var merges = false
        var sizeLimit: Int?
        var pause: Duration?
        var answerGate: Gate?
        var tellsSaves = true
        var readPause: Duration?
        var reads = 0
        var otherWriterAfterSave: String?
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

    /// Whether a save of a part that changed since is merged with that change, rather than kept as a copy.
    var merges: Bool {
        get { state.withLock { $0.merges } }
        set { state.withLock { $0.merges = newValue } }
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

    /// How many reads have started.
    var reads: Int { state.withLock { $0.reads } }

    /// A body another writer saves just after the next save that applies, before that save answers.
    var otherWriterAfterSave: String? {
        get { state.withLock { $0.otherWriterAfterSave } }
        set { state.withLock { $0.otherWriterAfterSave = newValue } }
    }

    func read() async throws -> ItemText? {
        let (item, pause) = state.withLock { state in
            state.reads += 1
            return (state.deleted ? nil : state.current, state.readPause)
        }
        if let pause { try? await Task.sleep(for: pause) }
        return item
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
            case applied(ItemText, SaveOutcome)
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
            case .server, .serverWithoutVersion, .slow:
                if let limit = state.sizeLimit, let body = edit.body, body.count > limit {
                    return .answered(
                        .held(UnsentEdit(edit: edit, reason: "The text is too large to send. Shorten it to save it.")))
                }
                let read = state.versions[version]
                var merged: [String] = []
                if state.merges, item.version > version, let read {
                    if let mine = edit.title {
                        if !sameBytes(item.title, read.title), !sameBytes(item.title, mine) {
                            item.title = String(
                                String.UnicodeScalarView(
                                    Self.merge(
                                        base: Array((read.title ?? "").unicodeScalars),
                                        theirs: Array((item.title ?? "").unicodeScalars),
                                        mine: Array(mine.unicodeScalars))))
                            merged.append("title")
                        } else {
                            item.title = mine
                        }
                    }
                    if let mine = edit.body {
                        if !sameBytes(item.body, read.body), !sameBytes(item.body, mine) {
                            item.body = Self.mergeLines(base: read.body ?? "", theirs: item.body ?? "", mine: mine)
                            merged.append("body")
                        } else {
                            item.body = mine
                        }
                    }
                } else {
                    if let body = edit.body, item.version > version, !sameBytes(item.body, read?.body),
                        !sameBytes(item.body, body)
                    {
                        let copy = "copy-\(state.copies.count + 1)"
                        state.copies[copy] = DocumentEdit(title: edit.title, body: body)
                        return .answered(.keptAsCopy(copyID: copy, fields: ["body"]))
                    }
                    if let title = edit.title { item.title = title }
                    if let body = edit.body { item.body = body }
                }
                item.version += 1
                state.current = item
                state.versions[item.version] = item
                // The version this write made, which a later change does not move.
                let outcome: SaveOutcome =
                    switch state.answer {
                    case .serverWithoutVersion:
                        merged.isEmpty ? .saved(version: version) : .merged(version: version, fields: merged)
                    case .slow: .queued
                    default:
                        merged.isEmpty
                            ? .saved(version: item.version) : .merged(version: item.version, fields: merged)
                    }
                return .applied(item, outcome)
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

    /// Merges `mine` with `theirs`, both changed from `base`.
    ///
    /// Each side's changes are the stretches of `base` it replaced, found from the longest run of elements it shares
    /// with `base`. Every change goes in where it is, and a change both sides made alike goes in once. Where the two
    /// sides changed the same stretch differently, the text of `mine` stays.
    static func merge<Element: Equatable>(base: [Element], theirs: [Element], mine: [Element]) -> [Element] {
        typealias Change = (range: Range<Int>, replacement: [Element])
        func changes(_ side: [Element]) -> [Change] {
            let (n, m) = (base.count, side.count)
            var shared = Array(repeating: Array(repeating: 0, count: m + 1), count: n + 1)
            for i in stride(from: n - 1, through: 0, by: -1) {
                for j in stride(from: m - 1, through: 0, by: -1) {
                    shared[i][j] =
                        base[i] == side[j] ? shared[i + 1][j + 1] + 1 : max(shared[i + 1][j], shared[i][j + 1])
                }
            }
            var result: [Change] = []
            var (i, j) = (0, 0)
            var start: (base: Int, side: Int)?
            while i < n || j < m {
                if i < n, j < m, base[i] == side[j], shared[i][j] == shared[i + 1][j + 1] + 1 {
                    if let start { result.append((start.base..<i, Array(side[start.side..<j]))) }
                    start = nil
                    i += 1
                    j += 1
                    continue
                }
                if start == nil { start = (i, j) }
                if i < n, j == m || shared[i + 1][j] >= shared[i][j + 1] { i += 1 } else { j += 1 }
            }
            if let start { result.append((start.base..<i, Array(side[start.side..<j]))) }
            return result
        }
        func overlap(_ a: Change, _ b: Change) -> Bool {
            a.range.lowerBound == b.range.lowerBound
                || (a.range.lowerBound < b.range.upperBound && b.range.lowerBound < a.range.upperBound)
        }
        let mineChanges = changes(mine)
        var all = mineChanges
        for change in changes(theirs) {
            if let same = mineChanges.first(where: { overlap($0, change) }) {
                guard same.range == change.range, same.replacement == change.replacement else { return mine }
                continue
            }
            all.append(change)
        }
        var result: [Element] = []
        var at = 0
        for change in all.sorted(by: { $0.range.lowerBound < $1.range.lowerBound }) {
            result += base[at..<change.range.lowerBound] + change.replacement
            at = change.range.upperBound
        }
        return result + base[at...]
    }

    /// ``merge(base:theirs:mine:)`` by lines, which it compares by their bytes.
    static func mergeLines(base: String, theirs: String, mine: String) -> String {
        func lines(_ text: String) -> [[UInt8]] {
            text.utf8.split(separator: 10, omittingEmptySubsequences: false).map(Array.init)
        }
        let merged = merge(base: lines(base), theirs: lines(theirs), mine: lines(mine))
        return String(decoding: Array(merged.joined(separator: [10])), as: UTF8.self)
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

    /// Puts a deleted item back from the Bin.
    func putBack() {
        state.withLock { $0.deleted = false }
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

    func handOver() async -> PageHandOver {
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
    /// Whether an input method is composing in the field.
    var isComposing = false
    /// What the page answers when asked for its title, in place of its own answer.
    var titleHandOver: PageHandOver?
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
    func handOver() async -> PageHandOver { .nothing }

    func setTitle(_ title: String) {
        set.append(title)
        field = title
        hasTypingOnItsWay = false
    }

    /// The person changes the field.
    ///
    /// The session hears of it with ``tell()``, or when it next asks the page.
    func type(_ title: String) {
        field = title
        hasTypingOnItsWay = true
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
        guard field.utf8.elementsEqual(expected.utf8) else { return .typed }
        field = title
        await whenShown?()
        return .shown
    }

    func handOverTitle() async -> PageHandOver {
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
    func loaded(timeout: Duration = .seconds(60)) async -> PageHandOver? {
        guard await eventually(timeout: timeout, { self.showsText }) else { return nil }
        return await handOver()
    }
}
