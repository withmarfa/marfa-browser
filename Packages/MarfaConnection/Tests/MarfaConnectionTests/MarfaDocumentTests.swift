import BrowserCore
import Foundation
import Marfa
import MarfaTesting
import Synchronization
import TestSupport
import Testing

@testable import MarfaConnection

struct MarfaDocumentTests {
    private func documents(
        _ fake: FakeCopy, keeper: (any CopyKeeping)? = nil, patience: Duration = .seconds(5)
    ) -> MarfaDocuments {
        MarfaDocuments(
            copy: fake.copy, keeper: keeper ?? driver(fake), patience: patience, keyChangePause: .milliseconds(5))
    }

    @Test func readsTheTitleAndBodyByteForByte() async throws {
        let body = "line one  \r\nline two\t\r\n\u{00E9} and e\u{0301}\n\n"
        let fake = Fixtures.fake([Fixtures.item("a", title: "  Spaced  ", body: body, version: 4)])
        let text = try #require(try await documents(fake).document(for: "a").read())
        #expect(text.title == "  Spaced  ")
        #expect(sameBytes(text.body, body))
        #expect(text.version == 4)
        #expect(text.readOnly == false)
        #expect(text.hasTitleField)
    }

    @Test func aBodyThatDiffersOnlyInCompositionIsSavedAsTheBytesTyped() async throws {
        let decomposed = "caf\u{0065}\u{0301}\r\n"
        let composed = "caf\u{00E9}\r\n"
        for (stored, typed) in [(decomposed, composed), (composed, decomposed)] {
            let fake = Fixtures.fake([Fixtures.item("a", title: "Title", body: stored, version: 1)])
            #expect(stored == typed, "Swift counts the two texts as equal, which is why the test compares bytes.")
            let outcome = try await documents(fake).document(for: "a").save(DocumentEdit(body: typed), readAt: 1)
            #expect(outcome == .saved(version: try #require(try await fake.copy.items.get("a")).version))
            let write = try #require(fake.writes.last)
            let sent = string(of: write.body["properties"]?.object?["body"])
            #expect(sameBytes(sent, typed))
            #expect(!sameBytes(sent, stored))
        }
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

    @Test func aTypeWithNoTitleFieldNeverWritesATitleAndKeepsOneItHolds() async throws {
        let message = ItemType(
            id: "core.message", label: "Message",
            fields: [TypeField(name: "body", type: "string", declaredBy: "core.message")], bodyField: "body")
        var item = Fixtures.item("m", title: "Held", body: "Body", version: 2)
        item.type = message.id
        let fake = WorkingCopy.fake(items: [item], itemTypes: [Fixtures.note, message])
        let document = documents(fake).document(for: "m")
        let text = try #require(try await document.read())
        #expect(!text.hasTitleField)
        #expect(text.title == "Held")

        let outcome = try await document.save(DocumentEdit(title: "Typed", body: "Typed body"), readAt: 2)
        guard case .refused(let unsent) = outcome else {
            Issue.record("The save was \(outcome), not refused.")
            return
        }
        #expect(unsent.edit == DocumentEdit(title: "Typed", body: "Typed body"))
        #expect(unsent.reason == Words.saveNoTitleField.string)
        #expect(fake.writes.isEmpty)

        _ = try await document.save(DocumentEdit(body: "Typed body"), readAt: 2)
        let write = try #require(fake.writes.last)
        #expect(write.body["properties"]?.object?.members.map(\.key) == ["body"])
        #expect(try await fake.copy.items.get("m")?.properties["title"] == .string("Held"))
    }

    @Test func aSaveIsWrittenThroughTheKeeperAndSentAtOnce() async throws {
        let fake = Fixtures.fake([Fixtures.item("a", body: "Body")])
        let keeper = RecordingKeeper(copy: fake.copy)
        _ = try await documents(fake, keeper: keeper).document(for: "a").save(DocumentEdit(body: "x"), readAt: 1)
        #expect(keeper.writes == 1)
        #expect(keeper.sends == 1)
        #expect(fake.writes.count == 1)
    }

    @Test func aSaveTheDriverSendsReachesTheMarfaBeforeTheSaveAnswers() async throws {
        let fake = Fixtures.fake([Fixtures.item("a", body: "Body")])
        let driver = driver(fake)
        let outcome = try await documents(fake, keeper: driver).document(for: "a").save(
            DocumentEdit(body: "x"), readAt: 1)
        guard case .saved = outcome else {
            Issue.record("The save was \(outcome), not saved.")
            return
        }
        #expect(driver.counts == .none)
        await driver.close()
    }

    @Test func aSaveMadeOnceTheCopyIsClosingIsHeldWithItsText() async throws {
        let fake = Fixtures.fake([Fixtures.item("a", body: "Body")])
        let driver = driver(fake)
        let document = documents(fake, keeper: driver).document(for: "a")
        await driver.close()
        let edit = DocumentEdit(body: "typed as the window closed")
        let outcome = try await document.save(edit, readAt: 1)
        guard case .held(let unsent) = outcome else {
            Issue.record("The save was \(outcome), not held.")
            return
        }
        #expect(unsent.edit == edit)
        #expect(unsent.reason.contains("signing out"))
        #expect(fake.writes.isEmpty)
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
        #expect(
            outcome
                == .keptAsCopy(copyID: "copy-1", fields: ["body"], copied: DocumentEdit(body: "mine"), version: 1),
            "The fake's answer gives no strategy, so the whole edit is held for the copy.")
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
        #expect(unsent.reason.contains("more than your Marfa takes"))
    }

