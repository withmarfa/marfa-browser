import AppleBridgeControl
import BrowserCore
import Foundation
import MarfaAPI
import Synchronization
import Testing

@testable import Setup

/// The bridge as a test sets it, recording each call by name.
final class FakeCarrier: BridgeCarrying {
    struct State {
        var service: BridgeServiceState = .off
        var reading: BridgeReading?
        var approvals: [BridgePlugin: Date] = [:]
        /// What the next call that can fail throws, once.
        var failure: BridgeFailure?
        /// What the bridge reads of itself after it is asked to check its permissions again.
        var afterRefresh: BridgeReading?
        var answers: [BridgePlugin: ThisMacBridgeAnswer] = [:]
        var calls: [String] = []
    }

    let state = Mutex(State())
    let displayName = "Marfa Apple Bridge"

    init(_ change: (inout State) -> Void = { _ in }) { state.withLock { change(&$0) } }

    func set(_ change: (inout State) -> Void) { state.withLock { change(&$0) } }
    var calls: [String] { state.withLock(\.calls) }

    private func call(_ name: String) throws(BridgeFailure) {
        let failure = state.withLock { state in
            state.calls.append(name)
            defer { state.failure = nil }
            return state.failure
        }
        if let failure { throw failure }
    }

    func service() async -> BridgeServiceState { state.withLock(\.service) }
    func status() -> BridgeReading? { state.withLock(\.reading) }

    func turnOn(replacingAnother: Bool) async throws(BridgeFailure) {
        try call(replacingAnother ? "turnOn replacing" : "turnOn")
        set { $0.service = .on }
    }

    func restart() async throws(BridgeFailure) { try call("restart") }

    func turnOff() async throws(BridgeFailure) {
        try call("turnOff")
        set { $0.service = .off }
    }

    func uninstall() async throws(BridgeFailure) -> Bool {
        try call("uninstall")
        set { $0.service = .off }
        return true
    }

    func setPort(_ port: Int) async throws(BridgeFailure) { try call("setPort \(port)") }

    func ask(_ ask: BridgeRequests.Ask, waitingUpTo limit: Duration) async throws(BridgeFailure) -> String? {
        try call("ask \(ask)")
        if ask == .refresh {
            set { state in state.reading = state.afterRefresh ?? state.reading }
        }
        return nil
    }

    func approvals() throws(BridgeFailure) -> [BridgePlugin: Date] { state.withLock(\.approvals) }

    func approve(_ plugin: BridgePlugin, storingKeyWith store: @escaping @Sendable (String) async throws -> Void)
        async throws
    {
        try call("approve \(plugin.rawValue)")
        try await store("key-of-\(plugin.rawValue)")
        set { $0.approvals[plugin] = Date(timeIntervalSince1970: 0) }
    }

    func revoke(_ plugin: BridgePlugin) throws(BridgeFailure) {
        try call("revoke \(plugin.rawValue)")
        set { $0.approvals[plugin] = nil }
    }

    func answer(_ plugin: BridgePlugin, port: Int) async -> ThisMacBridgeAnswer? {
        state.withLock { $0.answers[plugin] }
    }
    func acceptLibrarySize() throws(BridgeFailure) { try call("acceptLibrarySize") }
    func revealInstalledCopy() {}
    @MainActor func appEnded() {}
}

func reading(
    _ server: BridgeStatus.Server = .running(port: 47219), running: Bool = true,
    permissions: [BridgePermission: PermissionState] = [:]
) -> BridgeReading {
    BridgeReading(server: server, port: 47219, permissions: permissions, musicSignedIn: nil, isRunning: running)
}

@MainActor struct AppleBridgeTests {
    private func bridge(_ carrier: FakeCarrier, isInApplications: Bool = true) -> AppleBridge {
        AppleBridge(carrier: carrier, isInApplications: isInApplications, appName: "Marfa Browser")
    }

