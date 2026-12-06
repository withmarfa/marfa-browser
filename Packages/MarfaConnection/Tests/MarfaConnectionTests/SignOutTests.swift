import BrowserCore
import Foundation
import Marfa
import MarfaTesting
import Observation
import Synchronization
import Testing

@testable import MarfaConnection

private let address = URL(string: "https://marfa.example.com")!
private let instance = "0b8a1c2e-5d3f-4a6b-9c7d-1e2f3a4b5c6d"

@MainActor
struct SignOutTests {
    private func open(
        _ fake: FakeCopy, keeper: RecordingKeeper = RecordingKeeper(), batches: [[String]] = []
    ) async -> Connection {
        let services = Connection.Services(
            describe: { _ in
                InstanceDescription(
                    name: "Home", version: "0.0.1", instanceId: instance, contract: 1, features: [])
            },
            openCopy: { _, _ in fake.copy }, keeper: { _ in keeper },
            queue: { BatchQueue(inner: $0.queue, batches: batches) })
        let stores = StoreLocation(
            root: FileManager.default.temporaryDirectory.appending(path: "signout-tests-\(UUID().uuidString)"))
        let connection = Connection(address: address, method: .key("a-key"), stores: stores, services: services)
        await connection.open()
        return connection
    }

    private func unsentFake() async throws -> FakeCopy {
        let fake = Fixtures.fake([Fixtures.item("a", title: "A")])
        fake.verdict = { _ in nil }
        _ = try await fake.copy.items.update("a", Edit(properties: ["title": .string("typed")], baseVersion: 1))
        return fake
    }

    /// A copy with one write the Marfa refused, which will never be sent.
    private func refusedFake() async throws -> FakeCopy {
        let fake = Fixtures.fake([Fixtures.item("a", title: "A")])
        fake.verdict = { _ in .refused(Refusal(reason: "validation_error")) }
        _ = try await fake.copy.items.update("a", Edit(properties: ["title": .string("x")], baseVersion: 1))
        _ = try await fake.copy.queue.drain()
        return fake
    }

    private func isOpen(_ connection: Connection) -> Bool {
        if case .open = connection.state { true } else { false }
    }

    @Test func theOpenCopyIsReadableAndTellsAReaderWhenASignOutClosesIt() async throws {
        let fake = Fixtures.fake([Fixtures.item("a")])
        let connection = await open(fake)
        let opened = try #require(connection.opened)
        #expect(opened.copy === fake.copy)
        #expect(opened.instance.id == instance)

        let told = Mutex(false)
        withObservationTracking {
            _ = connection.opened
        } onChange: {
            told.withLock { $0 = true }
        }
        let result = await connection.signOut(flushing: UnsavedText()) { _ in .stay }
        #expect(result == .signedOut(kept: 0, discarded: 0))
        #expect(told.withLock { $0 })
        #expect(connection.opened?.instance == nil)
    }

    @Test func withNothingUnsentItSignsOutWithoutAsking() async throws {
        let connection = await open(Fixtures.fake([Fixtures.item("a")]))
        var asked = false
        let result = await connection.signOut(flushing: UnsavedText()) { _ in
            asked = true
            return .stay
        }
        #expect(result == .signedOut(kept: 0, discarded: 0))
        #expect(!asked)
        #expect(!isOpen(connection))
    }

    @Test func textThatCannotBeKeptStopsTheSignOutBeforeAnythingElse() async throws {
        let connection = await open(try await unsentFake())
        let text = UnsavedText()
        _ = text.register("Note") { .failed(reason: "The disk is full.") }
        var asked = false
        let result = await connection.signOut(flushing: text) { _ in
            asked = true
            return .discard
        }
        guard case .stayedSignedIn(.textNotKept(let report)) = result else {
            Issue.record("The result was \(result).")
            return
        }
        #expect(report.failures.first?.reason == "The disk is full.")
        #expect(!asked)
        #expect(isOpen(connection))
    }