    @Test func aSaveBlockedUntilSigningInAgainStaysQueuedAndIsNotHeld() async throws {
        let fake = Fixtures.fake([Fixtures.item("a", body: "Body")])
        fake.verdict = { _ in .blocked(reason: .credentialRefused) }
        let document = documents(fake).document(for: "a")
        let settlements = document.settlements()
        #expect(try await document.save(DocumentEdit(body: "typed"), readAt: 1) == .queued)

        // The person signs in again: the write is released, and the Marfa takes it.
        fake.verdict = { _ in .accepted }
        let id = try #require(try await fake.copy.queue.all().first?.id)
        _ = try await fake.copy.queue.release(id, ifBlockedFor: .credentialRefused)
        _ = try await fake.copy.queue.drain()
        let settled = await first(of: settlements) { _ in true }
        #expect(settled?.edit == DocumentEdit(body: "typed"))
        guard case .saved? = settled?.outcome else {
            Issue.record("The settlement was \(String(describing: settled?.outcome)), not saved.")
            return
        }
    }

    @Test func aSaveRefusedForAPermissionTheSignInLacksSaysWhatIsMissing() async throws {
        let fake = Fixtures.fake([Fixtures.item("a", body: "Body")])
        let refusal = Refusal(
            reason: "forbidden", code: "forbidden", grant: MissingGrant(kind: .type, name: "core.note", level: .write))
        fake.verdict = { _ in .blocked(reason: .credentialRefused, refusal: refusal) }
        let edit = DocumentEdit(body: "typed")
        let outcome = try await documents(fake).document(for: "a").save(edit, readAt: 1)
        guard case .held(let unsent) = outcome else {
            Issue.record("The save was \(outcome), not held.")
            return
        }
        #expect(unsent.edit == edit)
        #expect(unsent.reason.contains("core.note"))
        #expect(!unsent.reason.contains("sign in again"))
    }

