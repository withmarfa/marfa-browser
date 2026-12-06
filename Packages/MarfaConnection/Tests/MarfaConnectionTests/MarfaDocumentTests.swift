import BrowserCore
import Foundation
import Marfa
import MarfaTesting
import Testing

@testable import MarfaConnection

struct MarfaDocumentTests {
    private func documents(
        _ fake: FakeCopy, keeper: (any CopyKeeping)? = nil, patience: Duration = .seconds(5)
    ) -> MarfaDocuments {
        MarfaDocuments(copy: fake.copy, keeper: keeper, patience: patience)
    }

    @Test func readsTheTitleAndBodyByteForByte() async throws {
        let body = "line one  \r\nline two\t\r\n\u{00E9} and e\u{0301}\n\n"
        let fake = Fixtures.fake([Fixtures.item("a", title: "  Spaced  ", body: body, version: 4)])
        let text = try #require(try await documents(fake).document(for: "a").read())
        #expect(text.title == "  Spaced  ")
        #expect(text.body == body)
        #expect(text.version == 4)
        #expect(text.readOnly == false)
    }

    @Test func anItemTheCopyDoesNotHoldReadsAsNothing() async throws {
        let fake = Fixtures.fake([])
        #expect(try await documents(fake).document(for: "missing").read() == nil)
    }

    @Test func anItemOpenedBeforeItsFirstFillSaysItIsNotHereYet() async throws {
        let fake = Fixtures.fake([Fixtures.item("a", unreadable: "the copy has not been filled")])
        let document = documents(fake).document(for: "a")
        await #expect(throws: DataError.notHereYet) { _ = try await document.read() }
        let outcome = try await document.save(DocumentEdit(body: "typed early"), readAt: 1)
        guard case .held(let unsent) = outcome else {
            Issue.record("The save was \(outcome), not held.")
            return
        }
        #expect(unsent.edit == DocumentEdit(body: "typed early"))
        #expect(unsent.reason.contains("not on this Mac yet"))
        #expect(fake.writes.isEmpty)
    }

    @Test func aSaveSendsOnlyTheFieldsThatChangedBasedOnTheVersionRead() async throws {
        let fake = Fixtures.fake([Fixtures.item("a", title: "Title", body: "Body", version: 3)])
        let outcome = try await documents(fake).document(for: "a").save(DocumentEdit(body: "New body"), readAt: 3)
        #expect(outcome == .saved(version: try #require(try await fake.copy.items.get("a")).version))
        let write = try #require(fake.writes.last)
        #expect(write.baseVersion == 3)
        #expect(write.body["properties"]?.object?.members.map(\.key) == ["body"])
    }

    @Test func aSaveTheMarfaAcceptsCountsAsOneDrainAfterTheWrite() async throws {
        let fake = Fixtures.fake([Fixtures.item("a", body: "Body")])
        let keeper = RecordingKeeper()
        _ = try await documents(fake, keeper: keeper).document(for: "a").save(DocumentEdit(body: "x"), readAt: 1)
        #expect(keeper.sends == 1)
    }

    @Test func aSaveTheMarfaDoesNotAnswerYetIsQueuedAndSettlesLater() async throws {
        let fake = Fixtures.fake([Fixtures.item("a", body: "Body")])
        fake.verdict = { _ in nil }
        let document = documents(fake).document(for: "a")
        let settlements = document.settlements()

        let edit = DocumentEdit(body: "typed offline")
        let outcome = try await document.save(edit, readAt: 1)
        #expect(outcome == .queued)

        fake.verdict = { _ in .accepted }
        _ = try await fake.copy.queue.drain()
        let settled = await first(of: settlements) { _ in true }
        #expect(settled?.edit == edit)
        guard case .saved? = settled?.outcome else {
            Issue.record("The settlement was \(String(describing: settled)).")
            return
        }
    }

    @Test func aMergedSaveSaysWhichFieldsWereMerged() async throws {
        let fake = Fixtures.fake([Fixtures.item("a", body: "Body")])
        fake.verdict = { _ in .merged(fields: ["body"]) }
        let outcome = try await documents(fake).document(for: "a").save(DocumentEdit(body: "x"), readAt: 1)
        guard case .merged(_, let fields) = outcome else {
            Issue.record("The save was \(outcome), not merged.")
            return
        }
        #expect(fields == ["body"])
    }

    @Test func aConflictedSaveIsKeptAsACopyAndNamesIt() async throws {
        let fake = Fixtures.fake([Fixtures.item("a", body: "Body")])
        fake.verdict = { _ in .conflicted(siblingId: "copy-1", fields: ["body"]) }
        let outcome = try await documents(fake).document(for: "a").save(DocumentEdit(body: "mine"), readAt: 1)
        #expect(outcome == .keptAsCopy(copyID: "copy-1", fields: ["body"]))
    }

