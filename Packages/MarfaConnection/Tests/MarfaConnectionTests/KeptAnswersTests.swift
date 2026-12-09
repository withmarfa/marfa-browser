import BrowserCore
import Foundation
import Marfa
import MarfaTesting
import Synchronization
import Testing

@testable import MarfaConnection

/// The package's driver, counting for each write how often the app asked it to keep the write's answer and to stop.
final class StopCountingKeeper: CopyKeeping {
    private struct State {
        var kept: [String: Int] = [:]
        var stopped: [String: Int] = [:]
        var afterSend: (@Sendable () async -> Void)?
    }

    let driver: CopyDriver
    private let state = Mutex(State())

    init(_ driver: CopyDriver) {
        self.driver = driver
    }

    var kept: [String: Int] { state.withLock { $0.kept } }
    var stopped: [String: Int] { state.withLock { $0.stopped } }

    /// What each send does once the driver has sent, such as the Marfa's answer being seen before the save looks.
    func afterSending(_ action: @escaping @Sendable () async -> Void) {
        state.withLock { $0.afterSend = action }
    }

    @concurrent func write<T: Sendable>(_ body: @concurrent @Sendable (WorkingCopy) async throws -> T) async throws -> T
    {
        try await driver.write(body)
    }

    @concurrent func writeKeepingAnswer(_ body: @concurrent @Sendable (WorkingCopy) async throws -> QueuedWrite)
        async throws -> QueuedWrite
    {
        let write = try await driver.writeKeepingAnswer(body)
        state.withLock { $0.kept[write.id, default: 0] += 1 }
        return write
    }

    @concurrent func stopKeepingAnswers(for ids: some Sequence<String>) async {
        let ids = Array(ids)
        state.withLock { state in
            for id in ids { state.stopped[id, default: 0] += 1 }
        }
        await driver.stopKeepingAnswers(for: ids)
    }

    @concurrent func sendNow() async -> SyncCounts {
        let counts = await driver.sendNow()
        let action = state.withLock { $0.afterSend }
        await action?()
        return counts
    }

    var counts: SyncCounts { driver.counts }
    func countChanges() -> AsyncStream<SyncCounts> { driver.countChanges() }
    @concurrent func catchUpNow() async -> Date? { await driver.catchUpNow() }
}

/// Every save that keeps its write's answer ends the keeping exactly once, whatever became of the save, so no answer
/// is kept for ever and none is released twice.
@Suite(.timeLimit(.minutes(1)))
struct KeptAnswersTests {
    enum Fate: String, CaseIterable, CustomTestStringConvertible, Sendable {
        case saved, merged, keptAsCopy, refused, held, dead, noAnswer

        var testDescription: String { rawValue }
    }

    private static func kind(_ outcome: SaveOutcome) -> String {
        switch outcome {
        case .saved: "saved"
        case .merged: "merged"
        case .keptAsCopy: "keptAsCopy"
        case .refused: "refused"
        case .held: "held"
        case .queued: "queued"
        }
    }

    private static func polled(
        timeout: Duration = .seconds(5), _ holds: @Sendable () async throws -> Bool
    ) async throws -> Bool {
        let end = ContinuousClock.now + timeout
        while ContinuousClock.now < end {
            if try await holds() { return true }
            try await Task.sleep(for: .milliseconds(20))
        }
        return try await holds()
    }

    private static func exactlyOneStop(_ keeper: StopCountingKeeper) -> Bool {
        let kept = keeper.kept
        return !kept.isEmpty && kept.values.allSatisfy { $0 == 1 }
            && Set(keeper.stopped.keys) == Set(kept.keys) && keeper.stopped.values.allSatisfy { $0 == 1 }
    }

    private static func fakeAnswering(_ fate: Fate) -> FakeCopy {
        let fake = Fixtures.fake([Fixtures.item("a", body: "Body")])
        switch fate {
        case .saved: break
        case .noAnswer: fake.verdict = { _ in .dead }
        case .merged: fake.verdict = { _ in .merged(fields: ["body"]) }
        case .keptAsCopy: fake.verdict = { _ in .conflicted(siblingId: "copy-1", fields: ["body"]) }
        case .refused: fake.verdict = { _ in .refused(Refusal(reason: "validation_error")) }
        case .held: fake.verdict = { _ in .blocked(reason: .credentialRefused) }
        case .dead: fake.verdict = { _ in .dead }
        }
        return fake
    }

