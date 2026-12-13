import BrowserCore
import Foundation
import Marfa
import MarfaTesting
import Observation
import Synchronization
import TestSupport
import Testing

@testable import MarfaConnection

private let address = URL(string: "https://marfa.example.com")!
private let instance = "0b8a1c2e-5d3f-4a6b-9c7d-1e2f3a4b5c6d"

@MainActor
struct SignOutTests {
    private func open(_ fake: FakeCopy) async -> Connection {
        await open { _ in fake.copy }
    }

    private func open(_ copy: @escaping @Sendable (URL) async throws -> WorkingCopy) async -> Connection {
        let services = Connection.Services(
            describe: { _ in
                InstanceDescription(
                    name: "Home", version: "0.0.1", instanceId: instance, contract: 1, features: [])
            },
            openCopy: { store, _ in try await copy(store) })
        let stores = StoreLocation(
            root: FileManager.default.temporaryDirectory.appending(path: "signout-tests-\(UUID().uuidString)"))
        let connection = Connection(address: address, method: .key("a-key"), stores: stores, services: services)
        await connection.open()
        return connection
    }

    /// How many writes the person discarded, when the sign-out happened.
    ///
    /// A stand-in copy has no store on disk, and the driver counts the writes kept in the store once the copy has
    /// closed, so `kept` is 0 here; ``keptWritesAreCountedInTheStoreOnDisk()`` checks `kept` with a real store.
    private func discarded(_ result: SignOutResult) -> Int? {
        if case .signedOut(_, let discarded, _, _) = result { discarded } else { nil }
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
        #expect(discarded(result) == 0)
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
        #expect(question.isWaitingOnly)
        #expect(question.choices == [.signOut, .sendFirst, .stay])
        #expect(question.title == "Sign out with one change waiting to send?")
        #expect(question.message == "It stays on this Mac and sends when you sign in to marfa.example.com again.")
        #expect(question.title(of: .stay) == "Cancel")
        #expect(question.decision(for: .signOut) == .keepStore)
        #expect(isOpen(connection))
    }

    @Test func keepingTheCopyLeavesTheWritesInIt() async throws {
        let fake = try await unsentFake()
        let connection = await open(fake)
        let result = await connection.signOut(flushing: UnsavedText()) { _ in .keepCopy }
        #expect(discarded(result) == 0)
        #expect(fake.writes.count == 1)
        #expect(fake.writes.allSatisfy { $0.verdict == nil })
        #expect(!isOpen(connection))
    }

    @Test func keptWritesAreCountedInTheStoreOnDisk() async throws {
        let connection = await open { store in
            let copy = try await WorkingCopy.open(store: store)
            _ = try await copy.items.create(Draft(type: "core.note", properties: ["title": .string("Kept")]))
            return copy
        }
        guard isOpen(connection) else {
            Issue.record("The copy did not open: \(connection.state).")
            return
        }
        var asked: SignOutQuestion?
        let result = await connection.signOut(flushing: UnsavedText()) { question in
            asked = question
            return .keepCopy
        }
        #expect(asked?.writes.count == 1)
        #expect(result == .signedOut(kept: 1, discarded: 0))
    }

    /// A kept write that a send carried while the question was on screen reached the Marfa, so nothing is left to ask
    /// about and the sign-out goes on.
    @Test func aKeptWriteSentWhileThePersonChoseLeavesNothingToAskAbout() async throws {
        let fake = try await unsentFake()
        let connection = await open(fake)
        var questions = 0
        let result = await connection.signOut(flushing: UnsavedText()) { _ in
            questions += 1
            fake.verdict = { _ in .accepted }
            _ = try? await fake.copy.queue.drain()
            return .keepCopy
        }
        #expect(questions == 1)
        #expect(result == .signedOut(kept: 0, discarded: 0))
        #expect(!isOpen(connection))
    }

