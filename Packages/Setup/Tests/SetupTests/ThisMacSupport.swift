import AuthenticationServices
import Foundation
import MarfaAPI
import MarfaInstall
import MarfaTesting
import SwiftUI
import Synchronization
import TestSupport
import Testing

@testable import Setup

private let canceled = InstallFailure(stage: .removing, kind: .canceled, reason: "canceled")

let hostProofUnavailable = InstallFailure(
    stage: .downloading, kind: .proofUnavailable,
    reason: "The proof of who made connector host release 0.4.2 could not be fetched, so nothing was installed.")
let hostProofFailed = InstallFailure(
    stage: .downloading, kind: .proofFailed,
    reason: "The proof of connector host release 0.4.2 does not hold. Nothing was installed.")

/// Builds a canned answer from its JSON, and fails the call, not the test run, when the JSON no longer decodes.
private func fixture<Value>(_ make: () throws -> Value) throws(InstallFailure) -> Value {
    do { return try make() } catch {
        throw InstallFailure(stage: .downloading, kind: .refused, reason: "the test's canned answer: \(error)")
    }
}

/// Marfa on this Mac, as the test sets it, recording each call; a call waits on `gate` while one is set.
final class FakeLocalMarfa: MarfaInstalling {
    let configuration: InstallConfiguration

    struct State {
        var status: LocalMarfa.Status = .notInstalled
        /// Another Marfa on this Mac, which only a read that keeps to it finds.
        var another: LocalMarfa.Status?
        /// What Marfa reports once installed.
        var installs: LocalMarfa.Status?
        var statusFailure: InstallFailure?
        /// Why an install did not finish, after it left what `installs` says.
        var installFailure: InstallFailure?
        var startFailure: InstallFailure?
        var stopFailure: InstallFailure?
        var removeFailure: InstallFailure?
        /// Every folder and name that an install refuses, because a LaunchAgent has that name.
        var namesInUse: [String] = []
        var upgradeFailure: InstallFailure?
        /// What Marfa reports once it is updated.
        var upgrades: LocalMarfa.Status?
        var link: SetupLink?
        /// Where each install went, and the missing Marfas it was told to pass over.
        var installed: [InstallConfiguration] = []
        var passedOver: [FoundMarfa] = []
        /// The folder of each Marfa that was upgraded.
        var upgraded: [URL] = []
        var calls: [String] = []
        var gate: Gate?
    }

    let state = Mutex(State())

    init(status: LocalMarfa.Status = .notInstalled, home: String = "/Users/mira") {
        var configuration = InstallConfiguration(home: URL(filePath: home, directoryHint: .isDirectory))
        configuration.name = "marfa"
        self.configuration = configuration
        state.withLock { $0.status = status }
    }

    func set(_ change: (inout State) -> Void) { state.withLock { change(&$0) } }

    var calls: [String] { state.withLock { $0.calls } }

    private func call(_ name: String) async throws(InstallFailure) {
        let gate = state.withLock { state -> Gate? in
            state.calls.append(name)
            return state.gate
        }
        if let gate, !(await gate.wait()) { throw canceled }
    }

    func install(
        _ configuration: InstallConfiguration, passingOver missing: [FoundMarfa],
        progress: @escaping @Sendable (LocalMarfa.Progress) -> Void
    ) async throws(InstallFailure) -> InstallReport {
        if case .installed(let found, _) = state.withLock({ $0.status }) {
            throw InstallFailure(stage: .downloading, kind: .alreadyInstalled(found), reason: "It is there.")
        }
        if state.withLock({ $0.namesInUse }).contains(configuration.name) {
            throw InstallFailure(
                stage: .downloading, kind: .nameInUse(folder: configuration.serverFolder), reason: "It has the name.")
        }
        try await call("install")
        state.withLock {
            $0.installed.append(configuration)
            $0.passedOver = missing
        }
        state.withLock { if let installs = $0.installs { $0.status = installs } }
        if let failure = state.withLock({ $0.installFailure }) { throw failure }
        return try fixture { try report() }
    }

