import BrowserCore
import Foundation
import Marfa
import MarfaTesting
import Synchronization
import Testing

@testable import MarfaConnection

/// A save larger than the Marfa takes in one request is held with its text, and goes once the text is smaller.
///
/// The fake copy does not count a request's bytes, so each test gives it the rule the package applies: the body's UTF-8
/// size against a limit. The real count is proved against a Marfa in `LiveHeldSaveTests`.
struct HeldForSizeTests {
    private static let limit: UInt64 = 1_000

    /// Refuses an update whose body is over `limit` bytes as the package does, and answers the rest as the Marfa would.
    private static func serverTaking(_ write: QueuedWrite) -> Verdict? {
        let size = UInt64((string(of: write.body["properties"]?.object?["body"]) ?? "").utf8.count)
        guard size > limit else { return .accepted }
        return .refused(
            Refusal(
                reason: "This write is \(size) bytes as a request, and this server takes \(limit).",
                code: "over_request_limit", requestLimit: RequestLimit(size: size, limit: limit)))
    }

    private func documents(_ fake: FakeCopy) -> MarfaDocuments {
        MarfaDocuments(copy: fake.copy, keeper: driver(fake), patience: .seconds(5), keyChangePause: .milliseconds(5))
    }

    private func updates(_ fake: FakeCopy) async throws -> [QueuedWrite] {
        try await fake.copy.queue.all().filter { $0.kind == .updateItem }
    }

    private func heldWords(_ outcome: SaveOutcome, _ edit: DocumentEdit) throws -> String {
        guard case .held(let unsent) = outcome else {
            Issue.record("The save was \(outcome), not held.")
            return ""
        }
        #expect(unsent.edit == edit, "The held save carries the text it was given.")
        return unsent.reason
    }

    @Test func theSizeInBytesNotTheCharactersDecidesWhatIsHeld() async throws {
        let fake = Fixtures.fake([Fixtures.item("a", body: "")])
        fake.verdict = Self.serverTaking
        let document = documents(fake).document(for: "a")

        let ascii = DocumentEdit(body: String(repeating: "e", count: 600))
        #expect(try await document.save(ascii, readAt: 1) == .saved(version: 2))

        // The same number of characters, which are two bytes each.
        let accented = DocumentEdit(body: String(repeating: "\u{E9}", count: 600))
        let reason = try heldWords(try await document.save(accented, readAt: 2), accented)
        #expect(reason.contains("isn’t saved to your Marfa"))
        #expect(reason.contains("200 bytes more"), "1,200 bytes sent against 1,000 taken: \(reason)")
        #expect(try await fake.copy.items.get("a")?.body == ascii.body, "The Marfa's text is the last saved.")
    }

    @Test func aTextJustAtTheLimitIsSentAndOneByteOverIsHeld() async throws {
        let fake = Fixtures.fake([Fixtures.item("a", body: "")])
        fake.verdict = Self.serverTaking
        let document = documents(fake).document(for: "a")
        let at = DocumentEdit(body: String(repeating: "x", count: Int(Self.limit - 2)) + "\u{E9}")
        #expect(at.body?.utf8.count == Int(Self.limit))
        #expect(try await document.save(at, readAt: 1) == .saved(version: 2))

        let over = DocumentEdit(body: String(repeating: "x", count: Int(Self.limit - 1)) + "\u{E9}")
        let reason = try heldWords(try await document.save(over, readAt: 2), over)
        #expect(reason.contains("1 byte more"), "\(reason)")
    }

