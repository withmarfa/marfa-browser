import BrowserCore
import Foundation
import Marfa
import MarfaAPI
import TestSupport
import Testing

@testable import OwnerPages

private typealias F = PluginFixtures

@Suite(.timeLimit(.minutes(1)))
@MainActor
struct PluginBridgeTests {
    private func facts(
        _ state: ThisMacBridgeState, _ standing: ThisMacBridgeStanding = .reminders(),
        place: PluginBridge.Place = .thisMac, keySet: Bool? = false, readOnly: Bool = false, cannotAct: String? = nil
    ) -> PluginBridge {
        PluginBridge(
            standing: standing, state: state, place: place, keySet: keySet, readOnly: readOnly, cannotAct: cannotAct)
    }

    private func blue(_ facts: PluginBridge) -> [PluginBridge.Row.Kind] { facts.rows.filter(\.isMain).map(\.kind) }

    @Test func theNextStepGoesInTheDesignsOrderAndOnlyItsButtonIsBlue() {
        let off = facts(.off)
        #expect(off.need?.action == .turnOn)
        #expect(blue(off) == [.bridge])
        #expect(!off.approvalRow.canAct)

        let noDiskAccess = facts(.running(port: 47219), .reminders(grants: [.fullDiskAccess: .off, .appAccess: .on]))
        #expect(noDiskAccess.need?.action == .setUp)
        #expect(blue(noDiskAccess) == [.permissions])

        let notApproved = facts(.running(port: 47219))
        #expect(notApproved.need?.words == Words.nextBridgeApprove.string)
        #expect(blue(notApproved) == [.approval])
        let changesWait = facts(
            .running(port: 47219), .reminders(grants: [.fullDiskAccess: .on, .appAccess: .notSetUp]))
        #expect(blue(changesWait) == [.approval])

        let approved = ThisMacBridgeStanding.reminders(approval: .approved(.now))
        #expect(facts(.running(port: 47219), approved, keySet: true).need == nil)
        #expect(blue(facts(.running(port: 47219), approved, keySet: true)).isEmpty)
        #expect(facts(.running(port: 47219), approved, keySet: false).approvalRow.action == .approveAgain)

        let busy = approved.answering(.unavailable(.busy, message: "store_busy"))
        #expect(facts(.running(port: 47219), busy, keySet: true).need == nil)
        let noData = approved.answering(.unavailable(.noData, message: "store_missing"))
        #expect(facts(.running(port: 47219), noData, keySet: true).need?.action == .openApp)
    }

    @Test func aChangePermissionOffOnlyHoldsChangesAndNothingWhileReadOnly() {
        let standing = ThisMacBridgeStanding.reminders(
            approval: .approved(.now), grants: [.fullDiskAccess: .on, .appAccess: .notSetUp],
            answer: .available(changesWait: true))

        let changing = facts(.running(port: 47219), standing, keySet: true)
        #expect(changing.need == nil)
        #expect(changing.permissionsRow.line == Words.bridgeChangesWait([.appAccess], app: "Reminders"))
        #expect(changing.needsWalkThrough)

        let readOnly = facts(.running(port: 47219), standing, keySet: true, readOnly: true)
        #expect(readOnly.permissionsRow.tone == .quiet && readOnly.permissionsRow.action == nil)
        #expect(readOnly.answerRow(.available(changesWait: true)).line == Words.bridgeAvailable.string)
        #expect(!readOnly.needsWalkThrough)
    }