    func installPrograms(for marfa: FoundMarfa, progress: @escaping @Sendable (LocalMarfa.Progress) -> Void)
        async throws(InstallFailure)
    {
        try await call("install programs")
    }

    func upgrade(_ marfa: FoundMarfa) async throws(InstallFailure) -> UpgradeReport {
        try refuseHomebrew(marfa, "brew upgrade marfa")
        try await call("upgrade")
        state.withLock { $0.upgraded.append(marfa.folder) }
        if let failure = state.withLock({ $0.upgradeFailure }) { throw failure }
        state.withLock { if let upgrades = $0.upgrades { $0.status = upgrades } }
        return try fixture {
            try JSONDecoder().decode(UpgradeReport.self, from: Data(#"{"release": "0.0.199", "changed": true}"#.utf8))
        }
    }

    /// As the package does for a Marfa whose programs Homebrew installed.
    private func refuseHomebrew(_ marfa: FoundMarfa, _ command: String) throws(InstallFailure) {
        guard marfa.isFromHomebrew else { return }
        throw InstallFailure(
            stage: .upgrade, kind: .ownedByHomebrew(marfa, command: command),
            reason: "Homebrew installed it. Run: \(command)")
    }

    func setupLink(for marfa: FoundMarfa) async throws(InstallFailure) -> SetupLink? {
        state.withLock { $0.link }
    }

    func status(showing marfa: FoundMarfa?) async throws(InstallFailure) -> LocalMarfa.Status {
        let (status, another, failure) = state.withLock { ($0.status, $0.another, $0.statusFailure) }
        if case .installed(let found, _) = another, found.folder == marfa?.folder, let another { return another }
        if let failure { throw failure }
        return status
    }

    func start(_ marfa: FoundMarfa) async throws(InstallFailure) {
        try await call("start")
        if let failure = state.withLock({ $0.startFailure }) { throw failure }
        try setRunning(true)
    }

    func stop(_ marfa: FoundMarfa) async throws(InstallFailure) {
        try await call("stop")
        if let failure = state.withLock({ $0.stopFailure }) { throw failure }
        try setRunning(false)
    }

    private func setRunning(_ running: Bool) throws(InstallFailure) {
        guard case .installed(let found, let status) = state.withLock({ $0.status }) else { return }
        let next = try fixture { try status.with(running: running) }
        state.withLock { $0.status = .installed(found, next) }
    }

    func removeKeepingData(_ marfa: FoundMarfa) async throws(InstallFailure) -> URL {
        try refuseHomebrew(marfa, "brew uninstall marfa")
        try await call("remove")
        if let failure = state.withLock({ $0.removeFailure }) { throw failure }
        state.withLock { $0.status = .removedKeepingData }
        return marfa.folder
    }
}

/// The connector host on this Mac, as the test sets it, recording each call; a call waits on `gate` while one is set.
final class FakeHost: ConnectorHostInstalling {
    struct State {
        var status: ConnectorHostStatus?
        /// What the host reports once installed.
        var installs: ConnectorHostStatus?
        var installFailure: InstallFailure?
        /// What a run of the installer changes before it ends, whether or not it fails.
        var duringInstall: (@Sendable (inout State) -> Void)?
        /// Why the newest release can't be installed, which its check finds before anything runs.
        var releaseFailure: InstallFailure?
        /// The check of the newest release waits on this, and then goes on even when it was canceled meanwhile.
        var releaseGate: Gate?
        var statusFailure: InstallFailure?
        /// How many reads of an installed host find it not running yet, as a service that is starting.
        var startingReads = 0
        var statusReads = 0
        var update: ConnectorHostUpdate?
        var checkFailure: InstallFailure?
        var updateFailure: InstallFailure?
        var updates: ConnectorHostStatus?
        var dailyFailure: InstallFailure?
        var removeFailure: InstallFailure?
        /// Why each install of the Apple bridge in turn fails; one with none left succeeds.
        var bridgeFailures: [InstallFailure] = []
        var calls: [String] = []
        var links: [URL] = []
        var arguments: [[String]] = []
        var gate: Gate?
    }

    let state = Mutex(State())

    func set(_ change: (inout State) -> Void) { state.withLock { change(&$0) } }

    var calls: [String] { state.withLock { $0.calls } }

    private func call(_ name: String) async throws(InstallFailure) {
        let gate = state.withLock { state -> Gate? in
            state.calls.append(name)
            return state.gate
        }
        if let gate, !(await gate.wait()) { throw canceled }
    }

    func checkRelease(progress: @escaping @Sendable (LocalConnectorHost.Progress) -> Void) async throws(InstallFailure)
        -> ConnectorHostRelease
    {
        if let failure = state.withLock({ $0.releaseFailure }) { throw failure }
        if let gate = state.withLock({ $0.releaseGate }) { await gate.wait() }
        return .standIn()
    }

    func install(
        _ release: ConnectorHostRelease, link: URL, arguments: [String],
        progress: @escaping @Sendable (LocalConnectorHost.Progress) -> Void
    ) async throws(InstallFailure) {
        state.withLock {
            $0.links.append(link)
            $0.arguments.append(arguments)
        }
        try await call("install")
        state.withLock { $0.duringInstall?(&$0) }
        if let failure = state.withLock({ $0.installFailure }) { throw failure }
        state.withLock { $0.status = $0.installs }
    }

    func status() async throws(InstallFailure) -> ConnectorHostStatus? {
        let (status, failure, starting) = state.withLock { state in
            state.statusReads += 1
            let starting = state.status != nil && state.startingReads > 0
            if starting { state.startingReads -= 1 }
            return (state.status, state.statusFailure, starting)
        }
        if let failure { throw failure }
        guard starting, let status else { return status }
        return try fixture { try status.with(running: false) }
    }

    func checkForUpdate() async throws(InstallFailure) -> ConnectorHostUpdate {
        state.withLock { $0.calls.append("check") }
        let (update, failure) = state.withLock { ($0.update, $0.checkFailure) }
        if let failure { throw failure }
        if let update { return update }
        return try fixture { try hostUpdate(release: "0.4.2", newest: "0.4.2") }
    }

    func update() async throws(InstallFailure) {
        try await call("update")
        if let failure = state.withLock({ $0.updateFailure }) { throw failure }
        state.withLock { if let updates = $0.updates { $0.status = updates } }
    }

    func setDailyUpdates(_ on: Bool) async throws(InstallFailure) {
        try await call(on ? "updates on" : "updates off")
        if let failure = state.withLock({ $0.dailyFailure }) { throw failure }
        guard let current = state.withLock({ $0.status }) else { return }
        let status = try fixture { try current.with(dailyUpdates: on) }
        state.withLock { $0.status = status }
    }

    func remove() async throws(InstallFailure) {
        try await call("remove")
        if let failure = state.withLock({ $0.removeFailure }) { throw failure }
        state.withLock { $0.status = nil }
    }

    func installBridge() async throws(InstallFailure) {
        try await call("install bridge")
        let failure = state.withLock { $0.bridgeFailures.isEmpty ? nil : $0.bridgeFailures.removeFirst() }
        if let failure { throw failure }
    }
}

/// The open Marfa, as the test sets it: the hosts it makes and deletes, whether it asks the owner to confirm it's them,
/// and its own update status, read by read.
final class FakeControl: MarfaControl {
    let address: URL

    struct State {
        var createFailure: ControlFailure?
        /// How many asks for a new host are answered by asking the owner to confirm it's them.
        var challenges = 0
        /// How many times the owner was asked to confirm it's them, and why they did not.
        var confirms = 0
        var confirmFailure: ControlFailure?
        /// While set, the sign-in that confirms it stays open, whatever becomes of who waits for it.
        var confirmGate: Gate?
        var made = NewConnectorHost(id: "host-1", link: URL(string: "https://mira.marfa.so/connector-hosts/link#code")!)
        var deleteFailures: [ControlFailure] = []
        /// Whether the Marfa still has a host it is asked about.
        var hasHost: Result<Bool, ControlFailure> = .success(true)
        /// Every host asked to be deleted, and those deleted.
        var deleted: [String] = []
        var forgotten: [String] = []
        /// The name of every host asked for, past any confirmation.
        var created: [String] = []
        /// While set, the answer that asks the owner to confirm it's them waits on it, as a Marfa that is slow to answer.
        var challengeGate: Gate?
        /// While set, the answer with the host just made waits on it.
        var createGate: Gate?
        /// Each read of the update status takes the next answer; the last one repeats.
        var reads: [Result<ServerUpdate, ControlFailure>] = []
        var started: Result<ServerUpdate, ControlFailure>?
        var startCount = 0
        /// While set, each read of the update status waits on it.
        var held: Gate?
        /// While set, each delete waits on it, as a Marfa that does not answer.
        var deleteGate: Gate?
        /// Each plugin's settings changes, in order.
        var settingsChanged: [String: [[String: ConnectorSettingChange]]] = [:]
        var settingsFailure: ControlFailure?
        /// The host that runs each plugin's connector; a plugin not here has none.
        var hosts: [String: String] = [:]
        var hostFailure: ControlFailure?
    }

    let state = Mutex(State())

    init(_ address: String = "http://localhost:8613") {
        self.address = URL(string: address)!
    }

    func set(_ change: (inout State) -> Void) { state.withLock { change(&$0) } }

    func changeConnectorSettings(_ changes: [String: ConnectorSettingChange], ofPlugin plugin: String)
        async throws(ControlFailure)
    {
        let failure = state.withLock { state in
            state.settingsChanged[plugin, default: []].append(changes)
            return state.settingsFailure
        }
        if let failure { throw failure }
    }

    func connectorHost(ofPlugin plugin: String) async throws(ControlFailure) -> String? {
        let (host, failure) = state.withLock { ($0.hosts[plugin], $0.hostFailure) }
        if let failure { throw failure }
        return host
    }

    func confirmSignIn(using session: WebAuthenticationSession?) async throws(ControlFailure) {
        let (failure, gate) = state.withLock { state in
            state.confirms += 1
            return (state.confirmFailure, state.confirmGate)
        }
        if let gate { _ = await Task { await gate.wait() }.value }
        if let failure { throw failure }
    }

    /// A canceled task's call fails, as a real request does, though the Marfa makes the host.
    func createConnectorHost(named name: String) async throws(ControlFailure) -> NewConnectorHost {
        let (failure, made, gate) = state.withLock { state -> (ControlFailure?, NewConnectorHost, Gate?) in
            if state.challenges > 0 {
                state.challenges -= 1
                return (confirmationNeeded, state.made, state.challengeGate)
            }
            state.created.append(name)
            return (state.createFailure, state.made, state.createGate)
        }
        if let gate, !(await gate.wait()) { throw ControlFailure(reason: "canceled") }
        if let failure { throw failure }
        return made
    }

    /// A canceled task's call fails, as a real request does.
    func deleteConnectorHost(id: String) async throws(ControlFailure) {
        if let gate = state.withLock({ $0.deleteGate }) {
            if !(await gate.wait()) { throw ControlFailure(reason: "canceled") }
        }
        let failure = state.withLock { state -> ControlFailure? in
            state.deleted.append(id)
            if Task.isCancelled { return ControlFailure(reason: "canceled") }
            return state.deleteFailures.isEmpty ? nil : state.deleteFailures.removeFirst()
        }
        if let failure { throw failure }
        state.withLock { $0.forgotten.append(id) }
    }

    func hasConnectorHost(id: String) async throws(ControlFailure) -> Bool {
        try state.withLock(\.hasHost).get()
    }

    func updateStatus() async throws(ControlFailure) -> ServerUpdate {
        if let held = state.withLock({ $0.held }), !(await held.wait()) {
            throw ControlFailure(reason: "canceled")
        }
        let read = state.withLock { state -> Result<ServerUpdate, ControlFailure> in
            if state.reads.count > 1 { return state.reads.removeFirst() }
            return state.reads.first ?? .failure(ControlFailure(reason: "no answer set"))
        }
        return try read.get()
    }

    func startUpdate() async throws(ControlFailure) -> ServerUpdate {
        let started = state.withLock { state in
            state.startCount += 1
            return state.started
        }
        guard let started else { throw ControlFailure(reason: "not ready") }
        return try started.get()
    }
}

/// How the Marfa asks the owner to confirm it's them, and how the owner and a key answer.
let confirmationNeeded = ControlFailure(reason: "sign in again", unconfirmed: .needed)
let confirmationDeclined = ControlFailure(reason: "canceled", unconfirmed: .declined)
let confirmationWithAKey = ControlFailure(reason: "a key has no sign-in to confirm", unconfirmed: .keySignIn)

extension LocalPrograms {
    /// An install with no page to confirm it's the owner through; a test's Marfa answers for the owner.
    func installHost(on control: any MarfaControl, named name: String) async {
        await installHost(on: control, named: name, confirmingWith: nil)
    }
}

/// What `marfa server status --json` reports for an install that only this Mac reaches.
func serverStatus(
    running: Bool = true, answering: Bool = true, autostart: String = "on", access: String = "local",
    address: String = "http://localhost:8613", release: String? = "0.0.190", claimed: Bool? = true
) throws -> ServerStatus {
    let recorded = release.map { "\"\($0)\"" } ?? "null"
    let text = """
        {"dir": "/Users/mira/marfa-server", "name": "marfa", "runtime": "native", "release": \(recorded),
         "running_release": \(running ? recorded : "null"), "service": "the launchd agent so.marfa.server.marfa",
         "running": \(running), "answering": \(answering && running), "healthy": \(answering && running),
         "claimed": \(running ? claimed.map(String.init) ?? "null" : "null"), "address": "\(address)", "port": 8613, "access": "\(access)", "autostart": "\(autostart)",
         "log": ""}
        """
    return try JSONDecoder().decode(ServerStatus.self, from: Data(text.utf8))
}

/// What `marfa-connector-host status --json` reports.
func hostStatus(
    linked: Bool = true, origin: String? = "http://localhost:8613", release: String = "0.4.2", id: String = "host-1",
    running: Bool = true, dailyUpdates: Bool = true, service: Bool = true,
    files: String = "/Users/mira/Library/Application Support/Marfa/Connector Host"
) throws -> ConnectorHostStatus {
    let text = """
        {"linked": \(linked), "name": "Mira’s Mac", "id": "\(id)", "origin": \(origin.map { "\"\($0)\"" } ?? "null"),
         "release": "\(release)", "files": "\(files)",
         "daily_updates": \(dailyUpdates), "service": \(service ? #"{"installed": true, "file": "x.plist"}"# : "null"),
         "running": \(running)}
        """
    return try JSONDecoder().decode(ConnectorHostStatus.self, from: Data(text.utf8))
}

/// What `marfa-connector-host update --check --json` reports.
func hostUpdate(release: String, newest: String) throws -> ConnectorHostUpdate {
    let text = #"{"release": "\#(release)", "newest": "\#(newest)", "available": \#(release != newest)}"#
    return try JSONDecoder().decode(ConnectorHostUpdate.self, from: Data(text.utf8))
}

extension ServerStatus {
    func with(running: Bool) throws -> ServerStatus {
        try serverStatus(
            running: running, autostart: autostart, access: access, address: address, release: release,
            claimed: claimed)
    }
}

/// A Marfa on this Mac as the package finds it, in `folder`.
func foundMarfa(
    folder: String = "/Users/mira/marfa-server", name: String = "marfa", release: String? = "0.0.190",
    isFromHomebrew: Bool = false
) -> FoundMarfa {
    FoundMarfa(
        folder: URL(filePath: folder, directoryHint: .isDirectory), name: name,
        program: URL(filePath: isFromHomebrew ? "/opt/homebrew/bin/marfa" : "/Users/mira/.local/bin/marfa"),
        release: release, isFromHomebrew: isFromHomebrew,
        log: URL(filePath: "/Users/mira/Library/Logs/Marfa/\(name).log"))
}

extension LocalMarfa.Status {
    /// The Marfa in the default folder, which this app installed.
    static func installed(_ status: ServerStatus) -> Self { .installed(foundMarfa(release: status.release), status) }
}

extension MarfaState {
    /// As `LocalMarfa.Status.installed(_:)`.
    static func installed(_ status: ServerStatus) -> Self { .installed(foundMarfa(release: status.release), status) }
}

extension ConnectorHostStatus {
    func with(dailyUpdates: Bool? = nil, running: Bool? = nil) throws -> ConnectorHostStatus {
        try hostStatus(
            linked: linked, origin: origin, release: release ?? "", id: id ?? "", running: running ?? self.running,
            dailyUpdates: dailyUpdates ?? self.dailyUpdates, service: service != nil)
    }
}

/// 8 December 2026, 09:02 in London.
let checkTime = Date(timeIntervalSince1970: 1_796_720_520)

@MainActor
func thisMac(
    marfa: FakeLocalMarfa? = FakeLocalMarfa(), host: FakeHost? = FakeHost(), arguments: [String] = [],
    records: UserDefaults? = nil, personsHostIsLoaded: Bool = false, forgetLimitAtQuit: Duration = .seconds(5),
    hostStartLimit: Duration = .seconds(5), hasBridge: Bool = false
) -> LocalPrograms {
    LocalPrograms(
        installer: marfa, host: host, hostArguments: arguments, records: records,
        personsHostIsLoaded: { personsHostIsLoaded }, hasBridge: { hasBridge },
        pollInterval: .milliseconds(1), updateLimit: .seconds(5), hostStartLimit: hostStartLimit,
        forgetLimitAtQuit: forgetLimitAtQuit, now: { checkTime })
}

/// Settings that count how often each key is written.
final class CountingRecords: ScratchDefaults, @unchecked Sendable {
    private let writes = Mutex<[String: Int]>([:])

    func writes(of key: String) -> Int { writes.withLock { $0[key, default: 0] } }

    override func set(_ value: Any?, forKey key: String) {
        writes.withLock { $0[key, default: 0] += 1 }
        super.set(value, forKey: key)
    }

    override func removeObject(forKey key: String) {
        writes.withLock { $0[key, default: 0] += 1 }
        super.removeObject(forKey: key)
    }
}

@MainActor
final class Closes {
    var count = 0
    var problem: String?
}

@MainActor
func context(_ control: FakeControl? = FakeControl(), closes: Closes = Closes()) -> ThisMacContext {
    ThisMacContext(
        control: control,
        closeOpenMarfa: {
            closes.count += 1
            return closes.problem
        }, appName: "Marfa Browser", hostName: "Mira’s Mac")
}

/// The calendar the rows are worked out in: London's.
let london: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Europe/London") ?? .gmt
    return calendar
}()

/// The time of the check, as the rows write it.
@MainActor
var checkedAt: String { ThisMacRows.time(checkTime, calendar: london, locale: Locale(identifier: "en_GB")) }

@MainActor
func rows(_ programs: LocalPrograms, _ context: ThisMacContext) -> ThisMacRows {
    ThisMacRows(
        programs: programs, context: context, now: checkTime, calendar: london, locale: Locale(identifier: "en_GB"))
}