    @Test func aHeldSaveStaysInTheQueueWithItsTextUntilAShorterOneIsAccepted() async throws {
        let fake = Fixtures.fake([Fixtures.item("a", body: "")])
        fake.verdict = Self.serverTaking
        let document = documents(fake).document(for: "a")
        let long = DocumentEdit(body: String(repeating: "\u{E9}", count: 800))
        _ = try heldWords(try await document.save(long, readAt: 1), long)

        let held = try await updates(fake)
        #expect(held.count == 1)
        guard case .refused? = held.first?.verdict else {
            Issue.record("The held write was \(String(describing: held.first?.verdict)), not refused.")
            return
        }
        #expect(string(of: held.first?.body["properties"]?.object?["body"]) == long.body, "The queue holds the text.")

        let short = DocumentEdit(body: String(repeating: "\u{E9}", count: 100))
        #expect(try await document.save(short, readAt: 1) == .saved(version: 2))
        #expect(try await updates(fake).isEmpty, "Nothing is held once the shorter text is accepted.")
        #expect(try await fake.copy.items.get("a")?.body == short.body)
    }

    @Test func moreTypingAfterAHeldSaveHoldsOnlyTheNewestTextAndSendsIt() async throws {
        let fake = Fixtures.fake([Fixtures.item("a", body: "")])
        fake.verdict = Self.serverTaking
        let document = documents(fake).document(for: "a")
        let first = DocumentEdit(body: String(repeating: "\u{E9}", count: 800))
        let second = DocumentEdit(body: first.body.map { $0 + "more" })
        _ = try heldWords(try await document.save(first, readAt: 1), first)
        _ = try heldWords(try await document.save(second, readAt: 1), second)

        let held = try await updates(fake)
        #expect(held.count == 1, "The older held text is not kept beside the newer.")
        #expect(string(of: held.first?.body["properties"]?.object?["body"]) == second.body)

        let short = DocumentEdit(body: "short")
        #expect(try await document.save(short, readAt: 1) == .saved(version: 2))
        #expect(try await updates(fake).isEmpty)
        #expect(try await fake.copy.items.get("a")?.body == "short")
    }

    @Test func aHeldBodyStaysWhenOnlyTheTitleIsSaved() async throws {
        let fake = Fixtures.fake([Fixtures.item("a", title: "Old", body: "")])
        fake.verdict = Self.serverTaking
        let document = documents(fake).document(for: "a")
        let long = DocumentEdit(body: String(repeating: "\u{E9}", count: 800))
        _ = try heldWords(try await document.save(long, readAt: 1), long)

        #expect(try await document.save(DocumentEdit(title: "New"), readAt: 1) == .saved(version: 2))
        let held = try await updates(fake)
        #expect(held.count == 1, "The body's text is still held.")
        #expect(string(of: held.first?.body["properties"]?.object?["body"]) == long.body)
    }

    @Test func aSaveMadeOfflineAndHeldForSizeWhenItIsSentKeepsItsTextAndClearsWithTheNextAccepted() async throws {
        let fake = Fixtures.fake([Fixtures.item("a", body: "")])
        fake.verdict = { _ in nil }
        let document = documents(fake).document(for: "a")
        let settlements = document.settlements()
        let long = DocumentEdit(body: String(repeating: "\u{E9}", count: 800))
        #expect(try await document.save(long, readAt: 1) == .queued, "Offline, the save waits in the queue.")

        fake.verdict = Self.serverTaking
        _ = try await fake.copy.queue.drain()
        let settled = await first(of: settlements) { _ in true }
        #expect(settled?.edit == long)
        guard case .held(let unsent)? = settled?.outcome else {
            Issue.record("The settlement was \(String(describing: settled?.outcome)), not held.")
            return
        }
        #expect(unsent.edit == long)
        #expect(try await updates(fake).count == 1, "The text is still in the queue.")

        let short = DocumentEdit(body: "short")
        #expect(try await document.save(short, readAt: 1) == .saved(version: 2))
        #expect(try await updates(fake).isEmpty)
    }