    @Test func textIsFlushedBeforeTheQueueIsRead() async throws {
        let fake = Fixtures.fake([Fixtures.item("a", title: "A")])
        fake.verdict = { _ in nil }
        let connection = await open(fake)
        let text = UnsavedText()
        _ = text.register("Note") { @MainActor in
            _ = try? await fake.copy.items.update("a", Edit(properties: ["title": .string("flushed")], baseVersion: 1))
            return .kept
        }
        var seen = 0
        let result = await connection.signOut(flushing: text) { question in
            seen = question.writes.count
            return .stay
        }
        #expect(seen == 1)
        #expect(result == .stayedSignedIn(.chose))
    }

    @Test func textTypedWhileTheChoiceIsMadeIsSavedAgainBeforeTheCopyCloses() async throws {
        let fake = try await unsentFake()
        let connection = await open(fake)
        let text = UnsavedText()
        var flushes = 0
        _ = text.register("Note") { @MainActor in
            flushes += 1
            return .kept
        }
        let result = await connection.signOut(flushing: text) { _ in .keepCopy }
        #expect(result == .signedOut(kept: 1, discarded: 0))
        #expect(flushes == 2)
    }

    @Test func aFieldThatCannotKeepTextTypedDuringTheChoiceKeepsThePersonSignedIn() async throws {
        let fake = try await unsentFake()
        let connection = await open(fake)
        let text = UnsavedText()
        var flushes = 0
        _ = text.register("Note") { @MainActor in
            flushes += 1
            return flushes == 1 ? .kept : .failed(reason: "The disk is full.")
        }
        let result = await connection.signOut(flushing: text) { _ in .keepCopy }
        guard case .stayedSignedIn(.textNotKept) = result else {
            Issue.record("The result was \(result).")
            return
        }
        #expect(isOpen(connection))
    }

    @Test func unsentWritesAreListedAndTheCallerDecides() async throws {
        let connection = await open(try await unsentFake())
        var asked: SignOutQuestion?
        let result = await connection.signOut(flushing: UnsavedText()) { question in
            asked = question
            return .stay
        }
        #expect(result == .stayedSignedIn(.chose))
        let question = try #require(asked)
        #expect(question.writes.count == 1)
        #expect(question.writes.first?.itemID == "a")
        #expect(question.writes.first?.standing == .waiting)
        #expect(question.choices == [.sendFirst, .keepCopy, .stay])
        #expect(question.message.contains("not reached your Marfa yet"))
        #expect(isOpen(connection))
    }

    @Test func keepingTheCopyLeavesTheWritesInIt() async throws {
        let fake = try await unsentFake()
        let connection = await open(fake)
        let result = await connection.signOut(flushing: UnsavedText()) { _ in .keepCopy }
        #expect(result == .signedOut(kept: 1, discarded: 0))
        #expect(fake.writes.count == 1)
        #expect(!isOpen(connection))
    }

