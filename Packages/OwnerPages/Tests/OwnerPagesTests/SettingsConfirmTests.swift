import Foundation
import Marfa
import MarfaAPI
import Synchronization
import TestSupport
import Testing

@testable import OwnerPages

private let instance = "01a1011b-b5e5-7be6-8f3b-77492475b5a4"

/// Two settings the Marfa changes only after a recent sign-in: a switch and a folder typed in.
private let listing = """
    {"data":[
      {"key":"allow_private_addresses","description":"Allow private addresses","value":false,"default":false,\
    "stored":false,"rule":"on or off","unreadable":false,"together":[],"secret":false},
      {"key":"backup_path","description":"Where backups go","value":"/old","default":null,"stored":"/old",\
    "rule":"a folder","unreadable":false,"together":[],"secret":false}
    ],"rules":[],"start_only":[]}
    """

private func config(revision: String) -> String {
    "{\"instance_id\":\"\(instance)\",\"enforcement\":{},\"enforcement_revision\":\"\(revision)\","
        + "\"types_without_writer\":[],\"secrets_set\":[],\"allow_private_addresses\":false,\"backup_path\":\"/old\"}"
}

/// Counts the changes a scripted Marfa was sent and the times the owner was asked to confirm it is them.
private final class Tally: Sendable {
    private let sent = Mutex(0)
    private let askedTimes = Mutex(0)

    var changes: Int { sent.withLock { $0 } }
    var asked: Int { askedTimes.withLock { $0 } }

    /// Counts one more change, and answers how many there have been.
    func change() -> Int { Self.next(sent) }

    /// Counts one more time the owner was asked, and answers how many there have been.
    func ask() -> Int { Self.next(askedTimes) }

    private static func next(_ count: borrowing Mutex<Int>) -> Int {
        count.withLock { count in
            count += 1
            return count
        }
    }
}

@Suite(.timeLimit(.minutes(1)))
@MainActor
struct SettingsConfirmTests {
    private func model(
        _ scripted: ScriptedMarfa, confirm: (@MainActor (UInt64) async throws(MarfaError) -> Void)? = nil
    ) throws -> SettingsModel {
        SettingsModel(
            context: OwnerContext(
                server: try scripted.server(), grants: FixedGrants.everything, instanceID: instance, confirm: confirm))
    }