    @Test func aRefusedSaveGivesTheTextBackAndSaysWhy() async throws {
        let fake = Fixtures.fake([Fixtures.item("a", title: "Title", body: "Body")])
        let refusal = Refusal(
            reason: "validation_error", fields: [FieldRefusal(field: "title", message: "is too long.")])
        fake.verdict = { _ in .refused(refusal) }
        let edit = DocumentEdit(title: "A very long title", body: "kept body")
        let outcome = try await documents(fake).document(for: "a").save(edit, readAt: 1)
        guard case .refused(let unsent) = outcome else {
            Issue.record("The save was \(outcome), not refused.")
            return
        }
        #expect(unsent.edit == edit)
        #expect(unsent.reason.contains("title"))
        #expect(unsent.reason.contains("is too long."))
    }

    @Test func aSaveTooLargeForTheMarfaIsHeldWithItsText() async throws {
        let fake = Fixtures.fake([Fixtures.item("a", body: "Body")])
        let refusal = Refusal(
            reason: "request_too_large", requestLimit: RequestLimit(size: 3_000_000, limit: 1_000_000))
        fake.verdict = { _ in .refused(refusal) }
        let edit = DocumentEdit(body: String(repeating: "word ", count: 1000))
        let outcome = try await documents(fake).document(for: "a").save(edit, readAt: 1)
        guard case .held(let unsent) = outcome else {
            Issue.record("The save was \(outcome), not held.")
            return
        }
        #expect(unsent.edit == edit)
        #expect(unsent.reason.contains("at most"))
    }

    @Test func aSaveBlockedUntilSigningInAgainIsHeldWithItsText() async throws {
        let fake = Fixtures.fake([Fixtures.item("a", body: "Body")])
        fake.verdict = { _ in .blocked(reason: .credentialRefused) }
        let edit = DocumentEdit(body: "typed")
        let outcome = try await documents(fake).document(for: "a").save(edit, readAt: 1)
        guard case .held(let unsent) = outcome else {
            Issue.record("The save was \(outcome), not held.")
            return
        }
        #expect(unsent.edit == edit)
        #expect(unsent.reason.contains("sign in again"))
    }

    @Test func twoQuickSavesAreEachAnsweredAndNeitherLosesAField() async throws {
        let fake = Fixtures.fake([Fixtures.item("a", title: "Title", body: "Body")])
        let document = documents(fake).document(for: "a")
        async let first = document.save(DocumentEdit(title: "New title"), readAt: 1)
        async let second = document.save(DocumentEdit(body: "New body"), readAt: 1)
        let outcomes = try await [first, second]
        for outcome in outcomes {
            guard case .saved = outcome else {
                Issue.record("A save was \(outcome), not saved.")
                return
            }
        }
        let item = try #require(try await fake.copy.items.get("a"))
        #expect(item.title == "New title")
        #expect(item.body == "New body")
        #expect(fake.writes.count == 2)
    }

    @Test func anItemDeletedElsewhereIsReportedAndAnUnsentEditIsKept() async throws {
        let fake = Fixtures.fake([Fixtures.item("a", body: "Body")])
        let document = try #require(documents(fake).document(for: "a") as? any DocumentPresenceReporting)
        let presence = document.presence()
        #expect(await first(of: presence) { $0 == .here } == .here)

        _ = try await fake.copy.items.delete("a")
        #expect(await first(of: presence) { $0 == .gone } == .gone)
        #expect(try await document.read() == nil)

        let edit = DocumentEdit(body: "typed after it went")
        let outcome = try await document.save(edit, readAt: 1)
        guard case .refused(let unsent) = outcome else {
            Issue.record("The save was \(outcome), not refused.")
            return
        }
        #expect(unsent.edit == edit)
        #expect(unsent.reason.contains("deleted"))
    }

    @Test func aChangeMadeElsewhereReachesTheEditor() async throws {
        let fake = Fixtures.fake([Fixtures.item("a", title: "Title", body: "Body")])
        let document = documents(fake).document(for: "a")
        let updates = document.updates()
        _ = try await fake.copy.items.update(
            "a", Edit(properties: ["body": .string("Changed elsewhere")], baseVersion: 1))
        let text = await first(of: updates) { $0.body == "Changed elsewhere" }
        #expect(text?.id == "a")
    }

    @Test func aSlowMarfaLeavesTheSaveQueuedAfterThePatience() async throws {
        let fake = Fixtures.fake([Fixtures.item("a", body: "Body")])
        let keeper = SlowKeeper()
        let document = documents(fake, keeper: keeper, patience: .milliseconds(50)).document(for: "a")
        let outcome = try await document.save(DocumentEdit(body: "typed"), readAt: 1)
        #expect(outcome == .queued)
        keeper.finish()
    }
}

/// A keeper whose drain does not end until told to.
private final class SlowKeeper: CopyKeeping {
    private let gate = AsyncStream<Void>.makeStream()

    func finish() { gate.continuation.finish() }

    func hydrateIfNeeded(_ connection: CopyConnection) async {}

    func sendWrites() async -> QueueCounts {
        for await _ in gate.stream {}
        return .none
    }

    func counts() async -> QueueCounts { .none }
    func catchUpNow() async -> Date? { nil }
}