    /// A kept write that a send carried while the question was on screen is told before the sign-out finishes.
    ///
    /// The send can be one the browser window started, which ends while the person reads the question.
    @Test func aKeptWriteSentWhileThePersonChoseIsToldBeforeTheSignOut() async throws {
        let fake = try await unsentFake()
        let connection = await open(fake)
        var questions: [SignOutQuestion] = []
        let result = await connection.signOut(flushing: UnsavedText()) { question in
            questions.append(question)
            guard questions.count == 1 else { return .signOut }
            fake.verdict = { _ in .accepted }
            _ = try? await fake.copy.queue.drain()
            return .keepCopy
        }
        #expect(questions.count == 2)
        let again = try #require(questions.last)
        #expect(again.writes.isEmpty)
        #expect(again.sentWhileKept == 1)
        #expect(again.title == "Some changes reached your Marfa")
        #expect(
            again.message
                == "One change you chose to keep on this Mac reached your Marfa while this Mac was signing out.")
        #expect(again.choices == [.signOut, .stay])
        #expect(result == .signedOut(kept: 0, discarded: 0))
        #expect(!isOpen(connection))
    }

    /// Discard Changes keeps the writes it does not take out, and one of those sent while the person chose is told too.
    @Test func aWriteADiscardKeptThatWasSentWhileThePersonChoseIsTold() async throws {
        let fake = Fixtures.fake([Fixtures.item("a", title: "A"), Fixtures.item("b", title: "B")])
        fake.verdict = { _ in .refused(Refusal(reason: "validation_error")) }
        _ = try await fake.copy.items.update("a", Edit(properties: ["title": .string("x")], baseVersion: 1))
        _ = try await fake.copy.queue.drain()
        fake.verdict = { _ in nil }
        _ = try await fake.copy.items.update("b", Edit(properties: ["title": .string("y")], baseVersion: 1))
        let connection = await open(fake)
        var questions: [SignOutQuestion] = []
        let result = await connection.signOut(flushing: UnsavedText()) { question in
            questions.append(question)
            guard questions.count == 1 else { return .signOut }
            fake.verdict = { _ in .accepted }
            _ = try? await fake.copy.queue.drain()
            return .discard
        }
        #expect(questions.first?.discards.map(\.itemID) == ["a"])
        #expect(questions.count == 2)
        let again = try #require(questions.last)
        #expect(again.writes.isEmpty)
        #expect(again.sentInstead == 0)
        #expect(again.sentWhileKept == 1)
        #expect(
            again.message
                == "Discarding changed what is left on this Mac. One change you chose to keep on this Mac reached your "
                + "Marfa while this Mac was signing out.")
        #expect(result == .signedOut(kept: 0, discarded: 1))
    }

    @Test func sendingFirstAsksAgainAboutWhatIsLeft() async throws {
        let fake = try await unsentFake()
        let keeper = RecordingKeeper()
        let connection = await open(fake, keeper: keeper)
        var rounds: [Int] = []
        let result = await connection.signOut(flushing: UnsavedText()) { question in
            rounds.append(question.writes.count)
            return rounds.count == 1 ? .sendFirst : .stay
        }
        #expect(keeper.sends == 1)
        #expect(rounds == [1, 1])
        #expect(result == .stayedSignedIn(.chose))
    }

    @Test func sendingFirstThatWorksSignsOutWithNothingLeft() async throws {
        let fake = Fixtures.fake([Fixtures.item("a", title: "A")])
        _ = try await fake.copy.items.update("a", Edit(properties: ["title": .string("typed")], baseVersion: 1))
        let services = Connection.Services(
            describe: { _ in
                InstanceDescription(
                    name: "Home", version: "0.0.1", instanceId: instance, contract: 1, features: [])
            },
            openCopy: { _, _ in fake.copy })
        let stores = StoreLocation(
            root: FileManager.default.temporaryDirectory.appending(path: "signout-tests-\(UUID().uuidString)"))
        let connection = Connection(address: address, method: .key("a-key"), stores: stores, services: services)
        await connection.open()
        let result = await connection.signOut(flushing: UnsavedText()) { _ in .sendFirst }
        #expect(result == .signedOut(kept: 0, discarded: 0))
    }

    @Test func aWriteThatWillNeverBeSentIsOfferedForDiscardNotSendingOrWaiting() async throws {
        let connection = await open(try await refusedFake())
        var asked: SignOutQuestion?
        _ = await connection.signOut(flushing: UnsavedText()) { question in
            asked = question
            return .stay
        }
        let question = try #require(asked)
        #expect(question.writes.first?.standing == .refused)
        #expect(question.neverSends.count == 1)
        #expect(question.willSend.isEmpty)
        #expect(question.choices == [.keepCopy, .discard, .stay])
        #expect(!question.message.contains("not reached your Marfa yet"))
        #expect(question.message.contains("will not be sent"))
    }

    @Test func aRefusedWriteNoLongerBlocksTheSignOutOnceThePersonDiscardsIt() async throws {
        let fake = try await refusedFake()
        let connection = await open(fake)
        let result = await connection.signOut(flushing: UnsavedText()) { question in
            question.choices.contains(.discard) ? .discard : .stay
        }
        #expect(result == .signedOut(kept: 0, discarded: 1))
        #expect(!isOpen(connection))
    }

    @Test func aWriteWaitingForASignInWillStillBeSentAndIsNotOfferedForDiscard() async throws {
        let fake = Fixtures.fake([Fixtures.item("a", title: "A")])
        fake.verdict = { _ in .blocked(reason: .credentialRefused, refusal: nil) }
        _ = try await fake.copy.items.update("a", Edit(properties: ["title": .string("x")], baseVersion: 1))
        _ = try await fake.copy.queue.drain()
        let connection = await open(fake)
        var asked: SignOutQuestion?
        _ = await connection.signOut(flushing: UnsavedText()) { question in
            asked = question
            return .stay
        }
        let question = try #require(asked)
        #expect(question.writes.first?.standing == .waitingForSignIn)
        #expect(question.willSend.count == 1)
        #expect(question.neverSends.isEmpty)
        #expect(question.choices == [.keepCopy, .stay])
    }

    @Test func discardingTakesOutOnlyWhatWillNeverBeSentAndKeepsTheRest() async throws {
        let fake = Fixtures.fake([Fixtures.item("a", title: "A"), Fixtures.item("b", title: "B")])
        fake.verdict = { write in write.itemId == "a" ? .refused(Refusal(reason: "validation_error")) : nil }
        _ = try await fake.copy.items.update("a", Edit(properties: ["title": .string("x")], baseVersion: 1))
        _ = try await fake.copy.items.update("b", Edit(properties: ["title": .string("y")], baseVersion: 1))
        _ = try await fake.copy.queue.drain()
        let connection = await open(fake)

        var asked: SignOutQuestion?
        let result = await connection.signOut(flushing: UnsavedText()) { question in
            asked = question
            return .discard
        }

        #expect(asked?.choices == [.sendFirst, .keepCopy, .discard, .stay])
        #expect(result == .signedOut(kept: 1, discarded: 1))
    }

    /// A copy holding an item made on this Mac whose create the Marfa set aside, and an edit of that item, which waits
    /// on the create.
    private func heldCreateWithEdit() async throws -> (fake: FakeCopy, create: String, edit: String) {
        let fake = Fixtures.fake([])
        fake.verdict = { write in write.kind == .createItem ? .blocked(reason: .keySpent) : nil }
        let create = try await fake.copy.items.create(Draft(type: "core.note", properties: ["title": .string("New")]))
        let item = try #require(create.itemId)
        let version = try await fake.copy.items.get(item)?.version ?? 0
        let edit = try await fake.copy.items.update(
            item, Edit(properties: ["body": .string("typed")], baseVersion: version))
        _ = try await fake.copy.queue.drain()
        let queue = try await fake.copy.queue.all()
        #expect(queue.first { $0.id == edit.id }?.dependsOn == [create.id])
        return (fake, create.id, edit.id)
    }

    @Test func aWriteWaitingOnOneThatWillNeverBeSentIsNotToldAsGoing() async throws {
        let (fake, create, edit) = try await heldCreateWithEdit()
        let connection = await open(fake)
        var asked: SignOutQuestion?
        _ = await connection.signOut(flushing: UnsavedText()) { question in
            asked = question
            return .stay
        }
        let question = try #require(asked)
        #expect(question.willSend.isEmpty)
        #expect(Set(question.neverSends.map(\.id)) == [create, edit])
        #expect(!question.choices.contains(.sendFirst))
        #expect(!question.message.contains("not reached your Marfa yet"))
        #expect(question.message.contains("2 changes"))
    }

    @Test func discardingTakesTheWritesThatWaitOnADiscardedOneAsTheQuestionSaid() async throws {
        let (fake, _, _) = try await heldCreateWithEdit()
        let connection = await open(fake)
        var asked: SignOutQuestion?
        let result = await connection.signOut(flushing: UnsavedText()) { question in
            asked = question
            return question.choices.contains(.discard) ? .discard : .stay
        }
        let question = try #require(asked)
        #expect(question.neverSends.count == 2)
        #expect(question.message.contains("Discard Changes removes 2 changes"))
        #expect(question.discards.count == 2)
        #expect(result == .signedOut(kept: 0, discarded: 2))
    }

    @Test func aDiscardThatTakesNothingAsksAgainWithoutOfferingDiscard() async throws {
        let (fake, create, _) = try await heldCreateWithEdit()
        let connection = await open(fake)
        var questions: [SignOutQuestion] = []
        let result = await connection.signOut(flushing: UnsavedText()) { question in
            questions.append(question)
            guard questions.count == 1 else { return .stay }
            // The write changes while the person chooses, so the copy no longer lets it go.
            _ = try? await fake.copy.queue.release(create)
            return .discard
        }
        #expect(result == .stayedSignedIn(.chose))
        #expect(questions.count == 2)
        let again = try #require(questions.last)
        #expect(again.retry == .nothingDiscarded)
        #expect(again.writes.allSatisfy { $0.standing == .waiting })
        #expect(again.choices == [.sendFirst, .keepCopy, .stay])
        #expect(again.message.hasPrefix("This Mac could not discard those changes."))
        #expect(!again.message.contains("Discard Changes"))
        #expect(isOpen(connection))
    }

    @Test func aDiscardThatLeavesAWriteToBeSentAsksAgainAndSaysItWillBeSent() async throws {
        let (fake, create, edit) = try await heldCreateWithEdit()
        // The create's first send reached the Marfa, so withdrawing it settles it as accepted and the edit goes on.
        let created = try #require(try await fake.copy.queue.all().first { $0.id == create }?.itemId)
        fake.landedCreates = [created]
        let connection = await open(fake)
        var questions: [SignOutQuestion] = []
        let result = await connection.signOut(flushing: UnsavedText()) { question in
            questions.append(question)
            return questions.count == 1 ? .discard : .stay
        }
        #expect(questions.count == 2)
        #expect(result == .stayedSignedIn(.chose))
        let again = try #require(questions.last)
        #expect(again.writes.map(\.id) == [edit])
        #expect(again.writes.first?.standing == .waiting)
        #expect(again.retry == .changed)
        #expect(again.message.hasPrefix("Discarding changed what is left on this Mac."))
        #expect(again.message.contains("not reached your Marfa yet"))
        #expect(again.choices == [.sendFirst, .keepCopy, .stay])
    }

    @Test func aWriteADiscardFreedIsToldBeforeATextSaveCanSendIt() async throws {
        let (fake, create, edit) = try await heldCreateWithEdit()
        let created = try #require(try await fake.copy.queue.all().first { $0.id == create }?.itemId)
        fake.landedCreates = [created]
        fake.verdict = { _ in .accepted }
        let connection = await open(fake)
        let text = UnsavedText()
        var flushes = 0
        // A field's save sends the queue, as a document's save does.
        _ = text.register("Note") { @MainActor in
            flushes += 1
            if flushes > 1 { _ = try? await fake.copy.queue.drain() }
            return .kept
        }
        var questions: [SignOutQuestion] = []
        let result = await connection.signOut(flushing: text) { question in
            questions.append(question)
            return questions.count == 1 ? .discard : .stay
        }
        #expect(result == .stayedSignedIn(.chose))
        #expect(questions.count == 2)
        let again = try #require(questions.last)
        #expect(again.retry == .changed)
        #expect(again.writes.map(\.id) == [edit])
        #expect(again.writes.first?.standing == .waiting)
        #expect(isOpen(connection))
    }

    @Test func aDiscardedWriteSentBeforeTheQueueIsReadAgainIsToldAndNothingIsLeftToKeep() async throws {
        let (fake, create, _) = try await heldCreateWithEdit()
        let created = try #require(try await fake.copy.queue.all().first { $0.id == create }?.itemId)
        fake.landedCreates = [created]
        fake.verdict = { _ in .accepted }
        let services = Connection.Services(
            describe: { _ in
                InstanceDescription(
                    name: "Home", version: "0.0.1", instanceId: instance, contract: 1, features: [])
            },
            openCopy: { _, _ in fake.copy }, keeper: { _ in RecordingKeeper() },
            queue: { SendingAfterWithdrawQueue(inner: $0.queue) })
        let stores = StoreLocation(
            root: FileManager.default.temporaryDirectory.appending(path: "signout-tests-\(UUID().uuidString)"))
        let connection = Connection(address: address, method: .key("a-key"), stores: stores, services: services)
        await connection.open()
        var questions: [SignOutQuestion] = []
        let result = await connection.signOut(flushing: UnsavedText()) { question in
            questions.append(question)
            return questions.count == 1 ? .discard : .signOut
        }
        #expect(questions.count == 2)
        let again = try #require(questions.last)
        #expect(again.writes.isEmpty)
        #expect(again.sentInstead == 1)
        #expect(again.title == "Some changes reached your Marfa")
        #expect(
            again.message
                == "Discarding changed what is left on this Mac. One change you chose to discard reached your Marfa "
                + "before this Mac could discard it.")
        #expect(again.choices == [.signOut, .stay])
        #expect(result == .signedOut(kept: 0, discarded: 1))
        #expect(!isOpen(connection))
    }

    @Test func aWriteThatWaitsOnAWriteThatNeedsAPermissionAndOnOneSetAsideIsDiscarded() throws {
        let grant = MissingGrant(kind: .type, name: "core.note", level: .write)
        let queue = [
            QueuedWrite(
                id: "needs", kind: .createItem, itemId: "n", idempotencyKey: "k1",
                verdict: .blocked(reason: .credentialRefused, refusal: Refusal(reason: "forbidden", grant: grant)),
                queuedAt: "2026-12-06T00:00:00Z"),
            QueuedWrite(
                id: "held", kind: .createItem, itemId: "h", idempotencyKey: "k2",
                verdict: .blocked(reason: .keySpent), queuedAt: "2026-12-06T00:00:01Z"),
            QueuedWrite(
                id: "link", kind: .createEdge, itemId: "n", toId: "h", idempotencyKey: "k3",
                dependsOn: ["needs", "held"], waiting: true, queuedAt: "2026-12-06T00:00:02Z"),
        ]
        let question = SignOutQuestion(writes: HeldWrite.unsent(in: queue))
        // Withdrawing `held` refuses `link`, which then can never go, so Discard Changes takes it.
        #expect(Set(question.discards.map(\.id)) == ["held", "link"])
        let words = "Discard Changes removes 2 changes that will not be sent and keeps the other one"
        #expect(question.message.contains(words))
    }

    /// A copy with two writes to rows of items `a` and `b`, which the Marfa answered as `verdict` says, and which the
    /// queue treats as one batch, as it does a row write's.
    private func batchedFake(_ verdict: Verdict) async throws -> (fake: FakeCopy, batch: [String]) {
        let fake = Fixtures.fake([Fixtures.item("a", title: "A"), Fixtures.item("b", title: "B")])
        fake.verdict = { _ in verdict }
        let first = try await fake.copy.items.update("a", Edit(properties: ["title": .string("x")], baseVersion: 1))
        let second = try await fake.copy.items.update("b", Edit(properties: ["title": .string("y")], baseVersion: 1))
        _ = try await fake.copy.queue.drain()
        return (fake, [first.id, second.id])
    }

    @Test func discardingARefusedBatchTakesItOnceAndSignsOut() async throws {
        let (fake, batch) = try await batchedFake(.refused(Refusal(reason: "validation_error")))
        let connection = await open(fake, batches: [batch])
        let result = await connection.signOut(flushing: UnsavedText()) { _ in .discard }
        #expect(result == .signedOut(kept: 0, discarded: 2))
    }

    @Test func withdrawingABatchSetAsideTakesItOnceAndSignsOut() async throws {
        let (fake, batch) = try await batchedFake(.blocked(reason: .keySpent))
        let connection = await open(fake, batches: [batch])
        let result = await connection.signOut(flushing: UnsavedText()) { _ in .discard }
        #expect(result == .signedOut(kept: 0, discarded: 2))
    }

    @Test func aWriteRefusedForAPermissionTheSignInLacksSaysWhatIsMissing() async throws {
        let fake = Fixtures.fake([Fixtures.item("a", title: "A")])
        let refusal = Refusal(
            reason: "forbidden", code: "forbidden", grant: MissingGrant(kind: .type, name: "core.note", level: .write))
        fake.verdict = { _ in .blocked(reason: .credentialRefused, refusal: refusal) }
        _ = try await fake.copy.items.update("a", Edit(properties: ["title": .string("x")], baseVersion: 1))
        _ = try await fake.copy.queue.drain()
        let connection = await open(fake)
        var asked: SignOutQuestion?
        _ = await connection.signOut(flushing: UnsavedText()) { question in
            asked = question
            return .stay
        }
        let question = try #require(asked)
        #expect(question.writes.first?.standing != .waitingForSignIn)
        #expect(question.willSend.isEmpty)
        #expect(!question.message.contains("sign in"))
        #expect(question.message.contains("core.note"))
    }

    @Test func theQuestionSaysWhatEachKindOfChangeIsAndWhatEachChoiceDoes() {
        let grant = MissingGrant(kind: .type, name: "core.task", level: .write)
        let question = SignOutQuestion(writes: [
            HeldWrite(id: "w1", itemID: "a", kind: .updateItem, standing: .waiting),
            HeldWrite(id: "w2", itemID: "b", kind: .updateItem, standing: .refused),
            HeldWrite(id: "w3", itemID: "c", kind: .createItem, standing: .held),
            HeldWrite(
                id: "w4", itemID: "c", kind: .updateItem, standing: .waitingOn("w3"), own: .waiting, dependsOn: ["w3"]),
            HeldWrite(id: "w5", itemID: "d", kind: .updateItem, standing: .needsPermission(grant)),
            HeldWrite(
                id: "w6", itemID: "d", kind: .addTag, standing: .waitingOn("w5"), own: .waiting, dependsOn: ["w5"]),
        ])
        #expect(question.choices == [.sendFirst, .keepCopy, .discard, .stay])
        #expect(question.discards.map(\.id) == ["w2", "w3", "w4"])
        #expect(
            question.message
                == "One change has not reached your Marfa yet. "
                + "Your sign-in does not allow changing items of type core.task, so your Marfa does not accept one "
                + "change. Your Marfa refused one change, so this Mac will not send it. "
                + "This Mac set aside one change and will not send it. "
                + "2 changes depend on changes that will not be sent, so this Mac will not send them either. "
                + "If you keep changes on this Mac, the ones that can still be sent go after you sign in to this Marfa "
                + "again. Discard Changes removes 3 changes that will not be sent and keeps the other 3 on this Mac.")
    }

    @Test func aWriteWaitingForASignInMakesTheWritesWaitingOnItWaitForTheSignInToo() throws {
        let queue = [
            QueuedWrite(
                id: "create", kind: .createItem, itemId: "n", idempotencyKey: "k1",
                verdict: .blocked(reason: .credentialRefused), queuedAt: "2026-12-06T00:00:00Z"),
            QueuedWrite(
                id: "edit", kind: .updateItem, itemId: "n", idempotencyKey: "k2", dependsOn: ["create"],
                waiting: true, queuedAt: "2026-12-06T00:00:01Z"),
        ]
        let standings = HeldWrite.unsent(in: queue).map(\.standing)
        #expect(standings == [.waitingForSignIn, .waitingForSignIn])
    }

    @Test func aWriteWaitingOnOneThatNeedsAPermissionIsNotOfferedForDiscard() throws {
        let grant = MissingGrant(kind: .type, name: "core.note", level: .write)
        let queue = [
            QueuedWrite(
                id: "create", kind: .createItem, itemId: "n", idempotencyKey: "k1",
                verdict: .blocked(reason: .credentialRefused, refusal: Refusal(reason: "forbidden", grant: grant)),
                queuedAt: "2026-12-06T00:00:00Z"),
            QueuedWrite(
                id: "edit", kind: .updateItem, itemId: "n", idempotencyKey: "k2", dependsOn: ["create"],
                waiting: true, queuedAt: "2026-12-06T00:00:01Z"),
        ]
        let question = SignOutQuestion(writes: HeldWrite.unsent(in: queue))
        #expect(question.writes.map(\.standing) == [.needsPermission(grant), .waitingOn("create")])
        #expect(question.discards.isEmpty)
        #expect(question.choices == [.keepCopy, .stay])
    }

    @Test func aQueueThatCannotBeReadStopsTheSignOut() async throws {
        let fake = Fixtures.fake([])
        let connection = await open(fake)
        await fake.copy.close()
        let result = await connection.signOut(flushing: UnsavedText()) { _ in .keepCopy }
        guard case .stayedSignedIn(.failed) = result else {
            Issue.record("The result was \(result).")
            return
        }
    }

    @Test func eachChoiceHasATitleAndEachReasonToStayHasWords() {
        #expect(UnsentChoice.sendFirst.title == "Send Now")
        #expect(UnsentChoice.keepCopy.title == "Keep on This Mac")
        #expect(UnsentChoice.discard.title == "Discard Changes")
        #expect(UnsentChoice.signOut.title == "Sign Out")
        #expect(UnsentChoice.stay.title == "Stay Signed In")
        #expect(StayReason.chose.words == nil)
        #expect(StayReason.failed("The queue could not be read.").words == "The queue could not be read.")
    }
}

