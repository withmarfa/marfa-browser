import BrowserCore
import Foundation
import Marfa
import MarfaTesting
import Testing

@testable import MarfaConnection

/// The package's driver clears a write the Marfa accepted, merged or conflicted unless the app keeps its answer, so a
/// save still learns what became of it and a write nobody waits on leaves the queue.
@Suite(.timeLimit(.minutes(1)))
struct ClearedAnswersTests {
    private static func queued(_ fake: FakeCopy) async throws -> [QueuedWrite] {
        try await fake.copy.queue.all()
    }

    /// Polls the queue until `holds` is true of it, and says whether it was before `timeout`.
    private static func until(
        _ fake: FakeCopy, timeout: Duration = .seconds(5), _ holds: ([QueuedWrite]) -> Bool
    ) async throws -> Bool {
        let end = ContinuousClock.now + timeout
        while ContinuousClock.now < end {
            if holds(try await queued(fake)) { return true }
            try await Task.sleep(for: .milliseconds(20))
        }
        return holds(try await queued(fake))
    }

    /// Ends a document's settlements as an editor's close does: the task that reads them is cancelled.
    private static func closedEditor(_ document: any ItemDocument) async {
        let settlements = document.settlements()
        let watcher = Task { for await _ in settlements {} }
        watcher.cancel()
        await watcher.value
    }

    // MARK: A save's own answer

    @Test func anAcceptedSaveIsReportedSavedAndThenLeavesTheQueue() async throws {
        let fake = Fixtures.fake([Fixtures.item("a", body: "Body")])
        let driver = driver(fake)
        let document = MarfaDocuments(copy: fake.copy, keeper: driver).document(for: "a")
        let outcome = try await document.save(DocumentEdit(body: "typed"), readAt: 1)
        #expect(outcome == .saved(version: try #require(try await fake.copy.items.get("a")).version))
        #expect(try await Self.until(fake) { $0.isEmpty })
        await driver.close()
    }

    @Test func aMergedSaveKeepsItsFieldsAndThenLeavesTheQueue() async throws {
        let fake = Fixtures.fake([Fixtures.item("a", body: "Body")])
        fake.verdict = { _ in .merged(fields: ["body"]) }
        let driver = driver(fake)
        let document = MarfaDocuments(copy: fake.copy, keeper: driver).document(for: "a")
        let outcome = try await document.save(DocumentEdit(body: "typed"), readAt: 1)
        guard case .merged(_, let fields) = outcome else {
            Issue.record("The save was \(outcome), not merged.")
            return
        }
        #expect(fields == ["body"])
        #expect(try await Self.until(fake) { $0.isEmpty })
        await driver.close()
    }