    @Test func onlyPermissionsKnownToBeOnAreSaidToBe() {
        func line(_ grants: [ThisMacBridgeGrant: ThisMacGrantState], readOnly: Bool = false) -> String? {
            facts(.running(port: 47219), .reminders(grants: grants), readOnly: readOnly).permissionsRow.line
        }
        let known: [ThisMacBridgeGrant: ThisMacGrantState] = [.fullDiskAccess: .on, .appAccess: .unknown]
        let unknown: [ThisMacBridgeGrant: ThisMacGrantState] = [.fullDiskAccess: .unknown, .appAccess: .unknown]
        #expect(line([.fullDiskAccess: .on, .appAccess: .on]) == "Full Disk Access and Reminders access are on.")
        #expect(line(known) == "Full Disk Access is on.")
        #expect(
            line(known, readOnly: true) == "Full Disk Access is on. Nothing else is needed while it’s read only.")
        #expect(line(unknown) == "Not known")
        #expect(line(unknown, readOnly: true) == "Not known")
    }

    @Test func anotherMachinesHostLeavesTheBridgeToThatMacAndNamesOnlyAMissingKey() {
        #expect(PluginBridge.place(host: nil, thisMac: .canInstall, hostName: nil) == .noHost)
        #expect(PluginBridge.place(host: F.studioID, thisMac: .linked(F.studioID), hostName: "Studio Mac") == .thisMac)
        #expect(
            PluginBridge.place(host: F.serverID, thisMac: .linked(F.studioID), hostName: "Server")
                == .otherHost("Server"))
        #expect(PluginBridge.place(host: F.serverID, thisMac: .unknown, hostName: "Server") == .thisMac)

        #expect(facts(.off, place: .otherHost("Server"), keySet: true).need == nil)
        #expect(facts(.off, place: .otherHost("Server")).need?.words == Words.nextBridgeApproveOn("Server"))
        #expect(facts(.off, place: .noHost).need?.step == .whereItRuns)
    }

    @Test func aHostLinkedToAnotherMarfaKeepsThePageOffTheBridgeAndSaysWhy() {
        let elsewhere = Words.bridgeLinkedElsewhere("a.marfa.so")
        #expect(PluginBridge.cannotAct(thisMac: .linkedToAnother("a.marfa.so")) == elsewhere)
        #expect(PluginBridge.cannotAct(thisMac: .unknown) == "")
        for state in [ThisMacHostState.linked(F.studioID), .canInstall, .installing, .unavailable("Needs you.")] {
            #expect(PluginBridge.cannotAct(thisMac: state) == nil)
        }

        let notApproved = facts(.running(port: 47219), keySet: true, cannotAct: elsewhere)
        #expect(notApproved.need?.words == elsewhere && notApproved.need?.action == nil)
        #expect(notApproved.approvalRow.line == elsewhere && !notApproved.approvalRow.canAct)
        #expect(blue(notApproved).isEmpty)
        let approved = facts(
            .running(port: 47219), .reminders(approval: .approved(.now)), keySet: true, cannotAct: elsewhere)
        #expect(approved.approvalRow.action == .revoke && !approved.approvalRow.canAct)
        #expect(facts(.off, place: .noHost, cannotAct: elsewhere).need?.words == elsewhere)

        let unread = facts(.running(port: 47219), cannotAct: "")
        #expect(!unread.approvalRow.canAct && unread.approvalRow.line == Words.bridgeNotApproved.string)
    }

    @Test func offlineDimsApprovingButNotRevoking() {
        let approved = facts(.running(port: 47219), .reminders(approval: .approved(.now)), keySet: true)
        #expect(approved.approvalRow.canAct(cannotStore: "Your Marfa isn’t answering."))
        let notApproved = facts(.running(port: 47219))
        #expect(!notApproved.approvalRow.canAct(cannotStore: "Your Marfa isn’t answering."))
        #expect(notApproved.approvalRow.canAct(cannotStore: nil))
    }

    @Test func removingThePluginRevokesOnlyAKeyTheBridgeAndTheMarfaBothHold() {
        let running = ThisMacBridgeState.running(port: 47219)
        #expect(facts(running, .reminders(approval: .approved(.now)), keySet: true).removalRevokes)
        #expect(
            facts(running, .reminders(approval: .notStored("refused"), holdsKey: true), keySet: true).removalRevokes)
        #expect(facts(running, .reminders(approval: .approving), keySet: false).removalRevokes)

        #expect(!facts(running, .reminders(approval: .approved(.now)), keySet: false).removalRevokes)
        #expect(!facts(running, .reminders(approval: .approved(.now)), keySet: nil).removalRevokes)
        #expect(!facts(running, .reminders(approval: .notStored("refused")), keySet: true).removalRevokes)
        #expect(!facts(running, .reminders(), keySet: true).removalRevokes)
        #expect(
            !facts(running, .reminders(approval: .approved(.now)), keySet: true, cannotAct: "Linked elsewhere.")
                .removalRevokes)
    }

    @Test func aPortAnotherBridgeHoldsLeadsToThisMacsChange() {
        let held = facts(.portInUse(port: 47219, byBridge: true))
        #expect(held.need?.words == Words.nextBridgeChoosePort.string && held.need?.action == .showThisMac)
        #expect(held.bridgeRow.action == .showThisMac && blue(held) == [.bridge])

        let other = facts(.portInUse(port: 47219, byBridge: false))
        #expect(other.need?.action == .restart && other.bridgeRow.action == .restart)
    }

    @Test func theSettingsTheBridgeFillsAreNoGapOfThePlugin() async throws {
        let settings = try await F.decoded(F.remindersSettings(keySet: false)) {
            try await $0.connectorSettings(ofPlugin: "apple-reminders")
        }
        #expect(ConnectorGaps.of(settings: settings, signIn: nil).missing == ["Bridge key"])
        #expect(
            ConnectorGaps.of(
                settings: settings, signIn: nil, leavingOut: ThisMacBridgeStanding.reminders().filledSettings) == .none)
    }

    // MARK: The key

    private func reminders(_ scripted: ScriptedMarfa, grants: any OwnerGrants = FixedGrants.everything) async throws
        -> ConnectorModel
    {
        let connector = ConnectorModel(
            context: OwnerContext(server: try scripted.server(), grants: grants, instanceID: F.instance),
            plugin: "apple-reminders")
        await connector.reload()
        return connector
    }

    private func store(_ connector: ConnectorModel) async -> String? {
        await connector.storeBridgeKey("made-by-the-bridge", keySetting: "apple_bridge_key")
    }

    /// A plugin of an older release declares a port setting, which stays the owner's to set.
    @Test(arguments: [false, true])
    func approvingStoresTheKeyAloneAndKeepsIt(declaresPort: Bool) async throws {
        let port: Int? = declaresPort ? 47300 : nil
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/plugins/apple-reminders/connector"): .ok(F.control("apple-reminders", paused: false))
            case ("GET", "/plugins/apple-reminders/connector/settings"):
                .ok(F.remindersSettings(keySet: false, port: port))
            case ("PATCH", "/plugins/apple-reminders/connector/settings"):
                .ok(F.remindersSettings(keySet: true, port: port))
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let connector = try await reminders(scripted)

        #expect(await store(connector) == nil)

        let sent = scripted.writes.compactMap(\.json)
        #expect(sent.map { Array($0.keys) } == [["apple_bridge_key"]])
        #expect(sent.first?["apple_bridge_key"] as? String == "made-by-the-bridge")
        #expect(connector.settings?.settings.first { $0.name == "apple_bridge_key" }?.state == .secret(.set))
        var held = ""
        dump(connector, to: &held)
        #expect(!held.contains("made-by-the-bridge"))
    }

    @Test func aRefusedKeyIsSaidWithoutItAndRevokingRemovesTheKey() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/plugins/apple-reminders/connector"): .ok(F.control("apple-reminders", paused: false))
            case ("GET", "/plugins/apple-reminders/connector/settings"): .ok(F.remindersSettings(keySet: true))
            case ("PATCH", "/plugins/apple-reminders/connector/settings")
            where request.json?["apple_bridge_key"] is String:
                .refusal(400, "validation_error", "made-by-the-bridge is refused")
            case ("PATCH", "/plugins/apple-reminders/connector/settings"): .ok(F.remindersSettings(keySet: false))
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let connector = try await reminders(scripted)

        let refusal = try #require(await store(connector))
        #expect(!refusal.contains("made-by-the-bridge"))

        #expect(await connector.clearSecret("apple_bridge_key"))
        #expect(scripted.writes.last?.json?["apple_bridge_key"] is NSNull)
    }

    @Test func withoutManagingConnectorsNoKeyIsSent() async throws {
        let scripted = try await ScriptedMarfa.start { _ in .refusal(404, "not_found") }
        defer { scripted.stop() }
        let connector = try await reminders(scripted, grants: FixedGrants([]))

        #expect(await store(connector) != nil)
        #expect(await !connector.clearSecret("apple_bridge_key"))
        #expect(scripted.writes.isEmpty)
    }
}

extension ThisMacBridgeStanding {
    fileprivate func answering(_ answer: ThisMacBridgeAnswer) -> Self {
        ThisMacBridgeStanding(
            app: app, keySetting: keySetting,
            readOnlySetting: readOnlySetting, readNeeds: readNeeds, changeNeeds: changeNeeds, grants: grants,
            approval: approval, holdsKey: holdsKey, answer: answer)
    }
}
