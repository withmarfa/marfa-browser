import BrowserCore
import Foundation
import Marfa
import MarfaTesting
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
        #expect(HeldWrite.standing(of: try #require(held.first)) == .refused)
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

    @Test func aHeldWriteIsReplacedOnlyByATextThatWritesEveryPartItCarried() {
        let ledger = SettlementLedger()
        ledger.holdForSize("w1", edit: DocumentEdit(body: "older"))
        #expect(ledger.supersededBy(DocumentEdit(title: "title only")) == [])
        #expect(ledger.supersededBy(DocumentEdit(body: "newer")) == ["w1"])
        #expect(ledger.supersededBy(DocumentEdit(body: "newer")) == [], "A write is superseded once.")
    }
}