    /// A write a discard kept that was sent while the person chose reached the Marfa, so the sign-out goes on.
    @Test func aWriteADiscardKeptThatWasSentWhileThePersonChoseLeavesNothingToAskAbout() async throws {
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
            fake.verdict = { _ in .accepted }
            _ = try? await fake.copy.queue.drain()
            return .discard
        }
        #expect(questions.first?.discards.map(\.itemID) == ["a"])
        #expect(questions.count == 1)
        #expect(result == .signedOut(kept: 0, discarded: 1))
    }

    /// After Keep on This Mac, a write that stands differently is asked about again; Send Now then sends and asks again
    /// about what is left, rather than signing out with it.
    @Test func keepingThenSendingFirstAsksAgainAboutWhatIsLeft() async throws {
        let fake = try await unsentFake()
        let connection = await open(fake)
        var questions: [SignOutQuestion] = []
        let result = await connection.signOut(flushing: UnsavedText()) { question in
            questions.append(question)
            switch questions.count {
            case 1:
                // The Marfa refuses the write while the person chooses.
                fake.verdict = { _ in .refused(Refusal(reason: "validation_error")) }
                _ = try? await fake.copy.queue.drain()
                return .keepCopy
            case 2: return .sendFirst
            default: return .keepCopy
            }
        }
        #expect(questions.count == 3)
        #expect(questions[1].writes.first?.standing == .refused)
        #expect(questions[2].writes.first?.standing == .refused)
        #expect(questions[2].choices == [.keepCopy, .discard, .stay])
        #expect(discarded(result) == 0)
        #expect(fake.writes.count == 1)
    }

    @Test func aSaveMadeWhileThePersonChoosesIsHeldWithItsTextAndOneMadeByTheTextSaveIsWritten() async throws {
        let fake = try await unsentFake()
        let connection = await open(fake)
        let driver = try #require(connection.opened?.driver)
        let documents = MarfaDocuments(copy: fake.copy, keeper: driver, patience: .milliseconds(200))
        let text = UnsavedText()
        var flushOutcomes: [SaveOutcome] = []
        _ = text.register("Note") { @MainActor in
            guard flushOutcomes.isEmpty else { return .kept }
            let outcome = try? await documents.document(for: "a").save(DocumentEdit(body: "from the field"), readAt: 1)
            flushOutcomes.append(outcome ?? .queued)
            return .kept
        }
        var asideOutcome: SaveOutcome?
        let result = await connection.signOut(flushing: text) { _ in
            asideOutcome = try? await documents.document(for: "a").save(DocumentEdit(title: "typed aside"), readAt: 1)
            return .stay
        }
        #expect(result == .stayedSignedIn(.chose))
        #expect(flushOutcomes.count == 1)
        #expect(fake.writes.contains { $0.body["properties"]?.object?["body"]?.string == "from the field" })
        guard case .held(let unsent)? = asideOutcome else {
            Issue.record("The save made while the person chose was \(String(describing: asideOutcome)).")
            return
        }
        #expect(unsent.edit == DocumentEdit(title: "typed aside"))
        #expect(!fake.writes.contains { $0.body["properties"]?.object?["title"]?.string == "typed aside" })
    }

    @Test func stayingSignedInLeavesTheDriverTakingAndSendingWrites() async throws {
        let fake = try await unsentFake()
        let connection = await open(fake)
        let driver = try #require(connection.opened?.driver)
        let result = await connection.signOut(flushing: UnsavedText()) { _ in .stay }
        #expect(result == .stayedSignedIn(.chose))
        fake.verdict = { _ in .accepted }
        _ = try await driver.updateAsRead("a", Edit(properties: ["body": .string("after")], baseVersion: 1))
        let counts = await driver.sendNow()
        #expect(counts == .none)
        #expect(isOpen(connection))
    }

    @Test func sendingFirstAsksAgainAboutWhatIsLeft() async throws {
        let fake = try await unsentFake()
        let connection = await open(fake)
        var rounds: [Int] = []
        let result = await connection.signOut(flushing: UnsavedText()) { question in
            rounds.append(question.writes.count)
            return rounds.count == 1 ? .sendFirst : .stay
        }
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
        #expect(question.isWaitingOnly, "A write that sends after the next sign-in loses nothing by signing out.")
        #expect(question.choices == [.signOut, .stay])
        #expect(question.decision(for: .signOut) == .keepStore)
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
        #expect(discarded(result) == 1)
        #expect(asked?.discards.map(\.itemID) == ["a"])
    }

    /// A copy holding an item made on this Mac whose create the Marfa set aside, and an edit of that item, which waits
    /// on the create.
    private func heldCreateWithEdit() async throws -> (fake: FakeCopy, create: String, edit: String) {
        let fake = Fixtures.fake([])
        fake.verdict = { write in write.kind == .createItem ? .blocked(reason: .failingAlone) : nil }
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

    /// A copy holding one new item whose create the Marfa set aside as `failingAlone`, with no write waiting on it.
    private func heldCreate(landed: Bool) async throws -> (fake: FakeCopy, item: String) {
        let fake = Fixtures.fake([])
        fake.verdict = { write in write.kind == .createItem ? .blocked(reason: .failingAlone) : nil }
        let create = try await fake.copy.items.create(Draft(type: "core.note", properties: ["title": .string("New")]))
        let item = try #require(create.itemId)
        _ = try await fake.copy.queue.drain()
        if landed { fake.landedCreates = [item] }
        return (fake, item)
    }

    @Test func aDiscardedCreateThatHadReachedTheMarfaIsToldAndNamed() async throws {
        let (fake, _) = try await heldCreate(landed: true)
        let connection = await open(fake)
        var questions: [SignOutQuestion] = []
        let result = await connection.signOut(flushing: UnsavedText()) { question in
            questions.append(question)
            return .discard
        }
        #expect(questions.count == 1)
        #expect(result == .signedOut(kept: 0, discarded: 1, reached: [ReachedItem(title: "New")]))
    }

    @Test func aDiscardedCreateThatNeverReachedTheMarfaIsNotToldAsReached() async throws {
        let (fake, _) = try await heldCreate(landed: false)
        let connection = await open(fake)
        let result = await connection.signOut(flushing: UnsavedText()) { _ in .discard }
        #expect(result == .signedOut(kept: 0, discarded: 1))
    }

    @Test func aCreateKeptInTheCopyIsNotToldAsReached() async throws {
        let (fake, _) = try await heldCreate(landed: true)
        let connection = await open(fake)
        let result = await connection.signOut(flushing: UnsavedText()) { _ in .keepCopy }
        #expect(result == .signedOut(kept: 0, discarded: 0))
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

    @Test func aDiscardedCreateThatHadReachedTheMarfaIsToldWhenAskedAgain() async throws {
        let (fake, create, _) = try await heldCreateWithEdit()
        let item = try #require(try await fake.copy.queue.all().first { $0.id == create }?.itemId)
        fake.landedCreates = [item]
        let connection = await open(fake)
        var count = 0
        let result = await connection.signOut(flushing: UnsavedText()) { _ in
            count += 1
            return count == 1 ? .discard : .keepCopy
        }
        #expect(count == 2)
        #expect(result == .signedOut(kept: 0, discarded: 1, reached: [ReachedItem(title: "New")]))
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

    @Test func aDiscardedWriteTheMarfaTookFirstIsToldAndNothingIsLeftToKeep() {
        let question = SignOutQuestion(CopyDriver.SignOutQuestion(writes: [], retry: .changed, sentInstead: 1))
        #expect(question.writes.isEmpty)
        #expect(question.sentInstead == 1)
        #expect(question.title == "Some changes reached your Marfa")
        #expect(
            question.message
                == "Discarding changed what is left on this Mac. One change you chose to discard reached your Marfa "
                + "before this Mac could discard it.")
        #expect(question.choices == [.signOut, .stay])
        #expect(question.decision(for: .signOut) == .keepStore)
    }

    @Test func changesOnlyWaitingAskTheShortQuestion() {
        let waiting = SignOutQuestion(
            writes: [
                HeldWrite(id: "w1", itemID: "a", standing: .waiting),
                HeldWrite(id: "w2", itemID: "b", standing: .waitingForSignIn),
                HeldWrite(id: "w3", itemID: "c", standing: .waiting),
            ], host: "mira.marfa.so")
        #expect(waiting.isWaitingOnly)
        #expect(waiting.title == "Sign out with 3 changes waiting to send?")
        #expect(waiting.message == "They stay on this Mac and send when you sign in to mira.marfa.so again.")
        #expect(waiting.choices == [.signOut, .sendFirst, .stay])
        #expect(waiting.choices.map(waiting.title(of:)) == ["Sign Out", "Send Now", "Cancel"])
        #expect(waiting.decision(for: .signOut) == .keepStore)
        #expect(waiting.decision(for: .stay) == .cancel)

        let forSignIn = SignOutQuestion(writes: [
            HeldWrite(id: "w1", itemID: "a", standing: .waitingForSignIn)
        ])
        #expect(forSignIn.choices == [.signOut, .stay])
        #expect(forSignIn.message == "It stays on this Mac and sends when you sign in to this Marfa again.")
    }

    @Test func aChangeThatWillNotSendAsksTheFullQuestion() {
        let mixed = SignOutQuestion(writes: [
            HeldWrite(id: "w1", itemID: "a", standing: .waiting),
            HeldWrite(id: "w2", itemID: "b", standing: .refused),
        ])
        #expect(!mixed.isWaitingOnly)
        #expect(mixed.title == "Some changes have not been sent")
        #expect(mixed.title(of: .stay) == "Stay Signed In")
        let retried = SignOutQuestion(
            writes: [HeldWrite(id: "w1", itemID: "a", standing: .waiting)], retry: .changed)
        #expect(!retried.isWaitingOnly)
        #expect(retried.choices == [.sendFirst, .keepCopy, .stay])
    }

    @Test func eachChoiceIsTheDriversDecision() {
        let question = SignOutQuestion(writes: [
            HeldWrite(id: "w1", itemID: "a", standing: .waiting),
            HeldWrite(id: "w2", itemID: "b", standing: .refused),
        ])
        #expect(question.decision(for: .sendFirst) == .sendFirst)
        #expect(question.decision(for: .keepCopy) == .keepStore)
        #expect(question.decision(for: .discard) == .discard(["w2"]))
        #expect(question.decision(for: .stay) == .cancel)
        let retried = SignOutQuestion(CopyDriver.SignOutQuestion(writes: [], retry: .nothingDiscarded))
        #expect(retried.retry == .nothingDiscarded)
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
                verdict: .blocked(reason: .failingAlone), queuedAt: "2026-12-06T00:00:01Z"),
            QueuedWrite(
                id: "link", kind: .createEdge, itemId: "n", toId: "h", idempotencyKey: "k3",
                dependsOn: ["needs", "held"], waiting: true, queuedAt: "2026-12-06T00:00:02Z"),
        ]
        let question = SignOutQuestion(writes: HeldWrite.unsent(in: queue))
        // Withdrawing `held` refuses `link`, which then can never go, so Discard Changes takes it.
        #expect(Set(question.discards.map(\.id)) == ["held", "link"])
        let words = "Discard Changes removes 2 changes that will not be sent, and keeps the other one"
        #expect(question.message.contains(words))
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
            HeldWrite(id: "w1", itemID: "a", standing: .waiting),
            HeldWrite(id: "w2", itemID: "b", standing: .refused),
            HeldWrite(id: "w3", itemID: "c", standing: .held),
            HeldWrite(
                id: "w4", itemID: "c", standing: .waitingOn("w3"), own: .waiting, dependsOn: ["w3"]),
            HeldWrite(id: "w5", itemID: "d", standing: .needsPermission(grant)),
            HeldWrite(
                id: "w6", itemID: "d", standing: .waitingOn("w5"), own: .waiting, dependsOn: ["w5"]),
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
                + "again. Discard Changes removes 3 changes that will not be sent, and keeps the other 3 on this Mac.")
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

    /// No open copy is shown while the sign-in ends at the Marfa.
    ///
    /// The driver closes the copy first, and ending the sign-in can take up to a minute. A window that showed the copy
    /// as open meanwhile would refuse what is typed into it.
    @Test func theCopyIsNoLongerOpenWhileTheSignInEndsAtTheMarfa() async throws {
        let ending = EndingSignIn()
        let connection = try await ending.connection(copy: Fixtures.fake([Fixtures.item("a")]).copy)
        #expect(isOpen(connection))
        let result = await connection.signOut(flushing: UnsavedText()) { _ in .stay }
        #expect(result == .signedOut(kept: 0, discarded: 0))
        #expect(ending.calls == 1)
        #expect(ending.openWhileEnding == false)
        #expect(!isOpen(connection))
    }

    @Test func aMarfaThatDidNotConfirmEndingTheSignInIsReportedInTheResult() async throws {
        let ending = EndingSignIn(outcome: .notConfirmed)
        let connection = try await ending.connection(copy: Fixtures.fake([Fixtures.item("a")]).copy)
        let result = await connection.signOut(flushing: UnsavedText()) { _ in .stay }
        #expect(result == .signedOut(kept: 0, discarded: 0, endedAtMarfa: false))
        #expect(!isOpen(connection))
    }

    @Test func aMarfaThatConfirmedEndingTheSignInIsReportedAsEnded() async throws {
        let ending = EndingSignIn(outcome: .endedAtServer)
        let connection = try await ending.connection(copy: Fixtures.fake([Fixtures.item("a")]).copy)
        let result = await connection.signOut(flushing: UnsavedText()) { _ in .stay }
        #expect(result == .signedOut(kept: 0, discarded: 0, endedAtMarfa: true))
    }

    /// The copy has closed by the time the sign-in ends at the Marfa, so a failure there leaves no open copy behind.
    @Test func aSignInThatCannotEndAfterTheCopyClosedLeavesNoOpenCopy() async throws {
        let ending = EndingSignIn(failing: true)
        let connection = try await ending.connection(copy: Fixtures.fake([Fixtures.item("a")]).copy)
        let result = await connection.signOut(flushing: UnsavedText()) { _ in .stay }
        guard case .stayedSignedIn(.failed) = result else {
            Issue.record("The result was \(result).")
            return
        }
        #expect(ending.calls == 1)
        #expect(!isOpen(connection))
    }

    /// The driver closes the copy, then reads the store on disk; a store it cannot read fails the sign-out with the
    /// copy closed, and the connection must not go on saying the copy is open.
    @Test func aSignOutThatFailsAfterTheDriverClosedTheCopyLeavesNoOpenCopy() async throws {
        let fake = Fixtures.fake([Fixtures.item("a")])
        let connection = await open { store in
            try Data("not a store".utf8).write(to: store)
            return fake.copy
        }
        let driver = try #require(connection.opened?.driver)
        let result = await connection.signOut(flushing: UnsavedText()) { _ in .stay }
        guard case .stayedSignedIn(.failed) = result else {
            Issue.record("The result was \(result).")
            return
        }
        #expect(!isOpen(connection))
        await #expect(throws: MarfaError.self) { try await driver.copy.status() }
    }

    /// The driver throws while the copy is still open, as when a second sign-out begins during the first: the copy goes
    /// on, so the connection stays open and takes the next write.
    @Test func aSignOutThatFailsWhileTheCopyIsStillOpenLeavesTheConnectionOpenAndTakingWrites() async throws {
        let fake = try await unsentFake()
        let connection = await open(fake)
        let driver = try #require(connection.opened?.driver)
        var second: SignOutResult?
        let first = await connection.signOut(flushing: UnsavedText()) { _ in
            second = await connection.signOut(flushing: UnsavedText()) { _ in .stay }
            return .stay
        }
        guard case .stayedSignedIn(.failed)? = second else {
            Issue.record("The second sign-out was \(String(describing: second)).")
            return
        }
        #expect(first == .stayedSignedIn(.chose))
        #expect(isOpen(connection))
        fake.verdict = { _ in .accepted }
        _ = try await driver.updateAsRead("a", Edit(properties: ["body": .string("after")], baseVersion: 1))
        #expect(fake.writes.contains { $0.body["properties"]?.object?["body"]?.string == "after" })
    }

    /// The copy closes under the sign-out, so the words say a sign-out was cut short, not that a change was refused.
    @Test func aCopyThatClosesUnderASignOutSaysSoInSignOutWords() async throws {
        let fake = try await unsentFake()
        let connection = await open(fake)
        let result = await connection.signOut(flushing: UnsavedText()) { _ in
            await fake.copy.close()
            return .sendFirst
        }
        #expect(result == .stayedSignedIn(.failed(Words.signOutCopyClosed.string)))
        guard case .failed(let words) = connection.state else {
            Issue.record("The connection was \(connection.state).")
            return
        }
        #expect(words == Words.signOutCopyClosed.string)
        #expect(Words.signOutCopyClosed.string != Words.copyClosed.string)
    }

    /// Send Again during a sign-out is refused by the driver, and the person is told why.
    @Test func sendAgainDuringASignOutSaysTheCopyIsClosed() async throws {
        let fake = Fixtures.fake([Fixtures.item("a", title: "A")])
        fake.verdict = { _ in .blocked(reason: .keySpent) }
        _ = try await fake.copy.items.update("a", Edit(properties: ["title": .string("x")], baseVersion: 1))
        _ = try await fake.copy.queue.drain()
        let connection = await open(fake)
        let driver = try #require(connection.opened?.driver)
        let changes = MarfaChanges(copy: fake.copy, keeper: driver, sync: SyncStatus(copy: fake.copy, keeper: driver))
        let id = try #require(try await fake.copy.queue.all().first?.id)
        // The driver releases a write blocked on a spent key once, then sends it again; let that settle first, so the
        // sign-out does not start while the write has no verdict.
        _ = await driver.sendNow()
        #expect(try await fake.copy.queue.all().first?.verdict == .blocked(reason: .keySpent))
        var told: String??
        _ = await connection.signOut(flushing: UnsavedText()) { _ in
            told = .some(await changes.sendAgain(id))
            return .stay
        }
        #expect(told == .some(Words.copyClosed.string))
        #expect(try await fake.copy.queue.all().first?.verdict == .blocked(reason: .keySpent))
        fake.verdict = { _ in nil }
        #expect(await changes.sendAgain(id) == nil)
        // Released; the driver may already have sent it, so only "no longer blocked" is certain.
        #expect(try await fake.copy.queue.all().first?.verdict != .blocked(reason: .keySpent))
    }

    /// A sign-out that never returns does not hold a quit: the text fields are asked to save after the wait.
    @Test func aQuitDoesNotWaitForeverForASignOutThatNeverReturns() async throws {
        let gate = Gate()
        let ending = EndingSignIn(holding: gate)
        let connection = try await ending.connection(copy: Fixtures.fake([Fixtures.item("a")]).copy)
        let prompt = SignOutPrompt(standalone: .init(ask: { _ in .keepCopy }, tell: { _ in }))
        let runner = SignOutRunner(prompt: prompt, patience: .milliseconds(100))
        let text = UnsavedText()
        var flushes = 0
        _ = text.register("Note") { @MainActor in
            flushes += 1
            return .kept
        }
        let signingOut = Task { await runner.signOut(connection, flushing: UnsavedText()) }
        #expect(await eventually { ending.calls == 1 })

        let report = await runner.flush(text, reportShown: true)

        #expect(report.canProceed)
        #expect(flushes == 1)
        #expect(runner.isRunning)
        gate.open()
        #expect(await signingOut.value == .signedOut(kept: 0, discarded: 0))
        #expect(!runner.isRunning)
    }

    @Test func aQuitWhileTheQuestionIsOpenStaysSignedInThenSavesTheText() async throws {
        let fake = try await unsentFake()
        let connection = await open(fake)
        let driver = try #require(connection.opened?.driver)
        let documents = MarfaDocuments(copy: fake.copy, keeper: driver, patience: .milliseconds(200))
        let prompt = SignOutPrompt(standalone: .init(ask: { _ in .keepCopy }, tell: { _ in }))
        prompt.windows.appeared(UUID(), active: true)
        let runner = SignOutRunner(prompt: prompt)
        let text = UnsavedText()
        var outcomes: [SaveOutcome?] = []
        _ = text.register("Note") { @MainActor in
            let body = "save \(outcomes.count + 1)"
            outcomes.append(try? await documents.document(for: "a").save(DocumentEdit(body: body), readAt: 1))
            return .kept
        }
        let signingOut = Task { await runner.signOut(connection, flushing: text) }
        #expect(await eventually { prompt.question != nil })
        #expect(runner.isRunning)

        let report = await runner.flush(text, reportShown: true)

        #expect(report.canProceed)
        #expect(!runner.isRunning)
        #expect(await signingOut.value == .stayedSignedIn(.chose))
        #expect(prompt.question == nil)
        #expect(outcomes.count == 2)
        if case .held? = outcomes.last ?? nil {
            Issue.record("The save made by the quit was held: \(String(describing: outcomes.last)).")
        }
        #expect(fake.writes.contains { $0.body["properties"]?.object?["body"]?.string == "save 2" })
        #expect(isOpen(connection))
    }

    /// A quit while a sign-out asks its question asks first, stays signed in, then saves the text.
    ///
    /// The field that could not keep its text is listed in the quit's alert, and Don't Quit there leaves the person
    /// signed in.
    @Test func aQuitWhileASignOutAsksStaysSignedInThenListsTextNotKeptInTheQuitsAlert() async throws {
        let connection = await open(try await unsentFake())
        let prompt = SignOutPrompt(standalone: .init(ask: { _ in .keepCopy }, tell: { _ in }))
        prompt.windows.appeared(UUID(), active: true)
        let runner = SignOutRunner(prompt: prompt)
        let text = UnsavedText()
        var steps: [String] = []
        _ = text.register("Item title") { @MainActor in
            steps.append(prompt.question == nil ? "flush after the question" : "flush during the question")
            return .failed(reason: "The Marfa refused it.")
        }
        var alerts: [FlushReport] = []
        let decision = QuitDecision(
            text: text, flush: { await runner.flush(text, reportShown: true) }, signOutIsRunning: { runner.isRunning },
            work: .init(isUnderWay: { false }, askToStop: { true }, stop: {}),
            askQuitAnyway: { report in
                steps.append("alert")
                alerts.append(report)
                return false
            })
        let signingOut = Task { await runner.signOut(connection, flushing: UnsavedText()) }
        #expect(await eventually { prompt.question != nil })

        #expect(decision.unstartedQuit() == .later)
        #expect(await decision.decide() == false)

        #expect(steps == ["flush after the question", "alert"])
        #expect(alerts.map { $0.failures.map(\.name) } == [["Item title"]])
        #expect(await signingOut.value == .stayedSignedIn(.chose))
        #expect(isOpen(connection))
        #expect(!text.quitting)
    }

    /// Sending first makes the driver ask again; once a quit has said to stay, it is told to stay without asking.
    @Test func aQuestionAskedAgainAfterAQuitSaidToStayIsAnsweredWithoutAsking() async throws {
        let fake = try await unsentFake()
        let connection = await open(fake)
        let prompt = SignOutPrompt(standalone: .init(ask: { _ in .keepCopy }, tell: { _ in }))
        prompt.windows.appeared(UUID(), active: true)
        let runner = SignOutRunner(prompt: prompt)
        let signingOut = Task { await runner.signOut(connection, flushing: UnsavedText()) }
        #expect(await eventually { prompt.question != nil })
        prompt.answer(.sendFirst)
        _ = await runner.flush(UnsavedText(), reportShown: true)
        #expect(await signingOut.value == .stayedSignedIn(.chose))
        #expect(prompt.round == 1)
        #expect(prompt.question == nil)
        #expect(isOpen(connection))
    }

    /// With no window open the question is in an alert of its own: a quit ends it with Stay Signed In at once.
    @Test func aQuitEndsTheQuestionInAnAlertOfItsOwnAtOnceAndTheSignOutDoesNotGoAhead() async throws {
        let connection = await open(try await unsentFake())
        let alert = OpenAlert()
        let prompt = SignOutPrompt(standalone: alert.standalone)
        let runner = SignOutRunner(prompt: prompt, patience: .seconds(30))
        let signingOut = Task { await runner.signOut(connection, flushing: UnsavedText()) }
        #expect(await eventually { alert.shown })

        let started = ContinuousClock.now
        _ = await runner.flush(UnsavedText(), reportShown: true)

        #expect(ContinuousClock.now - started < .seconds(5), "The quit did not wait for its patience to pass.")
        #expect(alert.ended == 1)
        #expect(await signingOut.value == .stayedSignedIn(.chose))
        #expect(isOpen(connection))
    }

    @Test func aQuitWithNoSignOutRunningOnlySavesTheText() async throws {
        let prompt = SignOutPrompt(standalone: .init(ask: { _ in .keepCopy }, tell: { _ in }))
        let runner = SignOutRunner(prompt: prompt)
        let text = UnsavedText()
        var flushes = 0
        _ = text.register("Note") { @MainActor in
            flushes += 1
            return .kept
        }
        #expect(await runner.flush(text, reportShown: true).canProceed)
        #expect(flushes == 1)
    }

    @Test func aSecondSignOutWhileOneRunsDoesNothing() async throws {
        let connection = await open(try await unsentFake())
        let prompt = SignOutPrompt(standalone: .init(ask: { _ in .keepCopy }, tell: { _ in }))
        prompt.windows.appeared(UUID(), active: true)
        let runner = SignOutRunner(prompt: prompt)
        let first = Task { await runner.signOut(connection, flushing: UnsavedText()) }
        #expect(await eventually { prompt.question != nil })
        #expect(await runner.signOut(connection, flushing: UnsavedText()) == nil)
        prompt.answer(.stay)
        #expect(await first.value == .stayedSignedIn(.chose))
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
        #expect(permissions.missing.isEmpty)
        #expect(permissions.grants(.keysManage) == true)
    }

    @Test func aSignInThatLeavesOutAScopeIsShortButLacksNoPermission() throws {
        let keychain = MemoryKeychain()
        let credential = try keychain.signIn(
            to: loopback, service: service,
            scopes: Array(OwnerAccess.scopes.dropFirst()) + OwnerAccess.permissions.map(\.rawValue))
        let permissions = OwnerPermissions(credential: credential)
        #expect(permissions.isShort)
        #expect(permissions.missing.isEmpty)
        #expect(permissions.missingScopes == [OwnerAccess.scopes[0]])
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
        #expect(permissions.missing.map(OwnerPermissions.name(of:)) == ["managing backups"])
    }

    @Test func aKeyDoesNotSayWhatItHolds() {
        let permissions = OwnerPermissions.unknown
        #expect(permissions.grants(.keysManage) == nil)
        #expect(!permissions.isShort)
        #expect(permissions.missing.isEmpty)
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

/// A browser connection whose sign-in ends at the Marfa through a call the test watches.
@MainActor
private final class EndingSignIn {
    private(set) var calls = 0
    /// Whether the connection said a copy was open when the sign-in began to end at the Marfa.
    private(set) var openWhileEnding: Bool?
    private let failing: Bool
    private let holding: Gate?
    private let outcome: SignOutOutcome
    private weak var watched: Connection?

    init(failing: Bool = false, holding: Gate? = nil, outcome: SignOutOutcome = .endedAtServer) {
        self.failing = failing
        self.holding = holding
        self.outcome = outcome
    }

    func connection(copy: WorkingCopy) async throws -> Connection {
        let service = "com.example.signout"
        let loopback = URL(string: "http://127.0.0.1:9")!
        let keychain = MemoryKeychain()
        _ = try keychain.signIn(to: loopback, service: service, scopes: OwnerAccess.scopes)
        let client = Authorization.Client.owner(
            name: "Test", redirect: AppKeychain.redirect(bundleIdentifier: service))
        let connection = Connection(
            address: loopback, method: .browser(client, keychain: keychain.keychain, service: service),
            stores: StoreLocation(
                root: FileManager.default.temporaryDirectory.appending(path: "ending-tests-\(UUID().uuidString)")),
            services: Connection.Services(
                describe: { _ in
                    InstanceDescription(
                        name: "Home", version: "0.0.1", instanceId: instance, contract: 1, features: [])
                },
                openCopy: { _, _ in copy },
                endSignIn: { [weak self] _ in try await self?.ended() ?? .endedAtServer }))
        watched = connection
        await connection.open()
        return connection
    }

    private func ended() async throws -> SignOutOutcome {
        calls += 1
        if case .open? = watched?.state { openWhileEnding = true } else { openWhileEnding = false }
        await holding?.wait()
        if failing { throw SignInError.heldElsewhere }
        return outcome
    }
}