    private static func expectedKind(_ fate: Fate) -> String {
        switch fate {
        case .saved: "saved"
        case .merged: "merged"
        case .keptAsCopy: "keptAsCopy"
        case .refused, .noAnswer: "refused"
        case .held, .dead: "held"
        }
    }

    @Test(arguments: Fate.allCases, [false, true])
    func eachSaveStopsKeepingItsAnswerOnce(fate: Fate, editorOpen: Bool) async throws {
        let fake = Self.fakeAnswering(fate)
        let keeper = StopCountingKeeper(driver(fake))
        if fate == .noAnswer {
            keeper.afterSending { [copy = fake.copy] in
                for write in (try? await copy.queue.all()) ?? [] { _ = try? await copy.queue.withdraw(write.id) }
            }
        }
        let document = MarfaDocuments(copy: fake.copy, keeper: keeper).document(for: "a")
        let settlements = document.settlements()
        let watcher = Task { for await _ in settlements {} }
        if !editorOpen {
            watcher.cancel()
            await watcher.value
        }

        let outcome = try await document.save(DocumentEdit(body: "typed"), readAt: 1)
        #expect(Self.kind(outcome) == Self.expectedKind(fate))
        #expect(try await Self.polled { Self.exactlyOneStop(keeper) }, "kept \(keeper.kept), stopped \(keeper.stopped)")
        // Whatever the driver does next, a write's answer is not released a second time.
        _ = await keeper.driver.sendNow()
        watcher.cancel()
        await watcher.value
        #expect(Self.exactlyOneStop(keeper), "kept \(keeper.kept), stopped \(keeper.stopped)")
        await keeper.driver.close()
    }

    @Test func aSaveWhoseAnswerTheSettlementsSawFirstStopsKeepingItOnce() async throws {
        let fake = Fixtures.fake([Fixtures.item("a", body: "Body")])
        let keeper = StopCountingKeeper(driver(fake))
        let document = MarfaDocument(id: "a", copy: fake.copy, keeper: keeper, patience: .seconds(5))
        let ledger = try #require(
            Mirror(reflecting: document).children.first { $0.label == "ledger" }?.value as? SettlementLedger)
        let settlements = document.settlements()
        let watcher = Task { for await _ in settlements {} }

        // The Marfa answers and the settlements take the answer before the save reads the queue, which then cannot be
        // read, so the save finds the answer only in the ledger.
        keeper.afterSending { [driver = keeper.driver] in
            let seen = try? await Self.polled { ledger.waiting.values.contains { $0.seen != nil } }
            if seen == true { await driver.close() }
        }
        let outcome = try await document.save(DocumentEdit(body: "typed"), readAt: 1)
        #expect(Self.kind(outcome) == "saved")
        #expect(ledger.waiting.isEmpty, "the save took the answer the settlements kept for it")
        #expect(keeper.kept.count == 1)
        #expect(Self.exactlyOneStop(keeper), "kept \(keeper.kept), stopped \(keeper.stopped)")
        watcher.cancel()
        await watcher.value
        #expect(Self.exactlyOneStop(keeper), "kept \(keeper.kept), stopped \(keeper.stopped)")
    }

    @Test func aSaveToldQueuedStopsKeepingItsAnswerOnceWhenTheEditorCloses() async throws {
        let fake = Fixtures.fake([Fixtures.item("a", body: "Body")])
        fake.verdict = { _ in nil }
        let keeper = StopCountingKeeper(driver(fake))
        let document = MarfaDocuments(copy: fake.copy, keeper: keeper).document(for: "a")
        let settlements = document.settlements()
        let watcher = Task { for await _ in settlements {} }
        #expect(try await document.save(DocumentEdit(body: "typed"), readAt: 1) == .queued)
        #expect(keeper.stopped.isEmpty, "the editor is still waiting for the answer")

        watcher.cancel()
        await watcher.value
        #expect(try await Self.polled { Self.exactlyOneStop(keeper) }, "kept \(keeper.kept), stopped \(keeper.stopped)")

        fake.verdict = { _ in .accepted }
        _ = await keeper.driver.sendNow()
        #expect(try await Self.polled { try await fake.copy.queue.all().isEmpty })
        #expect(Self.exactlyOneStop(keeper), "kept \(keeper.kept), stopped \(keeper.stopped)")
        await keeper.driver.close()
    }
}