    /// A save reported as queued, then a newer save held for its size, then the older save's answer: held too.
    ///
    /// The ledger is the document's own, heard as the settlements hear it, so the older answer comes exactly after the
    /// newer save's.
    @Test func anOlderSaveHeldAfterANewerOneNeverTakesTheNewerTextOutOfTheQueue() async throws {
        let fake = Fixtures.fake([Fixtures.item("a", body: "")])
        fake.verdict = { _ in nil }
        let ledger = SettlementLedger()
        ledger.listen()
        let keeper = driver(fake)
        let document = MarfaDocument(
            id: "a", copy: fake.copy, keeper: keeper, patience: .seconds(5), keyChangePause: .milliseconds(5),
            ledger: ledger)
        let first = DocumentEdit(body: String(repeating: "\u{E9}", count: 800))
        let second = DocumentEdit(body: first.body.map { $0 + "more" })
        #expect(try await document.save(first, readAt: 1) == .queued)

        fake.verdict = Self.serverTaking
        _ = try heldWords(try await document.save(second, readAt: 1), second)
        let settled = await MarfaDocument.answered(copy: fake.copy, keeper: keeper, item: "a", ledger: ledger)
        #expect(settled.map(\.edit) == [first])

        let held = try await updates(fake)
        #expect(held.count == 1, "Only the newest held text stays in the queue.")
        #expect(string(of: held.first?.body["properties"]?.object?["body"]) == second.body)
    }

    @Test func twoHeldSavesAnsweredTogetherLeaveOnlyTheNewestInTheQueue() async throws {
        let fake = Fixtures.fake([Fixtures.item("a", body: "")])
        fake.verdict = { _ in nil }
        let ledger = SettlementLedger()
        ledger.listen()
        let keeper = driver(fake)
        let document = MarfaDocument(
            id: "a", copy: fake.copy, keeper: keeper, patience: .seconds(5), keyChangePause: .milliseconds(5),
            ledger: ledger)
        let first = DocumentEdit(body: String(repeating: "\u{E9}", count: 800))
        let second = DocumentEdit(body: first.body.map { $0 + "more" })
        #expect(try await document.save(first, readAt: 1) == .queued)
        #expect(try await document.save(second, readAt: 1) == .queued)

        fake.verdict = Self.serverTaking
        _ = try await fake.copy.queue.drain()
        let settled = await MarfaDocument.answered(copy: fake.copy, keeper: keeper, item: "a", ledger: ledger)
        #expect(Set(settled.map(\.edit)) == [first, second])

        let held = try await updates(fake)
        #expect(held.count == 1, "Only the newest held text stays in the queue.")
        #expect(string(of: held.first?.body["properties"]?.object?["body"]) == second.body)
    }

    @Test func aSaveTheCopyRefusesForItsSizeTakesTheOlderHeldTextOutOfTheQueue() async throws {
        let fake = Fixtures.fake([Fixtures.item("a", body: "")])
        fake.verdict = Self.serverTaking
        let keeper = ScriptedKeeper(driver(fake))
        let document = MarfaDocuments(
            copy: fake.copy, keeper: keeper, patience: .seconds(5), keyChangePause: .milliseconds(5)
        ).document(for: "a")
        let first = DocumentEdit(body: String(repeating: "\u{E9}", count: 800))
        _ = try heldWords(try await document.save(first, readAt: 1), first)
        #expect(try await updates(fake).count == 1)

        keeper.refusesNextQueue = true
        let second = DocumentEdit(body: first.body.map { $0 + "more" })
        let reason = try heldWords(try await document.save(second, readAt: 1), second)
        #expect(reason.contains("isn’t saved to your Marfa"))
        #expect(try await updates(fake).isEmpty, "No older text waits in the queue; the newest is with the editor.")
    }