    @Test func eachHeldSaveSaysWhyAndThatThisMacWillNotSendIt() {
        for reason in BlockedReason.allCases where reason != .credentialRefused && reason != .keySpent {
            let words = SaveWords.blocked(reason)
            #expect(words.contains("will not send it"), "\(reason): \(words)")
            #expect(!words.contains("kept here"), "Only the editor knows where the text is: \(reason): \(words)")
        }
        for words in [SaveWords.gone, SaveWords.notHereYet, SaveWords.dead, SaveWords.closing, SaveWords.noAnswer] {
            #expect(!words.contains("kept here"), "\(words)")
        }
        #expect(!SaveWords.blocked(.recordUnread).contains("restored"))
        #expect(SaveWords.blocked(.credentialRefused).contains("after you sign in again"))
        // The next driver releases a write blocked on a spent key once more, so its words promise neither way.
        #expect(
            SaveWords.blocked(.keySpent)
                == "Your Marfa did not accept this change after this Mac sent it again. This Mac tries it once more "
                + "the next time it opens your Marfa.")
    }

    @Test func anAnswerReachesOnlyTheDocumentThatMadeTheSave() async throws {
        let fake = Fixtures.fake([Fixtures.item("a", body: "Body")])
        fake.verdict = { _ in nil }
        let source = documents(fake)
        let saving = source.document(for: "a")
        let other = source.document(for: "a")
        let otherSettlements = other.settlements()

        #expect(try await saving.save(DocumentEdit(body: "typed in one window"), readAt: 1) == .queued)
        fake.verdict = { _ in .accepted }
        _ = try await fake.copy.queue.drain()
        #expect(await first(of: otherSettlements, timeout: .milliseconds(500)) { _ in true } == nil)
    }

    @Test func anItemOpenedAgainNeverGetsTheAnswerToAClosedEditorsSave() async throws {
        let fake = Fixtures.fake([Fixtures.item("a", body: "Body")])
        fake.verdict = { _ in nil }
        let source = documents(fake)
        do {
            let closed = source.document(for: "a")
            #expect(try await closed.save(DocumentEdit(body: "typed before closing"), readAt: 1) == .queued)
        }
        let reopened = source.document(for: "a")
        let settlements = reopened.settlements()
        fake.verdict = { _ in .refused(Refusal(reason: "validation_error")) }
        _ = try await fake.copy.queue.drain()
        #expect(await first(of: settlements, timeout: .milliseconds(500)) { _ in true } == nil)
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

    @Test func anItemMovedToTheBinElsewhereIsReportedAsInTheBinAndAnUnsentEditIsKept() async throws {
        let fake = Fixtures.fake([Fixtures.item("a", body: "Body")])
        let document = try #require(documents(fake).document(for: "a") as? any DocumentPresenceReporting)
        let presence = document.presence()
        #expect(await first(of: presence) { $0 == .here } == .here)

        _ = try await fake.copy.items.delete("a")
        #expect(await first(of: presence) { $0 == .inBin } == .inBin)
        #expect(try await document.read() == nil)

        let edit = DocumentEdit(body: "typed after it went")
        let outcome = try await document.save(edit, readAt: 1)
        guard case .refused(let unsent) = outcome else {
            Issue.record("The save was \(outcome), not refused.")
            return
        }
        #expect(unsent.edit == edit)
        #expect(unsent.reason == Words.saveInBin.string)
        #expect(!unsent.reason.contains("deleted"))
    }

    @Test func anItemTheCopyNoLongerHoldsIsGoneAndAnUnsentEditIsKept() async throws {
        let fake = Fixtures.fake([Fixtures.item("a", body: "Body")])
        #expect(await MarfaDocument.presence(copy: fake.copy, id: "purged") == .gone)

        let document = documents(fake).document(for: "purged")
        let edit = DocumentEdit(body: "typed after it went")
        let outcome = try await document.save(edit, readAt: 1)
        guard case .refused(let unsent) = outcome else {
            Issue.record("The save was \(outcome), not refused.")
            return
        }
        #expect(unsent.edit == edit)
        #expect(unsent.reason == Words.saveGone.string)
    }

    @Test func anItemThatFailsToReadIsUnavailableNotNotHereYet() async throws {
        let fake = Fixtures.fake([Fixtures.item("a", body: "Body")])
        let document = try #require(documents(fake).document(for: "a") as? any DocumentPresenceReporting)
        let presence = document.presence()
        #expect(await first(of: presence) { $0 == .here } == .here)

        await fake.copy.close()
        let unavailable = await first(of: presence) { if case .unavailable = $0 { true } else { false } }
        guard case .unavailable(let reason) = unavailable else {
            Issue.record("The presence was \(String(describing: unavailable)), not unavailable.")
            return
        }
        #expect(!reason.isEmpty)
        #expect(await MarfaDocument.presence(copy: fake.copy, id: "a") != .notHereYet)
    }

    // MARK: Reading the item again for its presence

    /// The presence of an item as a test sets it, counting each read.
    private final class ScriptedPresence: Sendable {
        private struct State {
            var presence = DocumentPresence.here
            var reads = 0
        }

        private let state = Mutex(State())

        var reads: Int { state.withLock { $0.reads } }

        func set(_ presence: DocumentPresence) {
            state.withLock { $0.presence = presence }
        }

        func read() -> DocumentPresence {
            state.withLock { state in
                state.reads += 1
                return state.presence
            }
        }
    }

    private static let touchingA = CopyUpdate(
        reread: .parts(.init(rows: ChangedRows(items: ["a"]))), connection: .following)
    private static let touchingOther = CopyUpdate(
        reread: .parts(.init(rows: ChangedRows(items: ["b"]))), connection: .following)

    @Test func presenceIsReadAgainOnlyWhenAnUpdateTouchesTheItemOrTheConnectionChanges() async throws {
        let script = ScriptedPresence()
        let (updates, sink) = AsyncStream<CopyUpdate>.makeStream()
        let presence = MarfaDocument.presences(updates: updates, id: "a") { script.read() }
        #expect(await first(of: presence) { $0 == .here } == .here)
        #expect(script.reads == 1)

        // The first update shows a connection the stream has not seen, so it reads once.
        sink.yield(Self.touchingOther)
        #expect(await eventually { script.reads == 2 })
        // Once the connection is following, updates to other items and to the queue do not read the item.
        script.set(.gone)
        for _ in 0..<5 { sink.yield(Self.touchingOther) }
        sink.yield(CopyUpdate(reread: .parts(.init(queue: true)), connection: .following))
        sink.yield(CopyUpdate(reread: .parts(.init(rows: ChangedRows(removedItems: ["b"]))), connection: .following))
        // An update that touches the item reads it, and the presence changes as it did before.
        sink.yield(Self.touchingA)
        #expect(await first(of: presence) { $0 == .gone } == .gone)
        // Ending the stream waits for every update before it, so a read on an update that did not touch the item
        // cannot hide behind the assertion.
        sink.finish()
        for await _ in presence {}
        #expect(script.reads == 3, "the first read, the first update and the update that touched the item")
    }

    @Test func presenceIsReadAgainWhenTheConnectionDiffersFromTheLastOne() async throws {
        let script = ScriptedPresence()
        let (updates, sink) = AsyncStream<CopyUpdate>.makeStream()
        let presence = MarfaDocument.presences(updates: updates, id: "a") { script.read() }
        #expect(await first(of: presence) { $0 == .here } == .here)
        sink.yield(Self.touchingOther)
        #expect(await eventually { script.reads == 2 })
        sink.yield(Self.touchingOther)

        script.set(.notHereYet)
        sink.yield(CopyUpdate(reread: .parts(.init()), connection: .connecting))
        #expect(await first(of: presence) { $0 == .notHereYet } == .notHereYet)
        #expect(script.reads == 3, "the first read, the first update and the new connection")
        sink.finish()
    }

    @Test func anItemTheCopyHasNotFetchedYetStillReadsAsNotHereYet() async throws {
        let fake = Fixtures.fake([Fixtures.item("a", unreadable: "the copy has not been filled")])
        #expect(await MarfaDocument.presence(copy: fake.copy, id: "a") == .notHereYet)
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

    // MARK: Where the text went, from the queued write's own answer

    @Test func anEditThePackageMovedToAConflictedCopyIsReportedAsKeptInThatCopy() throws {
        let write = Self.answered(
            item: "copy-1", verdict: .accepted, version: 1, properties: ["body": .string("typed")])
        let outcome = MarfaDocument.outcome(
            of: write, standing: nil, edit: DocumentEdit(body: "typed"), fields: PartFields(), item: "a", readAt: 3)
        #expect(
            outcome
                == .keptAsCopy(copyID: "copy-1", fields: ["body"], copied: DocumentEdit(body: "typed"), version: 3))
    }

    @Test func aSavedVersionIsTheOneTheWriteItselfMade() async throws {
        let fake = Fixtures.fake([Fixtures.item("a", title: "Title", body: "Body", version: 1)])
        let keeper = ThenChangedElsewhere(copy: fake.copy, item: "a")
        let outcome = try await documents(fake, keeper: keeper).document(for: "a").save(
            DocumentEdit(body: "Mine"), readAt: 1)
        #expect(try #require(try await fake.copy.items.get("a")).version == 3)
        #expect(outcome == .saved(version: 2))
    }

    @Test func aMergedVersionIsTheOneTheWriteItselfMade() throws {
        let write = Self.answered(item: "a", verdict: .merged(fields: ["body"]), version: 7)
        let outcome = MarfaDocument.outcome(
            of: write, standing: nil, edit: DocumentEdit(body: "x"), fields: PartFields(), item: "a", readAt: 5)
        #expect(outcome == .merged(version: 7, fields: ["body"]))
    }

    @Test func anAnswerWithoutAVersionNeverClaimsMoreThanTheVersionRead() throws {
        var write = Self.answered(item: "a", verdict: .accepted, version: 9)
        write.answer = nil
        let outcome = MarfaDocument.outcome(
            of: write, standing: nil, edit: DocumentEdit(body: "x"), fields: PartFields(), item: "a", readAt: 4)
        #expect(outcome == .saved(version: 4))
    }

    /// A blocked save is queued while the driver will still send it, and held with its text once the driver says it
    /// will not.
    @Test(arguments: [
        (Verdict.blocked(reason: .keySpent), WriteStanding.willRelease, nil as String?),
        (.blocked(reason: .credentialRefused), .waitsForSignIn, nil),
        (.blocked(reason: .keySpent), .waitsForSignIn, nil),
        (.blocked(reason: .keySpent), .blocked(.keySpent), SaveWords.blocked(.keySpent)),
        (.blocked(reason: .failingAlone), .blocked(.failingAlone), SaveWords.blocked(.failingAlone)),
        (.blocked(reason: .credentialRefused), .waitsOn("create"), Words.heldWaitingOn.string),
    ])
    func aBlockedSaveIsQueuedOnlyWhileTheDriverWillStillSendIt(
        verdict: Verdict, standing: WriteStanding, held: String?
    ) {
        let write = Self.answered(item: "a", verdict: verdict, version: 2)
        let edit = DocumentEdit(body: "typed")
        let outcome = MarfaDocument.outcome(
            of: write, standing: standing, edit: edit, fields: PartFields(), item: "a", readAt: 1)
        #expect(outcome == held.map { .held(UnsentEdit(edit: edit, reason: $0)) })
    }

    @Test func aQueueThatCannotBeReadAfterTheSendLeavesTheSaveQueued() async throws {
        let fake = Fixtures.fake([Fixtures.item("a", body: "Body")])
        let keeper = ClosingKeeper(copy: fake.copy)
        let outcome = try await documents(fake, keeper: keeper).document(for: "a").save(
            DocumentEdit(body: "typed"), readAt: 1)
        #expect(outcome == .queued)
    }

    @Test func aWriteThatLeftTheQueueWithoutAnAnswerIsNeverReportedAsSaved() async throws {
        let fake = Fixtures.fake([Fixtures.item("a", body: "Body")])
        fake.verdict = { _ in nil }
        let ledger = SettlementLedger()
        ledger.listen()
        let edit = DocumentEdit(body: "typed")
        let write = try await fake.copy.items.updateAsRead(
            "a", Edit(properties: ["body": .string("typed")], baseVersion: 1))
        ledger.record(write: write.id, edit: edit, readAt: 1, fields: PartFields(), order: 1)
        #expect(ledger.tellQueued(write.id) == .told)

        fake.verdict = { _ in .dead }
        _ = try await fake.copy.queue.drain()
        #expect(try await fake.copy.queue.withdraw(write.id) == [write.id])

        let settled = await MarfaDocument.answered(
            copy: fake.copy, keeper: WritingKeeper(copy: fake.copy), item: "a", ledger: ledger)
        #expect(settled.count == 1)
        guard case .refused(let unsent)? = settled.first?.outcome else {
            Issue.record("The settlement was \(String(describing: settled.first)).")
            return
        }
        #expect(unsent.edit == edit)
    }

    @Test func anAnswerSeenBeforeTheSaveSaidQueuedIsGivenToTheSaveNotLost() throws {
        let ledger = SettlementLedger()
        let edit = DocumentEdit(body: "typed")
        ledger.record(write: "w1", edit: edit, readAt: 1, fields: PartFields(), order: 1)
        let answer = SettlementLedger.Answer(
            write: Self.answered(id: "w1", item: "a", verdict: .accepted, version: 2), standing: nil)
        ledger.noteAnswered(answer)
        #expect(ledger.tellQueued("w1") == .answered(answer))
        #expect(ledger.claim("w1") == nil)
    }

    @Test func aSaveTheQueueRefusesForItsSizeIsHeldWithTheSizeInWords() throws {
        let error = MarfaError.validation(
            code: "over_request_limit",
            message: "This write is 3,000,000 bytes as a request, and this server takes 1,048,576. "
                + "Make it smaller to send it.",
            details: nil, server: nil)
        let edit = DocumentEdit(body: String(repeating: "word ", count: 600_000))
        guard case .held(let unsent) = MarfaDocument.refusedAtQueue(error, edit: edit) else {
            Issue.record("A save over the request limit was not held.")
            return
        }
        #expect(unsent.edit == edit)
        #expect(unsent.reason.contains("2 MB more than your Marfa takes"))
    }

    @Test func aSaveTheQueueRefusesForItsSizeWithoutNumbersIsStillHeld() throws {
        let error = MarfaError.validation(
            code: "over_request_limit", message: "Too large.", details: nil, server: nil)
        guard case .held(let unsent) = MarfaDocument.refusedAtQueue(error, edit: DocumentEdit(body: "x")) else {
            Issue.record("A save over the request limit was not held.")
            return
        }
        #expect(unsent.reason.contains("more than your Marfa takes"))
    }

    @Test func anotherRefusalAtQueueTimeIsRefusedWithItsWords() throws {
        let error = MarfaError.validation(
            code: "invalid_properties", message: "body: Required", details: nil, server: nil)
        guard case .refused(let unsent) = MarfaDocument.refusedAtQueue(error, edit: DocumentEdit(body: "x")) else {
            Issue.record("The refusal was not passed on.")
            return
        }
        #expect(unsent.reason.contains("body: Required"))
    }

    /// A conflicted answer to a save of a title and a body, by an item type that names them `name` and `content`.
    private static func conflicted(
        strategy: JSONObject?, version: Int64? = 7
    ) -> (write: QueuedWrite, edit: DocumentEdit, fields: PartFields) {
        var item: JSONObject = ["id": .string("a")]
        if let version { item["version"] = .integer(version) }
        var answer: JSONObject = ["item": .object(item)]
        if let strategy {
            answer["conflict_resolution"] = .object([
                "fields": .array(strategy.keys.sorted().map(JSONValue.string)), "strategy": .object(strategy),
                "conflicted_copy_id": .string("copy-1"),
            ])
        }
        var write = answered(
            item: "a", verdict: .conflicted(siblingId: "copy-1", fields: ["content", "name"]), version: 0,
            properties: ["name": .string("Mine"), "content": .string("mine")])
        write.answer = .object(answer)
        return (write, DocumentEdit(title: "Mine", body: "mine"), PartFields(title: "name", body: "content"))
    }

    @Test func aCopyAnswerGivesThePartsThatWentToTheCopyByTheTypesFieldNames() throws {
        let (write, edit, fields) = Self.conflicted(strategy: [
            "content": .string("keep_both_copies"), "name": .string("last_writer_wins"),
        ])
        let outcome = MarfaDocument.outcome(
            of: write, standing: nil, edit: edit, fields: fields, item: "a", readAt: 3)
        #expect(
            outcome
                == .keptAsCopy(
                    copyID: "copy-1", fields: ["content", "name"], copied: DocumentEdit(body: "mine"), version: 7),
            "The title took the later writer's value on the item, at the version the write made.")
    }

    @Test func aCopyAnswerThatKeepsBothFieldsGivesTheWholeEdit() throws {
        let (write, edit, fields) = Self.conflicted(strategy: [
            "content": .string("keep_both_copies"), "name": .string("keep_both_copies"),
        ])
        let outcome = MarfaDocument.outcome(
            of: write, standing: nil, edit: edit, fields: fields, item: "a", readAt: 3)
        #expect(outcome == .keptAsCopy(copyID: "copy-1", fields: ["content", "name"], copied: edit, version: 7))
    }

    @Test func aCopyAnswerThatDoesNotSayWhereEachFieldWentGivesTheWholeEdit() throws {
        let noStrategy = Self.conflicted(strategy: nil)
        let otherNames = Self.conflicted(strategy: ["body": .string("keep_both_copies")])
        let noVersion = Self.conflicted(strategy: ["content": .string("keep_both_copies")], version: nil)
        for (write, edit, fields) in [noStrategy, otherNames, noVersion] {
            let outcome = MarfaDocument.outcome(
                of: write, standing: nil, edit: edit, fields: fields, item: "a", readAt: 3)
            #expect(outcome == .keptAsCopy(copyID: "copy-1", fields: ["content", "name"], copied: edit, version: 3))
        }
    }

    /// A write as the queue holds it once answered, with the answer's item at `version`.
    static func answered(
        id: String = "w1", item: String, verdict: Verdict, version: Int64,
        properties: JSONObject = ["body": .string("x")]
    ) -> QueuedWrite {
        let answer: JSONObject = ["item": .object(["id": .string(item), "version": .integer(version)])]
        return QueuedWrite(
            id: id, kind: .updateItem, itemId: item, baseVersion: 1, idempotencyKey: "key-\(id)", verdict: verdict,
            body: ["properties": .object(properties), "version": .integer(1)], answer: .object(answer),
            queuedAt: "2026-12-06T00:00:00Z")
    }

    @Test func aSaveMadeWhileTheCopyTakesANewSignInIsQueuedOnceItHasIt() async throws {
        let fake = Fixtures.fake([Fixtures.item("a", body: "Body")])
        let keeper = RecordingKeeper(copy: fake.copy)
        keeper.changeKey(forWrites: 3)
        let outcome = try await documents(fake, keeper: keeper).document(for: "a")
            .save(DocumentEdit(body: "typed during Allow More"), readAt: 1)
        if case .refused = outcome { Issue.record("A save the copy did not make was refused.") }
        #expect(keeper.writes == 1)
        #expect(keeper.sends == 1)
    }

    @Test func aSaveThatOutwaitsTheKeyChangeIsHeldWithItsText() async throws {
        let fake = Fixtures.fake([Fixtures.item("a", body: "Body")])
        let keeper = RecordingKeeper(copy: fake.copy)
        keeper.changeKey(forWrites: .max)
        let edit = DocumentEdit(body: "typed during Allow More")
        let outcome = try await documents(fake, keeper: keeper, patience: .milliseconds(200)).document(for: "a")
            .save(edit, readAt: 1)
        guard case .held(let unsent) = outcome else {
            Issue.record("The save was \(outcome), not held.")
            return
        }
        #expect(unsent.edit == edit)
        #expect(unsent.reason == SaveWords.keyChanging)
        #expect(keeper.writes == 0)
    }

    @Test func aSlowMarfaLeavesTheSaveQueuedAfterThePatience() async throws {
        let fake = Fixtures.fake([Fixtures.item("a", body: "Body")])
        let keeper = SlowKeeper(copy: fake.copy)
        let document = documents(fake, keeper: keeper, patience: .milliseconds(50)).document(for: "a")
        let outcome = try await document.save(DocumentEdit(body: "typed"), readAt: 1)
        #expect(outcome == .queued)
        keeper.finish()
    }
}