    @Test func aConflictedSaveIsKeptAsACopyAndThenLeavesTheQueue() async throws {
        let fake = Fixtures.fake([Fixtures.item("a", body: "Body")])
        fake.verdict = { _ in .conflicted(siblingId: "copy-1", fields: ["body"]) }
        let driver = driver(fake)
        let document = MarfaDocuments(copy: fake.copy, keeper: driver).document(for: "a")
        let outcome = try await document.save(DocumentEdit(body: "mine"), readAt: 1)
        #expect(
            outcome
                == .keptAsCopy(copyID: "copy-1", fields: ["body"], copied: DocumentEdit(body: "mine"), version: 1))
        #expect(try await Self.until(fake) { $0.isEmpty })
        await driver.close()
    }

    @Test func aSaveToldQueuedStillGetsItsSettlementAndThenLeavesTheQueue() async throws {
        let fake = Fixtures.fake([Fixtures.item("a", body: "Body")])
        fake.verdict = { _ in nil }
        let driver = driver(fake)
        let document = MarfaDocuments(copy: fake.copy, keeper: driver).document(for: "a")
        let settlements = document.settlements()
        let edit = DocumentEdit(body: "typed offline")
        #expect(try await document.save(edit, readAt: 1) == .queued)

        fake.verdict = { _ in .accepted }
        await driver.sendNow()
        let settled = await first(of: settlements) { _ in true }
        #expect(settled?.edit == edit)
        guard case .saved? = settled?.outcome else {
            Issue.record("The settlement was \(String(describing: settled)).")
            return
        }
        #expect(try await Self.until(fake) { $0.isEmpty })
        await driver.close()
    }

    @Test func aRefusedSaveIsReportedAndStaysInTheQueue() async throws {
        let fake = Fixtures.fake([Fixtures.item("a", body: "Body")])
        fake.verdict = { _ in .refused(Refusal(reason: "validation_error")) }
        let driver = driver(fake)
        let document = MarfaDocuments(copy: fake.copy, keeper: driver).document(for: "a")
        let outcome = try await document.save(DocumentEdit(body: "typed"), readAt: 1)
        guard case .refused = outcome else {
            Issue.record("The save was \(outcome), not refused.")
            return
        }
        await driver.sendNow()
        let stays = try await Self.queued(fake)
        #expect(stays.count == 1)
        #expect(stays.first?.verdict == .refused(Refusal(reason: "validation_error")))
        await driver.close()
    }

    // MARK: After the editor closed

    @Test func aClosedEditorsWaitingWriteLeavesTheQueueOnceAccepted() async throws {
        let fake = Fixtures.fake([Fixtures.item("a", body: "Body")])
        fake.verdict = { _ in nil }
        let driver = driver(fake)
        let document = MarfaDocuments(copy: fake.copy, keeper: driver).document(for: "a")
        let settlements = document.settlements()
        let watcher = Task { for await _ in settlements {} }
        #expect(try await document.save(DocumentEdit(body: "typed before closing"), readAt: 1) == .queued)
        watcher.cancel()
        await watcher.value

        fake.verdict = { _ in .accepted }
        await driver.sendNow()
        #expect(try await Self.until(fake) { $0.isEmpty })
        await driver.close()
    }

    @Test func aClosedEditorsWaitingWriteThatIsRefusedStaysInTheQueue() async throws {
        let fake = Fixtures.fake([Fixtures.item("a", body: "Body")])
        fake.verdict = { _ in nil }
        let driver = driver(fake)
        let document = MarfaDocuments(copy: fake.copy, keeper: driver).document(for: "a")
        let settlements = document.settlements()
        let watcher = Task { for await _ in settlements {} }
        #expect(try await document.save(DocumentEdit(body: "typed before closing"), readAt: 1) == .queued)
        watcher.cancel()
        await watcher.value

        let refusal = Refusal(reason: "validation_error")
        fake.verdict = { _ in .refused(refusal) }
        await driver.sendNow()
        #expect(try await Self.until(fake) { $0.first?.verdict == .refused(refusal) })
        // The driver has the refusal, and clears what it clears as it does. The wait ends at once if it clears this.
        #expect(!(try await Self.until(fake, timeout: .milliseconds(300)) { $0.isEmpty }))
        #expect(try await Self.queued(fake).map(\.verdict) == [.refused(refusal)])
        await driver.close()
    }

    @Test func aSaveMadeAfterTheEditorClosedIsNotKeptForever() async throws {
        let fake = Fixtures.fake([Fixtures.item("a", body: "Body")])
        fake.verdict = { _ in nil }
        let driver = driver(fake)
        let document = MarfaDocuments(copy: fake.copy, keeper: driver).document(for: "a")
        await Self.closedEditor(document)
        #expect(try await document.save(DocumentEdit(body: "typed as it closed"), readAt: 1) == .queued)

        fake.verdict = { _ in .accepted }
        await driver.sendNow()
        #expect(try await Self.until(fake) { $0.isEmpty })
        await driver.close()
    }

    @Test func aLedgerNoOneHearsHandsBackItsSavesToldAsQueuedAndKeepsNoNewOnes() {
        let ledger = SettlementLedger()
        ledger.listen()
        ledger.listen()
        ledger.record(write: "w1", edit: DocumentEdit(body: "a"), readAt: 1, fields: PartFields(), order: 1, key: "k")
        ledger.record(write: "w2", edit: DocumentEdit(body: "b"), readAt: 1, fields: PartFields(), order: 2, key: "k")
        #expect(ledger.tellQueued("w1") == .told)
        #expect(ledger.stopListening().isEmpty, "another stream still hears the answers")
        #expect(ledger.stopListening() == ["w1"])
        #expect(ledger.waiting.keys.sorted() == ["w2"], "the save not told yet removes its own entry")
        #expect(ledger.tellQueued("w2") == .closed)
        #expect(ledger.waiting.isEmpty)
    }

    // MARK: Writes nobody waits on

    @Test @MainActor func anAcceptedTagWriteLeavesTheQueue() async throws {
        let fake = WorkingCopy.fake(items: [ShellFixtures.item("b")], itemTypes: [ShellFixtures.note])
        let driver = driver(fake)
        let backend = MarfaShellBackend(
            instanceID: "instance-a", address: try #require(URL(string: "https://marfa.example")),
            data: MarfaData(copy: fake.copy, keeper: driver), server: ScriptedServer(), reads: ScriptedReads())
        #expect(await backend.apply(.addTag("later"), to: ["b"]).failures.isEmpty)
        await driver.sendNow()
        #expect(try await Self.until(fake) { $0.isEmpty })
        #expect(fake.writes.map(\.verdict) == [.accepted])
        #expect(try await fake.copy.items.get("b")?.tags == ["later"])
        await driver.close()
    }
}