    @Test func statesFollowWhatTheBridgeSaysOfItself() {
        let cases: [(BridgeServiceState, BridgeReading?, Bool, ThisMacBridgeState)] = [
            (.off, nil, true, .off),
            (.off, nil, false, .notInApplications),
            (.carriedByAnother, nil, true, .carriedByAnother),
            (.turnedOffInLoginItems, nil, true, .turnedOffInLoginItems),
            (.on, nil, true, .notRunning),
            (.on, reading(running: false), true, .notRunning),
            (.on, reading(.failed(reason: "no home")), true, .failed("no home")),
            (.on, reading(.portInUse(port: 47219, byBridge: false)), true, .portInUse(port: 47219, byBridge: false)),
            (.on, reading(.portInUse(port: 47219, byBridge: true)), true, .portInUse(port: 47219, byBridge: true)),
            (.on, reading(), true, .running(port: 47219)),
        ]
        for (service, reading, isInApplications, state) in cases {
            #expect(
                AppleBridge.state(
                    service: service, reading: reading, working: false, isInApplications: isInApplications)
                    == state)
        }
    }

    @Test func turnsOnAtLaunchOnlyWhileOn() async {
        let off = FakeCarrier()
        await bridge(off).turnOnAtLaunch()
        #expect(off.calls.isEmpty)

        let on = FakeCarrier {
            $0.service = .on
            $0.reading = reading()
        }
        let bridge = bridge(on)
        await bridge.turnOnAtLaunch()
        #expect(on.calls == ["turnOn"])
        #expect(bridge.state == .running(port: 47219))
    }

    @Test func restartTurnsOnABridgeThatIsNotOn() async {
        let carrier = FakeCarrier { $0.failure = .notRunning }
        await bridge(carrier).restart()
        #expect(carrier.calls == ["restart", "turnOn"])
    }

    @Test func anUnsignedBuildSaysWhy() async {
        let carrier = FakeCarrier { $0.failure = .signedWithoutTeam }
        let bridge = bridge(carrier)
        await bridge.turnOn()
        #expect(bridge.problem == Words.bridgeProblemUnsigned("Marfa Browser"))
        #expect(bridge.state == .off)
    }

    @Test func checksPermissionsAgainWhileOneAPluginNeedsIsOff() async {
        let carrier = FakeCarrier {
            $0.service = .on
            $0.reading = reading(permissions: [.fullDiskAccess: .denied])
            $0.afterRefresh = reading(permissions: [.fullDiskAccess: .granted])
            $0.approvals = [.appleReminders: Date(timeIntervalSince1970: 0)]
        }
        let bridge = bridge(carrier)
        await bridge.read()
        #expect(carrier.calls.isEmpty)
        await bridge.read()
        #expect(carrier.calls == ["ask refresh"])
        #expect(bridge.standing(of: "apple-reminders")?.grants[.fullDiskAccess] == .on)
        await bridge.read()
        #expect(carrier.calls == ["ask refresh"])
    }

    @Test func approvingStoresTheKeyAndThePortOnce() async {
        let carrier = FakeCarrier {
            $0.service = .on
            $0.reading = reading()
        }
        let bridge = bridge(carrier)
        await bridge.read()
        var stored: [(String, Int)] = []
        await bridge.approve("apple-reminders") { key, port in
            stored.append((key, port))
            return nil
        }
        #expect(stored.map(\.0) == ["key-of-apple-reminders"])
        #expect(stored.map(\.1) == [47219])
        #expect(bridge.standing(of: "apple-reminders")?.approval == .approved(Date(timeIntervalSince1970: 0)))
    }

    @Test func aRefusedStoreKeepsTheOldApproval() async {
        let carrier = FakeCarrier()
        let bridge = bridge(carrier)
        await bridge.approve("apple-reminders") { _, _ in "You can’t change this plugin’s settings." }
        #expect(carrier.state.withLock(\.approvals).isEmpty)
        #expect(
            bridge.standing(of: "apple-reminders")?.approval == .notStored("You can’t change this plugin’s settings."))
    }

    @Test func revokesInTheBridgeBeforeTheMarfa() async {
        let carrier = FakeCarrier { $0.approvals = [.appleReminders: Date(timeIntervalSince1970: 0)] }
        let bridge = bridge(carrier)
        await bridge.read()
        var revokedFirst = false
        await bridge.revoke("apple-reminders") {
            revokedFirst = carrier.state.withLock(\.approvals).isEmpty
            return false
        }
        #expect(revokedFirst)
        #expect(bridge.standing(of: "apple-reminders")?.approval == .revokedKeyKept)
    }

    @Test func aRefusedRevokeLeavesTheMarfaAlone() async {
        let carrier = FakeCarrier {
            $0.approvals = [.appleReminders: Date(timeIntervalSince1970: 0)]
            $0.failure = .other("plugins.json isn’t valid")
        }
        let bridge = bridge(carrier)
        await bridge.read()
        var cleared = false
        await bridge.revoke("apple-reminders") {
            cleared = true
            return true
        }
        #expect(!cleared)
        #expect(bridge.problem == Words.bridgeProblem("plugins.json isn’t valid"))
    }

    @Test func aPortChangeTellsEachApprovedPlugin() async {
        let carrier = FakeCarrier {
            $0.approvals = [
                .appleReminders: Date(timeIntervalSince1970: 0), .appleNotes: Date(timeIntervalSince1970: 0),
            ]
        }
        let bridge = bridge(carrier)
        await bridge.read()
        let control = FakeControl()
        await bridge.changePort(47300, telling: control)
        let told = control.state.withLock(\.settingsChanged)
        #expect(told["apple-reminders"] == [[BridgePlugin.portSetting: .number(47300)]])
        #expect(told["apple-notes"] == [[BridgePlugin.portSetting: .number(47300)]])
        #expect(bridge.portNotTold == nil)

        control.set { $0.settingsFailure = ControlFailure(reason: "no such plugin", isNotFound: true) }
        await bridge.tellPort(47300, to: control)
        #expect(bridge.portNotTold == nil)

        control.set { $0.settingsFailure = ControlFailure(reason: "The Marfa isn’t answering.") }
        await bridge.tellPort(47300, to: control)
        #expect(bridge.portNotTold == 47300)
    }

    @Test func removingAKeyCountsAPluginTheMarfaLacksAsDone() async {
        let control = FakeControl()
        #expect(await ThisMacPage.removeKey(of: .appleReminders, on: control))
        #expect(control.state.withLock(\.settingsChanged)["apple-reminders"] == [[BridgePlugin.keySetting: .remove]])

        control.set { $0.settingsFailure = ControlFailure(reason: "no such plugin", isNotFound: true) }
        #expect(await ThisMacPage.removeKey(of: .appleReminders, on: control))

        control.set { $0.settingsFailure = ControlFailure(reason: "The Marfa isn’t answering.") }
        #expect(await !ThisMacPage.removeKey(of: .appleReminders, on: control))
    }
}