/// A keeper that writes to its copy and does nothing more unless a subclass says what a send does.
private class WritingKeeper: CopyKeeping, @unchecked Sendable {
    let copy: WorkingCopy

    init(copy: WorkingCopy) { self.copy = copy }

    @concurrent func write<T: Sendable>(_ body: @concurrent @Sendable (WorkingCopy) async throws -> T) async throws -> T
    {
        try await body(copy)
    }

    @concurrent func writeKeepingAnswer(_ body: @concurrent @Sendable (WorkingCopy) async throws -> QueuedWrite)
        async throws -> QueuedWrite
    {
        try await body(copy)
    }

    @concurrent func stopKeepingAnswers(for ids: some Sequence<String>) async {}

    @concurrent func sendNow() async -> SyncCounts {
        await send()
        return .none
    }

    @concurrent func send() async {}

    var counts: SyncCounts { .none }
    func countChanges() -> AsyncStream<SyncCounts> { AsyncStream { $0.finish() } }
    func standings(of writes: [QueuedWrite]) -> [String: WriteStanding] { [:] }
    @concurrent func catchUpNow() async -> Date? { nil }
}

/// A keeper whose send does not end until told to.
private final class SlowKeeper: WritingKeeper, @unchecked Sendable {
    private let gate = AsyncStream<Void>.makeStream()

    func finish() { gate.continuation.finish() }

    @concurrent override func send() async {
        for await _ in gate.stream {}
    }
}

/// A keeper that sends the queue, then lets another change of the item land, as a change made elsewhere would.
private final class ThenChangedElsewhere: WritingKeeper, @unchecked Sendable {
    private let item: String

    init(copy: WorkingCopy, item: String) {
        self.item = item
        super.init(copy: copy)
    }

    @concurrent override func send() async {
        _ = try? await copy.queue.drain()
        let version = (try? await copy.items.get(item))?.version ?? 0
        _ = try? await copy.items.update(item, Edit(properties: ["title": .string("Elsewhere")], baseVersion: version))
        _ = try? await copy.queue.drain()
    }
}

/// A keeper whose send closes the copy, so the queue cannot be read afterwards.
private final class ClosingKeeper: WritingKeeper, @unchecked Sendable {
    @concurrent override func send() async {
        await copy.close()
    }
}