    /// A scripted Marfa that asks for a recent sign-in while `challenged` says so for a change's number, counted from 1.
    ///
    /// It answers other changes with `answer`, and holds the write rules at revision `r1` until it has had two changes,
    /// then at `r2`.
    private func start(
        _ tally: Tally, answer: ScriptedMarfa.Reply = .ok(config(revision: "r2")),
        challenged: @escaping @Sendable (Int) -> Bool
    ) async throws -> ScriptedMarfa {
        try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/config/settings"): .ok(listing)
            case ("GET", "/config"): .ok(config(revision: tally.changes > 1 ? "r2" : "r1"))
            case ("PATCH", "/config"): challenged(tally.change()) ? .recentSignInNeeded : answer
            default: .refusal(404, "not_found")
            }
        }
    }

    private func patches(_ scripted: ScriptedMarfa) -> [ScriptedMarfa.Request] {
        scripted.requests(to: "/config").filter { $0.method == "PATCH" }
    }

    @Test func aSwitchTheMarfaChallengesHasTheOwnerConfirmOnceAndSendsTheSameChangeAgain() async throws {
        let tally = Tally()
        let scripted = try await start(tally) { $0 == 1 }
        defer { scripted.stop() }
        let ages = Mutex<[UInt64]>([])
        let settings = try model(scripted) { age throws(MarfaError) in ages.withLock { $0.append(age) } }
        await settings.reload()

        #expect(await settings.setSwitch(.allowPrivateAddresses, to: true, confirmingWith: nil))

        #expect(ages.withLock { $0 } == [OwnerContext.recentSignInGrace])
        let sent = patches(scripted).map(\.body)
        #expect(sent.count == 2)
        #expect(sent.first == sent.last)
        #expect(settings.refusals["allow_private_addresses"] == nil)
        #expect(settings.problem == nil)
    }

    @Test func aFolderTheMarfaChallengesIsSentAgainAsTypedAndTheFieldClears() async throws {
        let tally = Tally()
        let scripted = try await start(tally) { $0 == 1 }
        defer { scripted.stop() }
        let settings = try model(scripted) { _ throws(MarfaError) in _ = tally.ask() }
        await settings.reload()
        settings.typeDraft("/Volumes/Backups ", for: "backup_path")

        #expect(await settings.sendDraft("backup_path", confirmingWith: nil))

        #expect(tally.asked == 1)
        let sent = patches(scripted).map { $0.json?["backup_path"] as? String }
        #expect(sent == ["/Volumes/Backups ", "/Volumes/Backups "])
        #expect(settings.drafts["backup_path"] == nil)
        #expect(settings.refusals["backup_path"] == nil)
    }

    @Test func anOwnerWhoClosesOrDeclinesTheSheetChangesNothingAndTryingAgainAsksAgain() async throws {
        let tally = Tally()
        // The Marfa asks until the owner confirms, which they do the third time they are asked.
        let scripted = try await start(tally) { _ in tally.asked < 3 }
        defer { scripted.stop() }
        let settings = try model(scripted) { _ throws(MarfaError) in
            switch tally.ask() {
            case 1: throw .canceled(message: "closed")
            case 2: throw .forbidden(code: "access_denied", message: "the owner did not approve", server: nil)
            default: break
            }
        }
        await settings.reload()
        settings.typeDraft("/Volumes/Backups", for: "backup_path")

        #expect(!(await settings.sendDraft("backup_path", confirmingWith: nil)))
        #expect(settings.refusals["backup_path"] == .notConfirmed)
        #expect(settings.refusals["backup_path"]?.message(keepingDraft: true) == Words.failureNotConfirmed.string)
        #expect(settings.drafts["backup_path"] == "/Volumes/Backups")
        #expect(tally.changes == 1)

        #expect(!(await settings.sendDraft("backup_path", confirmingWith: nil)))
        #expect(settings.refusals["backup_path"] == .notConfirmed)
        #expect(tally.changes == 2)

        #expect(await settings.sendDraft("backup_path", confirmingWith: nil))
        #expect(tally.asked == 3)
        #expect(tally.changes == 4)
        #expect(settings.drafts["backup_path"] == nil)
        #expect(settings.refusals["backup_path"] == nil)
    }

    @Test func aSecondChallengeAfterConfirmingFailsOnceAndTheNextTryConfirmsAgain() async throws {
        let tally = Tally()
        // Another client's sign-in is kept while the sheet shows, so the change sent again is challenged again.
        let scripted = try await start(tally) { $0 < 4 }
        defer { scripted.stop() }
        let settings = try model(scripted) { _ throws(MarfaError) in _ = tally.ask() }
        await settings.reload()

        #expect(!(await settings.setSwitch(.allowPrivateAddresses, to: true, confirmingWith: nil)))

        #expect(tally.asked == 1)
        #expect(tally.changes == 2)
        #expect(settings.refusals["allow_private_addresses"] == .confirmationNeeded)
        // A switch holds no text to send again: turning it once more asks.
        #expect(!settings.offersConfirmation("allow_private_addresses"))

        #expect(await settings.setSwitch(.allowPrivateAddresses, to: true, confirmingWith: nil))

        #expect(tally.asked == 2)
        #expect(tally.changes == 4)
        #expect(settings.refusals["allow_private_addresses"] == nil)
    }

    @Test func aKeyIsToldToUseTheAppItSignedInWithAndNoSheetShows() async throws {
        let tally = Tally()
        let refusing = try await start(tally, answer: .refusal(403, "app_sign_in_required")) { _ in false }
        defer { refusing.stop() }
        let settings = try model(refusing) { _ throws(MarfaError) in _ = tally.ask() }
        await settings.reload()

        #expect(!(await settings.setSwitch(.allowPrivateAddresses, to: true, confirmingWith: nil)))

        #expect(tally.asked == 0)
        #expect(tally.changes == 1)
        #expect(settings.refusals["allow_private_addresses"] == .appSignInRequired)

        // A key the Marfa challenges has no sign-in to confirm, as the app lends it with no sheet of its own.
        let challenging = try await start(Tally()) { _ in true }
        defer { challenging.stop() }
        let keyed = try model(challenging)
        await keyed.reload()
        keyed.typeDraft("/Volumes/Backups", for: "backup_path")

        #expect(!(await keyed.sendDraft("backup_path", confirmingWith: nil)))

        #expect(challenging.writes.count == 1)
        #expect(keyed.refusals["backup_path"] == .appSignInRequired)
        #expect(keyed.drafts["backup_path"] == "/Volumes/Backups")
    }

    @Test func aResendThatCannotReachTheMarfaSaysItNeedsAConnectionAndKeepsTheText() async throws {
        let tally = Tally()
        let scripted = try await start(tally) { _ in true }
        defer { scripted.stop() }
        let gone = try Server(url: try ScriptedMarfa.gone(), key: "mk_test")
        let lease = OwnerLease(server: try scripted.server(), grants: FixedGrants.everything)
        // The connection goes while the sheet shows.
        let settings = SettingsModel(
            context: OwnerContext(
                lease: lease, instanceID: instance, confirm: { _ throws(MarfaError) in lease.server = gone }))
        await settings.reload()
        settings.typeDraft("/Volumes/Backups", for: "backup_path")

        #expect(!(await settings.sendDraft("backup_path", confirmingWith: nil)))

        #expect(tally.changes == 1)
        #expect(settings.refusals["backup_path"] == .offline)
        #expect(settings.drafts["backup_path"] == "/Volumes/Backups")
    }

    @Test func aResendTheMarfaFindsChangedSinceItWasReadKeepsTheRevisionAndShowsTheConflict() async throws {
        let tally = Tally()
        let conflict = ScriptedMarfa.Reply.refusal(409, "version_conflict", "changed", details: "{\"revision\":\"r2\"}")
        let scripted = try await start(tally, answer: conflict) { $0 == 1 }
        defer { scripted.stop() }
        let settings = try model(scripted) { _ throws(MarfaError) in _ = tally.ask() }
        await settings.reload()
        var draft = try #require(settings.enforcementDraft)
        draft.levers.strictMode = ["user.mine"]
        settings.enforcementDraft = draft

        #expect(!(await settings.saveEnforcement(confirmingWith: nil)))

        #expect(tally.asked == 1)
        #expect(patches(scripted).map { $0.json?["enforcement_revision"] as? String } == ["r1", "r1"])
        #expect(settings.problem?.isConflict == true)
        #expect(settings.conflict?.enforcementRevision == "r2")
        #expect(settings.enforcementDraft?.levers.strictMode == ["user.mine"])
    }

    @Test func aChangeTheMarfaTakesAtOnceShowsNoSheet() async throws {
        let tally = Tally()
        let scripted = try await start(tally) { _ in false }
        defer { scripted.stop() }
        let settings = try model(scripted) { _ throws(MarfaError) in _ = tally.ask() }
        await settings.reload()

        #expect(await settings.setSwitch(.allowPrivateAddresses, to: true, confirmingWith: nil))

        #expect(tally.asked == 0)
        #expect(tally.changes == 1)
    }

    @Test func aDeclinedSheetAfterAFieldLostFocusLeavesTheTextAndTheWayToConfirm() async throws {
        let tally = Tally()
        let scripted = try await start(tally) { _ in true }
        defer { scripted.stop() }
        let settings = try model(scripted) { _ throws(MarfaError) in
            _ = tally.ask()
            throw .canceled(message: "closed")
        }
        await settings.reload()
        settings.typeDraft("/Volumes/Backups", for: "backup_path")
        await settings.sendDraft("backup_path", asking: false)

        #expect(!(await settings.sendDraft("backup_path", confirmingWith: nil)))

        #expect(tally.asked == 1)
        #expect(tally.changes == 2)
        #expect(settings.drafts["backup_path"] == "/Volumes/Backups")
        #expect(settings.refusals["backup_path"] == .notConfirmed)
        #expect(settings.refusals["backup_path"]?.message(keepingDraft: true) == Words.failureNotConfirmed.string)
        #expect(settings.offersConfirmation("backup_path"))

        // Leaving the field again still shows no sheet.
        await settings.sendDraft("backup_path", asking: false)
        #expect(tally.asked == 1)
        #expect(settings.offersConfirmation("backup_path"))
    }

    @Test func aQuitWhileTheOwnerIsConfirmingSaysToConfirmOrCancelFirst() async throws {
        let tally = Tally()
        let scripted = try await start(tally) { $0 == 1 }
        defer { scripted.stop() }
        let sheet = Gate()
        let settings = try model(scripted) { _ throws(MarfaError) in await sheet.wait() }
        await settings.reload()
        settings.typeDraft("/Volumes/Backups", for: "backup_path")
        let send = Task { await settings.sendDraft("backup_path", confirmingWith: nil) }
        try await reach { sheet.arrivals == 1 }

        let failure = await settings.saveDraft()

        #expect(failure == .rejected(Words.settingsStillConfirming.string))
        #expect(tally.changes == 1)
        sheet.open()
        #expect(await send.value)
        #expect(settings.drafts["backup_path"] == nil)
    }

    @Test func aSaveForAQuitShowsNoSheetAndSaysTheOwnerMustConfirm() async throws {
        let tally = Tally()
        let scripted = try await start(tally) { _ in true }
        defer { scripted.stop() }
        let settings = try model(scripted) { _ throws(MarfaError) in _ = tally.ask() }
        await settings.reload()
        settings.typeDraft("/Volumes/Backups", for: "backup_path")

        let failure = await settings.saveDraft()

        #expect(failure == .confirmationNeeded)
        #expect(failure?.offersConfirmation == true)
        #expect(failure?.offersSignIn == false)
        #expect(tally.asked == 0)
        #expect(tally.changes == 1)
        #expect(settings.drafts["backup_path"] == "/Volumes/Backups")
    }
}
