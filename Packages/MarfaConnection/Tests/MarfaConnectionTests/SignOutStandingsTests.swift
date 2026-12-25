import BrowserCore
import Foundation
import Marfa
import MarfaTesting
import TestSupport
import Testing

@testable import MarfaConnection

private let address = URL(string: "https://marfa.example.com")!
private let instance = "5e6f7a8b-9c0d-4e1f-8a2b-3c4d5e6f7a8b"

/// One of each standing the driver can give a write, with a verdict that leads to it, and what the app says of a write
/// that stands so.
struct EveryStanding: Sendable, CustomTestStringConvertible {
    let standing: WriteStanding
    let verdict: Verdict?
    /// Whether the driver sends it without anyone acting.
    let willBeSent: Bool
    /// The status popover's reason, `nil` for a write that will be sent.
    let reason: String?
    /// The sign-out question's choices when it is the only write.
    let choices: [UnsentChoice]
    /// Whether Discard Changes takes it out when it is the only write.
    let discarded: Bool
    /// The sign-out question's message when it is the only write, signing out of `mira.marfa.so`.
    let message: String

    var testDescription: String { "\(standing)" }

    static let grant = MissingGrant(kind: .type, name: "core.task", level: .write)
    private static let short = "It stays on this Mac and sends when you sign in to mira.marfa.so again."
    private static let discardOne = "Discard Changes removes one change that this Mac is not sending."
    private static let setAside = "This Mac set aside one change and will not send it. " + discardOne
    /// The next driver releases a write blocked on a spent key once more, so nothing says it will never go.
    static let keySpent =
        "Your Marfa did not accept one change after this Mac sent it again. This Mac tries it once more after you sign "
        + "in to this Marfa again."

    static let cases: [EveryStanding] = [
        EveryStanding(
            standing: .willSend, verdict: nil, willBeSent: true, reason: nil, choices: [.signOut, .sendFirst, .stay],
            discarded: false, message: short),
        EveryStanding(
            standing: .willRelease, verdict: .blocked(reason: .keySpent), willBeSent: true, reason: nil,
            choices: [.signOut, .sendFirst, .stay], discarded: false, message: short),
        EveryStanding(
            standing: .waitsForSignIn, verdict: .blocked(reason: .credentialRefused), willBeSent: true, reason: nil,
            choices: [.signOut, .stay], discarded: false, message: short),
        EveryStanding(
            standing: .needsPermission(grant),
            verdict: .blocked(reason: .credentialRefused, refusal: Refusal(reason: "forbidden", grant: grant)),
            willBeSent: false,
            reason: "Your sign-in does not allow changing items of type core.task, so your Marfa did not accept this "
                + "change.",
            choices: [.keepCopy, .stay], discarded: false,
            message: "Your sign-in does not allow changing items of type core.task, so your Marfa does not accept one "
                + "change."),
        EveryStanding(
            standing: .sourceUnclaimed("readwise"),
            verdict: .blocked(reason: .credentialRefused, refusal: Refusal(reason: "forbidden", code: "forbidden")),
            willBeSent: false,
            reason: "This Mac sends this change only after the owner of this Marfa allows this app to add items from "
                + "readwise.",
            choices: [.keepCopy, .stay], discarded: false,
            message: "This Mac sends one change only after the owner of this Marfa allows this app to add items from "
                + "readwise."),
        EveryStanding(
            standing: .waitsOn("root"), verdict: nil, willBeSent: false,
            reason: "It depends on a change that has not reached your Marfa, so this Mac sends it only after that "
                + "change does.",
            choices: [.keepCopy, .stay], discarded: false,
            message: "One change depends on changes that have not reached your Marfa, so this Mac sends it only after "
                + "they do."),
        EveryStanding(
            standing: .refused, verdict: .refused(Refusal(reason: "invalid", message: "The title is too long.")),
            willBeSent: false, reason: HeldReasons.why(Refusal(reason: "invalid", message: "The title is too long.")),
            choices: [.keepCopy, .discard, .stay], discarded: true,
            message: "Your Marfa refused one change, so this Mac will not send it. " + discardOne),
        EveryStanding(
            standing: .dead, verdict: .dead, willBeSent: false, reason: Words.saveDead.string,
            choices: [.keepCopy, .discard, .stay], discarded: true, message: setAside),
        EveryStanding(
            standing: .blocked(.keySpent), verdict: .blocked(reason: .keySpent), willBeSent: false,
            reason: "Your Marfa did not accept this change after this Mac sent it again. This Mac tries it once more "
                + "the next time it opens your Marfa.",
            choices: [.keepCopy, .discard, .stay], discarded: true, message: keySpent + " " + discardOne),
        EveryStanding(
            standing: .blocked(.failingAlone), verdict: .blocked(reason: .failingAlone), willBeSent: false,
            reason: "This change kept failing while other changes reached your Marfa, so this Mac set it aside and "
                + "will not send it.",
            choices: [.keepCopy, .discard, .stay], discarded: true, message: setAside),
    ]
}