@MainActor
struct PermissionsTests {
    private let service = "com.example.test"
    private let loopback = URL(string: "http://127.0.0.1:9")!

    @Test func aSignInThatHoldsEverythingIsNotShort() throws {
        let keychain = MemoryKeychain()
        let credential = try keychain.signIn(
            to: loopback, service: service, scopes: OwnerAccess.scopes + OwnerAccess.permissions.map(\.rawValue))
        let permissions = OwnerPermissions(credential: credential)
        #expect(!permissions.isShort)
        #expect(permissions.words == nil)
        #expect(permissions.grants(.keysManage) == true)
    }

    @Test func aSignInThatLeavesOutAPermissionSaysWhichAndHowToMendIt() throws {
        let keychain = MemoryKeychain()
        let granted = OwnerAccess.permissions.filter { $0 != .backupsManage }
        let credential = try keychain.signIn(
            to: loopback, service: service, scopes: OwnerAccess.scopes + granted.map(\.rawValue))
        let permissions = OwnerPermissions(credential: credential)
        #expect(permissions.grants(.backupsManage) == false)
        #expect(permissions.grants(.keysManage) == true)
        #expect(permissions.missing == [.backupsManage])
        #expect(permissions.words?.contains("managing backups") == true)
        #expect(permissions.words?.contains("sign in again") == true)
    }