struct BridgeWalkTests {
    @Test func stepsAreOnlyWhatThePluginsAppNeeds() {
        #expect(
            BridgeWalk(plugin: .appleReminders, readOnly: false).steps == [
                .turnOn, .permission(.fullDiskAccess), .permission(.remindersFullAccess), .approve,
            ])
        #expect(
            BridgeWalk(plugin: .appleReminders, readOnly: true).steps == [
                .turnOn, .permission(.fullDiskAccess), .approve,
            ])
        #expect(
            BridgeWalk(plugin: .appleMusic, readOnly: false).steps == [
                .turnOn, .permission(.mediaLibrary), .signIn, .permission(.musicControl), .approve,
            ])
    }

    @Test func theCurrentStepSkipsWhatIsDoneOrSkipped() {
        let walk = BridgeWalk(plugin: .appleReminders, readOnly: false)
        var facts = WalkFacts(state: .off)
        #expect(walk.current(facts, skipping: []) == .turnOn)
        facts.state = .running(port: 47219)
        facts.permissions = [.fullDiskAccess: .granted, .remindersFullAccess: .addOnly]
        #expect(walk.current(facts, skipping: []) == .permission(.remindersFullAccess))
        #expect(walk.canSkip(.permission(.remindersFullAccess)))
        #expect(!walk.canSkip(.permission(.fullDiskAccess)))
        #expect(walk.current(facts, skipping: [.permission(.remindersFullAccess)]) == .approve)
        facts.approved = true
        #expect(walk.current(facts, skipping: [.permission(.remindersFullAccess)]) == nil)
    }

    @Test func fullDiskAccessStillOffSaysSoOnlyOnceAsked() {
        let walk = BridgeWalk(plugin: .appleNotes, readOnly: true)
        let facts = WalkFacts(state: .running(port: 47219), permissions: [.fullDiskAccess: .denied])
        let step = WalkStep.permission(.fullDiskAccess)
        #expect(walk.refusal(of: step, facts, asked: [], bridge: "Marfa Apple Bridge", appName: "Marfa Browser") == nil)
        #expect(
            walk.refusal(of: step, facts, asked: [step], bridge: "Marfa Apple Bridge", appName: "Marfa Browser")
                == Words.walkFullDiskAccessStillOff("Marfa Apple Bridge"))
    }
}