    @Test func aHeldWriteTheCopyDidNotDiscardIsTriedAgainOnTheNextSave() async throws {
        let fake = Fixtures.fake([Fixtures.item("a", body: "")])
        fake.verdict = Self.serverTaking
        let keeper = ScriptedKeeper(driver(fake))
        let document = MarfaDocuments(
            copy: fake.copy, keeper: keeper, patience: .seconds(5), keyChangePause: .milliseconds(5)
        ).document(for: "a")
        let long = DocumentEdit(body: String(repeating: "\u{E9}", count: 800))
        _ = try heldWords(try await document.save(long, readAt: 1), long)

        keeper.failingWrites = 1
        #expect(try await document.save(DocumentEdit(body: "short"), readAt: 1) == .saved(version: 2))
        #expect(try await updates(fake).count == 1, "The discard failed, so the held write is still there.")

        #expect(try await document.save(DocumentEdit(body: "shorter"), readAt: 2) == .saved(version: 3))
        #expect(try await updates(fake).isEmpty, "The next save took it out.")
    }

    @Test func aHeldWriteIsReplacedOnlyByANewerTextOfEveryPartItCarried() {
        let ledger = SettlementLedger()
        ledger.holdForSize("w2", edit: DocumentEdit(body: "held"), order: 2)
        #expect(ledger.supersede(by: DocumentEdit(body: "older"), order: 1) == [])
        #expect(ledger.supersede(by: DocumentEdit(title: "title only"), order: 3) == [])
        #expect(ledger.supersede(by: DocumentEdit(body: "newer"), order: 3) == ["w2"])
        #expect(ledger.supersede(by: DocumentEdit(body: "newer"), order: 4) == ["w2"], "Until it is discarded.")
        ledger.discarded("w2")
        #expect(ledger.supersede(by: DocumentEdit(body: "newer"), order: 5) == [])

        ledger.holdForSize("w1", edit: DocumentEdit(body: "held before"), order: 1)
        #expect(ledger.supersede(by: DocumentEdit(), order: 0) == ["w1"], "A newer text already took its place.")
    }
}

/// A keeper over a driver that can refuse the next save as the copy refuses one over the request limit, and fail
/// writes such as a discard.
private final class ScriptedKeeper: CopyKeeping {
    private struct State {
        var refusesNextQueue = false
        var failingWrites = 0
    }

    private let driver: CopyDriver
    private let state = Mutex(State())

    init(_ driver: CopyDriver) { self.driver = driver }

    var refusesNextQueue: Bool {
        get { state.withLock { $0.refusesNextQueue } }
        set { state.withLock { $0.refusesNextQueue = newValue } }
    }

    var failingWrites: Int {
        get { state.withLock { $0.failingWrites } }
        set { state.withLock { $0.failingWrites = newValue } }
    }

    @concurrent func write<T: Sendable>(_ body: @concurrent @Sendable (WorkingCopy) async throws -> T) async throws -> T
    {
        let fails = state.withLock { state in
            defer { state.failingWrites = max(0, state.failingWrites - 1) }
            return state.failingWrites > 0
        }
        if fails { throw MarfaError.closed(message: "The copy is closing.") }
        return try await driver.write(body)
    }

    @concurrent func writeKeepingAnswer(_ body: @concurrent @Sendable (WorkingCopy) async throws -> QueuedWrite)
        async throws -> QueuedWrite
    {
        let refuses = state.withLock { state in
            defer { state.refusesNextQueue = false }
            return state.refusesNextQueue
        }
        if refuses {
            throw MarfaError.validation(
                code: SaveWords.overRequestLimit,
                message: "This write is 1,604 bytes as a request, and this server takes 1,000.", details: nil,
                server: nil)
        }
        return try await driver.writeKeepingAnswer(body)
    }

    @concurrent func stopKeepingAnswers(for ids: some Sequence<String>) async {
        await driver.stopKeepingAnswers(for: ids)
    }

    @concurrent func sendNow() async -> SyncCounts { await driver.sendNow() }
    var counts: SyncCounts { driver.counts }
    func countChanges() -> AsyncStream<SyncCounts> { driver.countChanges() }
    func standings(of writes: [QueuedWrite]) -> [String: WriteStanding] { driver.standings(of: writes) }
    @concurrent func catchUpNow() async -> Date? { await driver.catchUpNow() }
}