    @Test func aKeyDoesNotSayWhatItHolds() {
        let permissions = OwnerPermissions.unknown
        #expect(permissions.grants(.keysManage) == nil)
        #expect(!permissions.isShort)
        #expect(permissions.words == nil)
    }

    @Test func aConnectionKnowsWhatItsKeptSignInHolds() async throws {
        let keychain = MemoryKeychain()
        _ = try keychain.signIn(to: loopback, service: service, scopes: OwnerAccess.scopes)
        let client = Authorization.Client.owner(
            name: "Test", redirect: AppKeychain.redirect(bundleIdentifier: service))
        let connection = Connection(
            address: loopback, method: .browser(client, keychain: keychain.keychain, service: service),
            stores: StoreLocation(
                root: FileManager.default.temporaryDirectory.appending(path: "perm-tests-\(UUID().uuidString)")),
            services: Connection.Services(
                describe: { _ in
                    InstanceDescription(
                        name: "Home", version: "0.0.1", instanceId: "0b8a1c2e-5d3f-4a6b-9c7d-1e2f3a4b5c6d",
                        contract: 1, features: [])
                },
                openCopy: { _, _ in WorkingCopy.fake().copy }))
        await connection.open()
        #expect(connection.permissions.isShort)
        #expect(connection.permissions.grants(.keysManage) == false)
        await connection.close()
    }
}

