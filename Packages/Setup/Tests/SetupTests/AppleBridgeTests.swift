import AppleBridgeControl
import BrowserCore
import Foundation
import MarfaAPI
import Synchronization
import TestSupport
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
        /// Calls that wait on a gate before they act, by name.
        var gates: [String: Gate] = [:]
        /// A gate the next read of the service waits on after it reads, so it answers what it read before.
        var holdNextService: Gate?
        /// Whether an approve holds the bridge's approve lock, as it does until its store returns.
        var approveLocked = false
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

    /// Calls `name`, after its gate opens when it has one.
    private func gatedCall(_ name: String) async throws(BridgeFailure) {
        if let gate = state.withLock({ $0.gates[name] }) { await gate.wait() }
        try call(name)
    }

    func service() async -> BridgeServiceState {
        let (service, gate) = state.withLock { state in
            defer { state.holdNextService = nil }
            return (state.service, state.holdNextService)
        }
        if let gate { await gate.wait() }
        return service
    }
    func status() -> BridgeReading? { state.withLock(\.reading) }

    func turnOn(replacingAnother: Bool) async throws(BridgeFailure) {
        try await gatedCall(replacingAnother ? "turnOn replacing" : "turnOn")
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
        set { $0.approveLocked = true }
        defer { set { $0.approveLocked = false } }
        try await store("key-of-\(plugin.rawValue)")
        set { $0.approvals[plugin] = Date(timeIntervalSince1970: 0) }
    }

    /// Waits for an approve's lock as the bridge does, blocking its thread, and gives up after two seconds.
    func revoke(_ plugin: BridgePlugin) throws(BridgeFailure) {
        try call("revoke \(plugin.rawValue)")
        let deadline = ContinuousClock.now + .seconds(2)
        while state.withLock(\.approveLocked) {
            guard ContinuousClock.now < deadline else { throw .timedOut }
            Thread.sleep(forTimeInterval: 0.01)
        }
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
    private func bridge(_ carrier: FakeCarrier) -> AppleBridge {
        AppleBridge(carrier: carrier, appName: "Marfa Browser")
    }

    @Test func statesFollowWhatTheBridgeSaysOfItself() {
        let cases: [(BridgeServiceState, BridgeReading?, ThisMacBridgeState)] = [
            (.off, nil, .off),
            (.carriedByAnother, nil, .carriedByAnother),
            (.turnedOffInLoginItems, nil, .turnedOffInLoginItems),
            (.on, nil, .notRunning),
            (.on, reading(running: false), .notRunning),
            (.on, reading(.failed(reason: "no home")), .failed("no home")),
            (.on, reading(.portInUse(port: 47219, byBridge: false)), .portInUse(port: 47219, byBridge: false)),
            (.on, reading(.portInUse(port: 47219, byBridge: true)), .portInUse(port: 47219, byBridge: true)),
            (.on, reading(), .running(port: 47219)),
        ]
        for (service, reading, state) in cases {
            #expect(AppleBridge.state(service: service, reading: reading, working: false) == state)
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

    @Test(.timeLimit(.minutes(1))) func aReadDuringAnApprovesLastReadKeepsTheApproval() async throws {
        let carrier = FakeCarrier {
            $0.service = .on
            $0.reading = reading()
        }
        let bridge = bridge(carrier)
        await bridge.read()
        let settling = Gate()
        carrier.set { $0.holdNextService = settling }
        let approving = Task { await bridge.approve("apple-reminders") { _, _ in nil } }
        try await reach { settling.arrivals == 1 }
        let held = Gate()
        carrier.set { $0.holdNextService = held }
        let reading = Task { await bridge.read() }
        try await reach { held.arrivals == 1 }
        settling.open()
        await approving.value
        #expect(bridge.standing(of: "apple-reminders")?.holdsKey == true)
        held.open()
        await reading.value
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

    @Test func aPortChangeTellsOnlyTheApprovedPluginsThisMacsHostRuns() async {
        let carrier = FakeCarrier {
            $0.approvals = [
                .appleReminders: Date(timeIntervalSince1970: 0), .appleNotes: Date(timeIntervalSince1970: 0),
                .appleMusic: Date(timeIntervalSince1970: 0),
            ]
        }
        let bridge = bridge(carrier)
        await bridge.read()
        let control = FakeControl()
        control.set { $0.hosts = ["apple-reminders": "host-1", "apple-notes": "host-2"] }
        await bridge.changePort(47300, telling: control, onHost: "host-1")
        #expect(
            control.state.withLock(\.settingsChanged) == [
                "apple-reminders": [[BridgePlugin.portSetting: .number(47300)]]
            ])
        #expect(bridge.portNotTold == nil)

        control.set { $0.settingsFailure = ControlFailure(reason: "no such plugin", isNotFound: true) }
        await bridge.tellPort(47300, to: control, onHost: "host-1")
        #expect(bridge.portNotTold == nil)

        control.set { $0.settingsFailure = ControlFailure(reason: "The Marfa isn’t answering.") }
        await bridge.tellPort(47300, to: control, onHost: "host-1")
        #expect(bridge.portNotTold == 47300)

        control.set {
            $0.settingsFailure = nil
            $0.hostFailure = ControlFailure(reason: "The Marfa isn’t answering.")
        }
        await bridge.tellPort(47300, to: control, onHost: "host-1")
        #expect(bridge.portNotTold == 47300)

        control.set { $0.hostFailure = nil }
        await bridge.tellPort(47300, to: control, onHost: "host-1")
        #expect(bridge.portNotTold == nil)
    }

    @Test func aPortChangeTheHostsMarfaCannotBeToldOfSaysSo() async {
        let carrier = FakeCarrier { $0.approvals = [.appleReminders: Date(timeIntervalSince1970: 0)] }
        let bridge = bridge(carrier)
        await bridge.read()
        await bridge.changePort(47300, telling: FakeControl(), onHost: nil)
        #expect(bridge.portNotTold == 47300)
        await bridge.tellPort(47300, to: FakeControl(), onHost: "host-1")
        #expect(bridge.portNotTold == nil)
        await bridge.tellPort(47300, to: nil, onHost: nil)
        #expect(bridge.portNotTold == 47300)

        carrier.set { $0.approvals = [:] }
        await bridge.read()
        await bridge.tellPort(47300, to: nil, onHost: nil)
        #expect(bridge.portNotTold == nil)
    }

    @Test(.timeLimit(.minutes(1))) func revokingDuringAnApproveWaitsForItOffTheMainActor() async throws {
        let carrier = FakeCarrier {
            $0.service = .on
            $0.reading = reading()
        }
        let bridge = bridge(carrier)
        await bridge.read()
        let stored = Gate()
        let approving = Task { await bridge.approve("apple-reminders") { _, _ in await stored.wait() ? nil : "" } }
        try await reach { stored.arrivals == 1 }
        #expect(!bridge.canRevoke(.appleReminders))
        let revoking = Task { await bridge.revoke("apple-reminders") { true } }
        try await reach { carrier.calls.contains("revoke apple-reminders") }
        stored.open()
        await approving.value
        await revoking.value
        #expect(bridge.problem == nil)
        #expect(carrier.calls == ["approve apple-reminders", "revoke apple-reminders"])
        #expect(carrier.state.withLock(\.approvals).isEmpty)
        #expect(bridge.canRevoke(.appleReminders))
    }

    @Test(.timeLimit(.minutes(1))) func aPortChangeWhileTheBridgeIsBusyTellsTheMarfaNothing() async throws {
        let carrier = FakeCarrier { $0.approvals = [.appleReminders: Date(timeIntervalSince1970: 0)] }
        let turningOn = Gate()
        carrier.set { $0.gates["turnOn"] = turningOn }
        let bridge = bridge(carrier)
        await bridge.read()
        let starting = Task { await bridge.turnOn() }
        try await reach { turningOn.arrivals == 1 }
        let control = FakeControl()
        await bridge.changePort(47300, telling: control, onHost: "host-1")
        turningOn.open()
        await starting.value
        #expect(!carrier.calls.contains("setPort 47300"))
        #expect(control.state.withLock(\.settingsChanged).isEmpty)
    }

    @Test(.timeLimit(.minutes(1))) func aReadDuringTheLaunchUpdateShowsTheBridgeStarting() async throws {
        let carrier = FakeCarrier { $0.service = .on }
        let turningOn = Gate()
        carrier.set { $0.gates["turnOn"] = turningOn }
        let bridge = bridge(carrier)
        let launching = Task { await bridge.turnOnAtLaunch() }
        try await reach { turningOn.arrivals == 1 }
        await bridge.read()
        #expect(bridge.state == .starting)
        #expect(!bridge.canSwitch)
        turningOn.open()
        await launching.value
        #expect(carrier.calls == ["turnOn"])
    }

    @Test(.timeLimit(.minutes(1))) func anOlderReadDoesNotUndoANewerTurnOff() async throws {
        let carrier = FakeCarrier {
            $0.service = .on
            $0.reading = reading()
        }
        let bridge = bridge(carrier)
        await bridge.read()
        let held = Gate()
        carrier.set { $0.holdNextService = held }
        let reading = Task { await bridge.read() }
        try await reach { held.arrivals == 1 }
        await bridge.turnOff()
        #expect(bridge.state == .off)
        held.open()
        await reading.value
        #expect(bridge.state == .off)
    }

    @Test func removingAKeyCountsAPluginTheMarfaLacksAsDone() async {
        let control = FakeControl()
        #expect(await ThisMacPage.removeKey(of: .appleReminders, on: control, thisMacHost: .canInstall))
        #expect(control.state.withLock(\.settingsChanged)["apple-reminders"] == [[BridgePlugin.keySetting: .remove]])

        control.set { $0.settingsFailure = ControlFailure(reason: "no such plugin", isNotFound: true) }
        #expect(await ThisMacPage.removeKey(of: .appleReminders, on: control, thisMacHost: .canInstall))
        control.set { $0.hostFailure = ControlFailure(reason: "no such plugin", isNotFound: true) }
        #expect(await ThisMacPage.removeKey(of: .appleReminders, on: control, thisMacHost: .canInstall))

        control.set {
            $0.hostFailure = nil
            $0.settingsFailure = ControlFailure(reason: "The Marfa isn’t answering.")
        }
        #expect(await !ThisMacPage.removeKey(of: .appleReminders, on: control, thisMacHost: .canInstall))
    }

    @Test func revokingOnThisMacLeavesAKeyFromAnotherMacsBridge() async {
        let control = FakeControl()
        control.set { $0.hosts = ["apple-reminders": "studio"] }
        #expect(await ThisMacPage.removeKey(of: .appleReminders, on: control, thisMacHost: .linked("mac")))
        #expect(await ThisMacPage.removeKey(of: .appleReminders, on: control, thisMacHost: .canInstall))
        #expect(await ThisMacPage.removeKey(of: .appleReminders, on: control, thisMacHost: .linkedToAnother("a.marfa")))
        #expect(control.state.withLock(\.settingsChanged).isEmpty)

        #expect(await ThisMacPage.removeKey(of: .appleReminders, on: control, thisMacHost: .linked("studio")))
        #expect(control.state.withLock(\.settingsChanged)["apple-reminders"] == [[BridgePlugin.keySetting: .remove]])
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
        #expect(walk.refusal(of: step, facts, asked: [], bridge: "Marfa Apple Bridge") == nil)
        #expect(
            walk.refusal(of: step, facts, asked: [step], bridge: "Marfa Apple Bridge")
                == Words.walkFullDiskAccessStillOff("Marfa Apple Bridge"))
    }
}