/// Where each unsent write stands, as the sign-out question, the status popover and the Account pane tell it: all three
/// take it from the driver, so they agree, and none promises a write will go when the driver will not send it.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct SignOutStandingsTests {
    private func open(
        stores: StoreLocation = Self.stores(), _ copy: @escaping @Sendable (URL) async throws -> WorkingCopy
    ) async -> Connection {
        let services = Connection.Services(
            describe: { _ in
                InstanceDescription(name: "Home", version: "0.0.1", instanceId: instance, contract: 1, features: [])
            },
            openCopy: { store, _ in try await copy(store) })
        let connection = Connection(address: address, method: .key("a-key"), stores: stores, services: services)
        await connection.open()
        return connection
    }

    private func open(_ fake: FakeCopy) async throws -> (Connection, CopyDriver) {
        let connection = await open { _ in fake.copy }
        return (connection, try #require(connection.opened?.driver))
    }

    private static func stores() -> StoreLocation {
        StoreLocation(root: FileManager.default.temporaryDirectory.appending(path: "standings-\(UUID().uuidString)"))
    }

    /// A copy whose edit of each item gets the verdict `verdicts` gives that item, sent once before the driver opens.
    private func fake(_ verdicts: [String: Verdict?]) async throws -> FakeCopy {
        let ids = verdicts.keys.sorted()
        let fake = Fixtures.fake(ids.map { Fixtures.item($0, title: $0.uppercased()) })
        fake.verdict = { write in
            guard let item = write.itemId, let verdict = verdicts[item] else { return nil }
            return verdict
        }
        for id in ids {
            _ = try await fake.copy.items.update(id, Edit(properties: ["title": .string("typed")], baseVersion: 1))
        }
        _ = try await fake.copy.queue.drain()
        return fake
    }

    private func id(of item: String, in fake: FakeCopy) async throws -> String {
        try #require(try await fake.copy.queue.all().first { $0.itemId == item }?.id)
    }

    // MARK: Each standing, alone and mixed

    /// Every standing the package has is told as the driver gives it, and a write the driver will not send is never
    /// offered as one that goes.
    @Test(arguments: EveryStanding.cases)
    func aWriteAloneIsToldAsTheDriverSaysItStands(_ standing: EveryStanding) {
        let question = SignOutQuestion(
            writes: [HeldWrite(id: "w", itemID: "a", standing: standing.standing)], host: "mira.marfa.so")
        #expect(question.isWaitingOnly == standing.willBeSent)
        #expect(question.willSend.isEmpty == !standing.willBeSent)
        #expect(question.choices == standing.choices)
        #expect(question.discards.map(\.id) == (standing.discarded ? ["w"] : []))
        #expect(question.decision(for: .discard) == .discard(standing.discarded ? ["w"] : []))
        #expect(question.message == standing.message)
    }

    /// Writes that will not be sent: nothing is offered for sending, and Discard Changes names only the writes it takes
    /// out, keeping the one that needs a permission.
    @Test func onlyStuckWritesOfferNoSending() {
        let question = SignOutQuestion(writes: [
            HeldWrite(id: "r", itemID: "a", standing: .refused),
            HeldWrite(id: "k", itemID: "b", standing: .blocked(.keySpent)),
            HeldWrite(id: "p", itemID: "c", standing: .needsPermission(EveryStanding.grant)),
        ])
        #expect(question.willSend.isEmpty)
        #expect(question.title == "Some changes have not been sent")
        #expect(question.choices == [.keepCopy, .discard, .stay])
        #expect(question.discards.map(\.id) == ["r", "k"])
        #expect(!question.message.contains("go after you sign in"))
        #expect(
            question.message
                == "Your sign-in does not allow changing items of type core.task, so your Marfa does not accept one "
                + "change. Your Marfa refused one change, so this Mac will not send it. " + EveryStanding.keySpent
                + " Discard Changes removes 2 changes that this Mac is not sending, and keeps the other one on this "
                + "Mac.")
    }

    /// Writes the driver will release and send again lose nothing by signing out, so the question is the short one.
    @Test func onlyWritesTheDriverWillReleaseAskTheShortQuestion() {
        let question = SignOutQuestion(writes: [
            HeldWrite(id: "a", itemID: "a", standing: .willRelease),
            HeldWrite(id: "b", itemID: "b", standing: .willRelease),
        ])
        #expect(question.title == "Sign out with 2 changes waiting to send?")
        #expect(question.choices == [.signOut, .sendFirst, .stay])
        #expect(question.decision(for: .signOut) == .keepStore)
    }

    /// A spent key the driver released once is stuck, and one it will still release is waiting, side by side.
    @Test func aSpentKeyReleasedOnceAndOneStillToReleaseAreToldApart() {
        let question = SignOutQuestion(writes: [
            HeldWrite(id: "later", itemID: "a", standing: .willRelease),
            HeldWrite(id: "again", itemID: "b", standing: .blocked(.keySpent)),
        ])
        #expect(question.willSend.map(\.id) == ["later"])
        #expect(question.choices == [.sendFirst, .keepCopy, .discard, .stay])
        #expect(question.discards.map(\.id) == ["again"])
        #expect(
            question.message
                == "One change has not reached your Marfa yet. " + EveryStanding.keySpent
                + " If you keep changes on this Mac, the ones that can still be sent go after you sign in to this "
                + "Marfa again. Discard Changes removes one change that this Mac is not sending, and keeps the other "
                + "one on this Mac.")
    }

    /// Several spent keys the driver released once are told in one sentence.
    @Test func severalSpentKeysAreToldTogether() {
        let question = SignOutQuestion(writes: [
            HeldWrite(id: "a", itemID: "a", standing: .blocked(.keySpent)),
            HeldWrite(id: "b", itemID: "b", standing: .blocked(.keySpent)),
        ])
        #expect(
            question.message
                == "Your Marfa did not accept 2 changes after this Mac sent them again. This Mac tries them once more "
                + "after you sign in to this Marfa again. Discard Changes removes 2 changes that this Mac is not "
                + "sending.")
    }

    /// Every standing in one question: each write is counted once, by what the driver says.
    @Test func everyStandingTogetherIsEachCountedOnce() {
        let writes = EveryStanding.cases.enumerated().map { index, standing in
            HeldWrite(id: "w\(index)", itemID: "i\(index)", standing: standing.standing)
        }
        let question = SignOutQuestion(writes: writes)
        #expect(question.willSend.count == 3)
        #expect(question.choices == [.sendFirst, .keepCopy, .discard, .stay])
        #expect(question.discards.count == 4)
        #expect(
            question.message
                == "2 changes have not reached your Marfa yet. One change can be sent only after you sign in to this "
                + "Marfa again. Your sign-in does not allow changing items of type core.task, so your Marfa does not "
                + "accept one change. This Mac sends one change only after the owner of this Marfa allows this app to "
                + "add items from readwise. Your Marfa refused one change, so this Mac will not send it. This Mac set "
                + "aside 2 changes and will not send them. " + EveryStanding.keySpent
                + " One change depends on changes that have not reached your Marfa, so this Mac sends it only after "
                + "they do. If you keep changes on this Mac, the ones that can still be sent go after you sign in to "
                + "this Marfa again. Discard Changes removes 4 changes that this Mac is not sending, and keeps the "
                + "other 6 on this Mac.")
    }

    /// Changes that wait for the owner to allow their sources are told in one sentence that names each source once.
    @Test func severalUnclaimedSourcesAreToldTogether() {
        let question = SignOutQuestion(
            writes: ["readwise", "github", "readwise"].enumerated().map { index, source in
                HeldWrite(id: "w\(index)", itemID: "i\(index)", standing: .sourceUnclaimed(source))
            })
        #expect(
            question.message
                == "This Mac sends 3 changes only after the owner of this Marfa allows this app to add items from "
                + "github and readwise.")
    }

    @Test func noWriteLeavesOnlySigningOutOrStaying() {
        let question = SignOutQuestion(writes: [])
        #expect(question.choices == [.signOut, .stay])
        #expect(question.title == "Some changes reached your Marfa")
    }

    // MARK: A write blocked on a spent key

    /// A write the driver released once and the Marfa blocked again is stuck in the question, popover and Account pane.
    ///
    /// The driver releases a write blocked on a spent key once, so it does not send it again. The next driver releases it
    /// once more, so the words promise neither that it goes nor that it never does.
    @Test func aSpentKeyTheDriverReleasedOnceIsStuckEverywhere() async throws {
        let fake = try await fake(["a": .blocked(reason: .keySpent)])
        let (connection, driver) = try await open(fake)
        // The driver releases it and sends it again, and the Marfa blocks it again.
        _ = await driver.sendNow()
        let id = try await id(of: "a", in: fake)
        #expect(driver.standings(of: try await fake.copy.queue.all())[id] == .blocked(.keySpent))

        let sync = SyncStatus(copy: fake.copy, keeper: driver)
        let account = try #require(
            MarfaAccount(connection: { connection }, sync: { sync }, signOut: {}, unsavedText: UnsavedText()).account)
        #expect(account.unsent == 1)
        #expect(account.stuck == 1)

        let rows = try await MarfaChanges(copy: fake.copy, keeper: driver, sync: sync).heldChanges()
        #expect(rows.map(\.standing) == [.refused])
        #expect(rows.first?.reason == Words.saveBlockedKeySpent.string)
        #expect(rows.first?.canSendAgain == true)

        var questions: [SignOutQuestion] = []
        let result = await connection.signOut(flushing: UnsavedText()) { question in
            questions.append(question)
            return questions.count == 1 ? .discard : .stay
        }
        #expect(questions.count == 1)
        let question = try #require(questions.first)
        #expect(!question.isWaitingOnly)
        #expect(question.choices == [.keepCopy, .discard, .stay], "Sending now would not carry it.")
        #expect(question.discards.map(\.id) == [id])
        #expect(
            question.message
                == EveryStanding.keySpent + " Discard Changes removes one change that this Mac is not sending.")
        #expect(result == .signedOut(kept: 0, discarded: 1))
    }

    /// A spent key the driver released once and a refused write are told apart, and Discard Changes takes out both.
    ///
    /// The question promises neither will go, and says the spent key is tried once more after the next sign-in.
    @Test func aSpentKeyAndARefusedWriteAreToldApartAndBothDiscarded() async throws {
        let fake = try await fake([
            "a": .refused(Refusal(reason: "validation_error")), "b": .blocked(reason: .keySpent),
        ])
        let (connection, driver) = try await open(fake)
        _ = await driver.sendNow()
        let (refused, spent) = try await (id(of: "a", in: fake), id(of: "b", in: fake))
        let queue = try await fake.copy.queue.all()
        #expect(driver.standings(of: queue) == [refused: .refused, spent: .blocked(.keySpent)])

        var questions: [SignOutQuestion] = []
        let result = await connection.signOut(flushing: UnsavedText()) { question in
            questions.append(question)
            return questions.count == 1 ? .discard : .stay
        }
        #expect(questions.count == 1, "Nothing left stands differently from what the question said.")
        let question = try #require(questions.first)
        #expect(question.choices == [.keepCopy, .discard, .stay])
        #expect(Set(question.discards.map(\.id)) == [refused, spent])
        #expect(
            question.message
                == "Your Marfa refused one change, so this Mac will not send it. " + EveryStanding.keySpent
                + " Discard Changes removes 2 changes that this Mac is not sending.")
        #expect(result == .signedOut(kept: 0, discarded: 2))
    }

    /// A write blocked on a spent key the driver will still release waits, until Send Now releases it and it is stuck.
    ///
    /// Send Now releases it and sends it. Blocked again, it is stuck, and the question asked again says so.
    ///
    /// The first question is answered while the Marfa blocks the write, so the driver's answer changes while the question
    /// is on screen: the driver asks again, and the new question reads each write's standing again.
    @Test func aSpentKeyTheDriverWillStillReleaseIsWaitingUntilSendingNowReleasesIt() async throws {
        let fake = try await fake(["a": nil])
        let (connection, _) = try await open(fake)
        let id = try await id(of: "a", in: fake)
        var questions: [SignOutQuestion] = []
        let result = await connection.signOut(flushing: UnsavedText()) { question in
            questions.append(question)
            switch questions.count {
            case 1:
                fake.verdict = { _ in .blocked(reason: .keySpent) }
                _ = try? await fake.copy.queue.drain()
                return .signOut
            case 2: return .sendFirst
            default: return .stay
            }
        }
        #expect(result == .stayedSignedIn(.chose))
        try #require(questions.count == 3)
        #expect(questions[0].isWaitingOnly)
        #expect(questions[0].choices == [.signOut, .sendFirst, .stay])
        #expect(questions[1].isWaitingOnly, "The driver will release it and send it again.")
        #expect(questions[1].choices == [.signOut, .sendFirst, .stay])
        #expect(questions[1].message == "It stays on this Mac and sends when you sign in to marfa.example.com again.")
        #expect(!questions[2].isWaitingOnly, "Released once and blocked again, this driver does not send it again.")
        #expect(questions[2].choices == [.keepCopy, .discard, .stay])
        #expect(questions[2].discards.map(\.id) == [id])
        #expect(
            questions[2].message
                == EveryStanding.keySpent + " Discard Changes removes one change that this Mac is not sending.")
    }

    // MARK: A refused sign-in

    /// Once the Marfa has refused the copy's key, the driver sends nothing until the person signs in again, so no write
    /// is offered for sending now.
    @Test func aRefusedSignInMakesEveryWriteWaitForTheNextOneAndOffersNoSending() async throws {
        let fake = try await fake(["a": nil, "b": nil])
        let (connection, driver) = try await open(fake)
        let refused = MarfaError.unauthorized(code: "unauthorized", message: "no", server: nil)
        fake.sendUpdate(CopyUpdate(reread: .parts(Reread.Parts()), connection: .keyRefused(refused)))
        try await reach { driver.standings.count == 2 && driver.standings.values.allSatisfy { $0 == .waitsForSignIn } }

        var asked: SignOutQuestion?
        _ = await connection.signOut(flushing: UnsavedText()) { question in
            asked = question
            return .stay
        }
        let question = try #require(asked)
        #expect(question.isWaitingOnly)
        #expect(question.choices == [.signOut, .stay])
        #expect(question.message == "They stay on this Mac and send when you sign in to marfa.example.com again.")
    }

    // MARK: Agreement

    /// One queue of each kind of write: the popover's rows, the Account pane's numbers and the question's choices and
    /// words all say the same of each write.
    @Test func thePopoverTheAccountPaneAndTheQuestionAgreeOnEachWrite() async throws {
        let fake = try await fake([
            "a": .refused(Refusal(reason: "validation_error")), "b": nil, "c": .blocked(reason: .keySpent),
        ])
        let (connection, driver) = try await open(fake)
        _ = await driver.sendNow()
        let (refused, waiting, spent) = try await (
            id(of: "a", in: fake), id(of: "b", in: fake), id(of: "c", in: fake)
        )
        #expect(driver.counts == SyncCounts(unsent: 1, stuck: 2))

        let sync = SyncStatus(copy: fake.copy, keeper: driver)
        let account = try #require(
            MarfaAccount(connection: { connection }, sync: { sync }, signOut: {}, unsavedText: UnsavedText()).account)
        #expect(account.unsent == 3)
        #expect(account.stuck == 2)

        let rows = try await MarfaChanges(copy: fake.copy, keeper: driver, sync: sync).heldChanges()
        let standings = Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0.standing) })
        #expect(standings == [refused: .refused, waiting: .waiting, spent: .refused])

        var asked: SignOutQuestion?
        _ = await connection.signOut(flushing: UnsavedText()) { question in
            asked = question
            return .stay
        }
        let question = try #require(asked)
        #expect(Set(question.willSend.map(\.id)) == [waiting])
        #expect(question.choices == [.sendFirst, .keepCopy, .discard, .stay])
        #expect(Set(question.discards.map(\.id)) == [refused, spent])
        #expect(
            question.message
                == "One change has not reached your Marfa yet. Your Marfa refused one change, so this Mac will not send "
                + "it. " + EveryStanding.keySpent + " If you keep changes on this Mac, the ones that can still be sent "
                + "go after you sign in to this Marfa again. Discard Changes removes 2 changes that this Mac is not "
                + "sending, and keeps the other one on this Mac.")
    }

    /// Discard Changes takes out exactly the writes the question names, whatever each stands as, and keeps the rest:
    /// a write that needs a permission and one the driver will still send stay.
    @Test func discardTakesOutExactlyWhatTheQuestionNamesAndKeepsTheRest() async throws {
        let permission = Refusal(reason: "forbidden", grant: EveryStanding.grant)
        let fake = try await fake([
            "a": .refused(Refusal(reason: "validation_error")), "b": .dead, "c": .blocked(reason: .failingAlone),
            "d": .blocked(reason: .keySpent), "e": .blocked(reason: .credentialRefused, refusal: permission), "f": nil,
        ])
        let (connection, driver) = try await open(fake)
        _ = await driver.sendNow()
        var named: Set<String> = []
        for item in ["a", "b", "c", "d"] { named.insert(try await id(of: item, in: fake)) }

        var questions: [SignOutQuestion] = []
        let result = await connection.signOut(flushing: UnsavedText()) { question in
            questions.append(question)
            return questions.count == 1 ? .discard : .stay
        }
        #expect(questions.count == 1, "Nothing left stands differently from what the question said.")
        let question = try #require(questions.first)
        #expect(Set(question.discards.map(\.id)) == named)
        #expect(
            question.message.hasSuffix(
                "Discard Changes removes 4 changes that this Mac is not sending, and keeps the other 2 on this Mac."))
        #expect(result == .signedOut(kept: 0, discarded: 4))
    }

    // MARK: With no driver

    /// A sign-out with no copy open asks nothing, keeps every write in the store and says how many stay on this Mac.
    ///
    /// With no copy open there is no driver to say where a write stands, so nothing is promised about any write.
    @Test func aSignOutWithNoOpenCopyKeepsEveryWriteInTheStoreAndSaysHowMany() async throws {
        let stores = Self.stores()
        let connection = await open(stores: stores) { store in
            let copy = try await WorkingCopy.open(store: store)
            _ = try await copy.items.create(Draft(type: "core.note", properties: ["title": .string("Kept")]))
            return copy
        }
        try #require(connection.opened != nil, "The copy did not open: \(connection.state).")
        await connection.close()

        var asked = false
        let result = await connection.signOut(flushing: UnsavedText()) { _ in
            asked = true
            return .discard
        }
        #expect(!asked)
        #expect(result == .signedOut(kept: 1, discarded: 0))
        let store = try stores.store(forInstance: instance)
        #expect(try await WorkingCopy.unsentWrites(in: store).writes.count == 1)
    }

    /// A driver that closed before the sign-out began cannot say where a write stands: nothing is asked, the person
    /// stays signed in and is told why, and the store keeps every write.
    @Test func aSignOutWhoseDriverHasClosedAsksNothingAndKeepsEveryWrite() async throws {
        let stores = Self.stores()
        let connection = await open(stores: stores) { store in
            let copy = try await WorkingCopy.open(store: store)
            _ = try await copy.items.create(Draft(type: "core.note", properties: ["title": .string("Kept")]))
            return copy
        }
        let driver = try #require(connection.opened?.driver)
        await driver.close()

        var asked = false
        let result = await connection.signOut(flushing: UnsavedText()) { _ in
            asked = true
            return .discard
        }
        #expect(!asked)
        #expect(result == .stayedSignedIn(.failed(Words.signOutCopyClosed.string)))
        let store = try stores.store(forInstance: instance)
        #expect(try await WorkingCopy.unsentWrites(in: store).writes.count == 1)
    }
}