/// The stand-in's queue, with the writes of each batch withdrawn and discarded together, as the copy does a row write's
/// batch; a later call for a member already gone throws `queued_write_not_found`, as the copy does.
private struct BatchQueue: QueueEditing {
    let inner: Queue
    let batches: [[String]]

    func all() async throws -> [QueuedWrite] {
        try await inner.all()
    }

    func withdraw(_ id: String) async throws -> [String] {
        guard let batch = batches.first(where: { $0.contains(id) }) else { return try await inner.withdraw(id) }
        var withdrawn: [String] = []
        for member in batch { withdrawn += try await inner.withdraw(member) }
        return withdrawn
    }

    func discard(_ id: String) async throws -> Bool {
        guard let batch = batches.first(where: { $0.contains(id) }) else { return try await inner.discard(id) }
        var discarded = false
        for member in batch where try await inner.discard(member) { discarded = true }
        return discarded
    }
}

/// The stand-in's queue, sent once straight after each withdraw, as the package may send on its own between a withdraw
/// and the next read.
private struct SendingAfterWithdrawQueue: QueueEditing {
    let inner: Queue

    func all() async throws -> [QueuedWrite] {
        try await inner.all()
    }

    func withdraw(_ id: String) async throws -> [String] {
        let withdrawn = try await inner.withdraw(id)
        _ = try await inner.drain()
        return withdrawn
    }

    func discard(_ id: String) async throws -> Bool {
        try await inner.discard(id)
    }
}
