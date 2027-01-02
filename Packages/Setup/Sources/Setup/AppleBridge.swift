import AppKit
import AppleBridgeControl
import BrowserCore
import Foundation
import MarfaAPI
import Observation
import SwiftUI

/// The Apple bridge on this Mac, whatever installed it, as This Mac and every plugin's page show it.
///
/// `AppRoot` makes one for the app, so work started on a page carries on when the page closes. It turns the bridge on
/// only when the person asks, and has the connector host install it first when there is none. The host updates it.
@MainActor @Observable public final class AppleBridge: ThisMacAppleBridge {
    public private(set) var state: ThisMacBridgeState = .reading
    public var problem: String? { changedSinceShown ? Words.thisMacChanged.string : rowProblem }
    /// ``problem`` as This Mac's row shows it, which tells of a change in an alert of its own.
    var rowProblem: String? { needsHost ? Words.bridgeProblemNoHost.string : failure }
    /// Whether the bridge wasn't turned on because this Mac had no connector host to install it, and still has none.
    var needsHost: Bool { lacksHost && manager?.hasHost != true }
    /// Why the last thing asked of the bridge failed, except that there is no connector host.
    private var failure: String?
    private var lacksHost = false
    /// What the bridge last wrote of itself.
    private(set) var reading: BridgeReading?
    /// The port the bridge serves on, or would.
    private(set) var port = BridgeProtocol.defaultPort
    /// When each plugin was approved on this Mac.
    private(set) var approvals: [BridgePlugin: Date] = [:]
    /// Whether removing the bridge asked macOS to forget its permissions, so the person checks Full Disk Access until
    /// a bridge is installed again.
    private(set) var removedPermissions = false
    /// Whether the last thing asked of the bridge did nothing, because it was no longer as it was shown.
    var changedSinceShown = false
    /// The bridge as the last read showed it, which an action holds a new read against.
    private(set) var shown: ProgramFacts?
    private var answers: [BridgePlugin: ThisMacBridgeAnswer] = [:]
    private var approving: [BridgePlugin: ThisMacBridgeApproval] = [:]
    private var service: BridgeServiceState?
    /// The work on the bridge under way.
    private var work: Work?
    /// Whether the bridge is on this Mac, on or off.
    private(set) var isInstalled = false
    /// How many reads of the bridge have begun, so one that ends after a newer one began changes nothing.
    private var reads = 0
    /// Whether the person was sent to System Settings or a macOS prompt since the bridge last checked its permissions.
    private var askedMacOS = false
    /// The read under way, which a second read waits for instead of reading again.
    private var reread: Task<Void, Never>?
    private let manager: (any BridgeManaging)?
    /// The app's name, as the words say it.
    let appName: String

    /// Work on the bridge under way.
    enum Work {
        /// Turning it on or off, starting it again, changing its port or removing it.
        case changing
        case installing
    }

    init(manager: (any BridgeManaging)?, appName: String) {
        self.manager = manager
        self.appName = appName
        if manager == nil { state = .notInThisBuild }
    }

    /// The person's own bridge, run as a service that outlives the app, which the connector host in `programs` installs.
    // periphery:ignore - the app calls it only in a Release build, which the index does not hold.
    public static func onThisMac(programs: LocalPrograms, appName: String) -> AppleBridge {
        let home = BridgeHome.resolve(environment: [:])
        let runner = LocalBridge.Runner.service(BridgeService(home: home), programs: programs)
        return AppleBridge(manager: LocalBridge(home: home, runner: runner), appName: appName)
    }

    /// A Debug build's bridge: the debug build of it that `MARFA_INSTALL_TEST_BRIDGE` names, run by the app in the test
    /// home while the app runs.
    ///
    /// Without that and `MARFA_INSTALL_TEST_HOME` it has none. It never touches the person's own bridge.
    public static func inTestHome(environment: [String: String], appName: String) -> AppleBridge {
        var manager: LocalBridge?
        if let home = testHome(environment: environment), let path = environment["MARFA_INSTALL_TEST_BRIDGE"],
            !path.isEmpty
        {
            manager = LocalBridge(home: home, runner: .child(ChildBridge(), program: URL(filePath: path)))
        }
        return AppleBridge(manager: manager, appName: appName)
    }

    static func testHome(environment: [String: String]) -> BridgeHome? {
        guard let home = environment["MARFA_INSTALL_TEST_HOME"], !home.isEmpty else { return nil }
        return BridgeHome(
            folder: URL(filePath: home, directoryHint: .isDirectory).appending(
                path: "Library/Application Support/WithMarfa/Apple Bridge", directoryHint: .isDirectory))
    }

    /// The bridge's name, as System Settings lists it.
    var displayName: String { manager?.displayName ?? "" }

    /// Whether This Mac shows the bridge: while it is on this Mac, or has approved a plugin.
    var isShown: Bool {
        switch state {
        case .turnedOffInLoginItems, .anotherProgram: true
        default: isInstalled || state.isOn || !approvals.isEmpty
        }
    }

    /// Whether the person can turn the bridge on or off from its switch.
    var canSwitch: Bool {
        switch state {
        case .reading, .notInThisBuild, .turnedOffInLoginItems, .anotherProgram, .installing, .starting: false
        case .off, .running, .portInUse, .failed, .notRunning, .unrecognized: work == nil
        }
    }

    /// Whether the person can remove the bridge.
    var canRemove: Bool { work == nil && (state.isOn || (state == .off && isInstalled)) }

    /// Whether the person can change the port: not while other work on the bridge is under way, or another program runs
    /// as the bridge.
    var canChangePort: Bool { work == nil && state != .anotherProgram }

    /// The plugins approved on this Mac, in a fixed order.
    var approvedPlugins: [BridgePlugin] { approvals.keys.sorted { $0.rawValue < $1.rawValue } }

    /// Each permission the approved plugins need, in the order This Mac lists them.
    var permissionsNeeded: [BridgePermission] {
        let needed = Set(approvals.keys.flatMap { $0.app.readNeeds + $0.app.changeNeeds })
        return BridgePermission.allCases.filter(needed.contains)
    }

    /// How `permission` stands, or `nil` while the bridge doesn't run.
    func grantState(of permission: BridgePermission) -> ThisMacGrantState? {
        guard let reading, reading.isRunning else { return nil }
        return reading.permissions[permission].map(Self.grantState) ?? .unknown
    }

    /// What the bridge answers `plugin`, or `nil` while it doesn't run or doesn't answer it.
    func answer(of plugin: BridgePlugin) -> ThisMacBridgeAnswer? { answers[plugin] }

    func approvedAt(_ plugin: BridgePlugin) -> Date? { approvals[plugin] }

    /// What the walk-through reads of the bridge; permissions only while it runs.
    var walkFacts: WalkFacts {
        let running = reading?.isRunning == true
        return WalkFacts(
            state: state, permissions: running ? reading?.permissions ?? [:] : [:],
            signedIn: running ? reading?.musicSignedIn : nil)
    }

    // MARK: Reading

    public func read() async {
        if let reread {
            await reread.value
            return
        }
        guard let manager else { return }
        let task = Task {
            if reading?.isRunning == true, askedMacOS || needsAreOff { await checkPermissions(manager) }
            await settle(manager)
        }
        reread = task
        await task.value
        reread = nil
    }

    /// Stops what the app started for this run alone, as it quits.
    public func appEnded() {
        manager?.appEnded()
    }

    /// Has the bridge check its permissions, if it runs.
    private func checkPermissions(_ manager: any BridgeManaging) async {
        askedMacOS = false
        _ = try? await manager.ask(.refresh, waitingUpTo: .seconds(10))
    }

    private func settle(_ manager: any BridgeManaging) async {
        reads += 1
        let read = reads
        let service = await manager.service()
        let build = manager.installedBuild()
        let reading = manager.status()
        var approvals = self.approvals
        var failure: BridgeFailure?
        do {
            approvals = try manager.approvals()
        } catch {
            failure = error
        }
        var answers: [BridgePlugin: ThisMacBridgeAnswer] = [:]
        if let port = Self.state(service: service, reading: reading, work: nil).port {
            for plugin in approvals.keys.sorted(by: { $0.rawValue < $1.rawValue }) {
                answers[plugin] = await manager.answer(plugin, port: port)
            }
        }
        guard read == reads else { return }
        self.service = service
        shown = .bridge(service, build: build)
        isInstalled = build != nil
        if isInstalled { removedPermissions = false }
        self.reading = reading
        port = reading?.port ?? manager.savedPort()
        self.approvals = approvals
        if let failure { self.failure = words(failure) }
        state = Self.state(service: service, reading: reading, work: work)
        self.answers = answers
    }

    /// How the bridge stands, from what was read of it.
    static func state(service: BridgeServiceState?, reading: BridgeReading?, work: Work?) -> ThisMacBridgeState {
        if work == .installing { return .installing }
        switch service {
        case nil: return .reading
        case .anotherProgram: return .anotherProgram
        case .turnedOffInLoginItems: return .turnedOffInLoginItems
        case .off: return work == nil ? .off : .starting
        case .on:
            if work != nil { return .starting }
            guard let reading, reading.isRunning else { return .notRunning }
            switch reading.server {
            case .starting: return .starting
            case .running(let port): return .running(port: port)
            case .portInUse(let port, let byBridge): return .portInUse(port: port, byBridge: byBridge)
            case .failed(let reason): return .failed(reason)
            case .unknown: return .unrecognized
            }
        }
    }

    /// Whether a permission an approved plugin needs is off, so the bridge checks again before a read.
    private var needsAreOff: Bool {
        approvals.keys.contains { plugin in
            guard let standing = standing(of: plugin.rawValue) else { return false }
            return standing.readNeedOff != nil || !standing.changeNeedsOff.isEmpty
        }
    }

    // MARK: Turning on and off

    public func turnOn() async {
        await work(asShown: shown, starts: true) { manager throws(BridgeFailure) in try await start(manager) }
    }

    /// Turns the bridge on, and installs it first when there is none.
    private func start(_ manager: any BridgeManaging) async throws(BridgeFailure) {
        if manager.installedBuild() == nil {
            show(.installing)
            defer { show(.changing) }
            try await manager.install()
        }
        try await manager.turnOn()
    }

    public func restart() async {
        if state == .turnedOffInLoginItems {
            BridgeService.openLoginItemsSettings()
            return
        }
        await work(asShown: shown, starts: true) { manager throws(BridgeFailure) in
            guard manager.installedBuild() != nil else { return try await start(manager) }
            do throws(BridgeFailure) {
                try await manager.restart()
            } catch .notRunning {
                try await manager.turnOn()
            }
        }
    }

    func turnOff(asShown asked: ProgramFacts? = nil) async {
        await work(asShown: asked) { manager throws(BridgeFailure) in try await manager.turnOff() }
    }

    /// Turns the bridge off and removes its copy; its approvals stay, so it serves them again once turned on.
    func remove(asShown asked: ProgramFacts? = nil) async {
        await work(asShown: asked ?? shown) { manager throws(BridgeFailure) in
            removedPermissions = try await manager.uninstall()
        }
    }

    /// Moves the bridge to `port`.
    ///
    /// The connector host reads it from the bridge's settings.
    func changePort(_ port: Int) async {
        await work(starts: true) { manager throws(BridgeFailure) in try await manager.setPort(port) }
    }

    /// Does `act` unless other work on the bridge is under way, then reads the bridge again.
    ///
    /// With `asShown`, it reads the bridge first too, and does nothing unless it is still so. When `act` `starts` the
    /// bridge, it also has it check its permissions, because one that just started doesn't know them yet.
    private func work(
        asShown: ProgramFacts? = nil, starts: Bool = false,
        _ act: (any BridgeManaging) async throws(BridgeFailure) -> Void
    ) async {
        guard let manager, work == nil else { return }
        forgetProblem()
        changedSinceShown = false
        show(.changing)
        if await hasChanged(manager, since: asShown) {
            changedSinceShown = true
        } else {
            do {
                try await act(manager)
                if starts { await checkPermissions(manager) }
            } catch {
                lacksHost = error == .noHost
                failure = words(error)
            }
        }
        work = nil
        await settle(manager)
    }

    private func show(_ work: Work) {
        self.work = work
        state = Self.state(service: service, reading: reading, work: work)
    }

    private func forgetProblem() {
        failure = nil
        lacksHost = false
    }

    /// Whether the bridge is no longer as `facts` have it.
    private func hasChanged(_ manager: any BridgeManaging, since facts: ProgramFacts?) async -> Bool {
        guard let facts else { return false }
        return await .bridge(manager.service(), build: manager.installedBuild()) != facts
    }

    // MARK: Permissions

    /// Has the bridge ask macOS for `permission`, or open where the person gives it.
    func ask(for permission: BridgePermission) async {
        guard let manager else { return }
        askedMacOS = true
        forgetProblem()
        do {
            if let message = try await manager.ask(.permission(permission), waitingUpTo: .seconds(120)) {
                failure = message
            }
        } catch {
            failure = words(error)
        }
        await settle(manager)
    }

    /// Opens System Settings where the person turns `permission` on.
    func openSettings(for permission: BridgePermission) {
        askedMacOS = true
        if let url = permission.settingsURL { NSWorkspace.shared.open(url) }
    }

    func revealInstalledCopy() {
        manager?.revealInstalledCopy()
    }

    public func openApp(of plugin: String) {
        guard let app = BridgePlugin(rawValue: plugin)?.app,
            let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.bundleIdentifier(of: app))
        else { return }
        askedMacOS = true
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    public func acceptLibrarySize(of plugin: String) async {
        guard let manager, BridgePlugin(rawValue: plugin)?.app == .music else { return }
        forgetProblem()
        do {
            try manager.acceptLibrarySize()
        } catch {
            failure = words(error)
        }
        await settle(manager)
    }

    private static func bundleIdentifier(of app: BridgedApp) -> String {
        switch app {
        case .reminders: "com.apple.reminders"
        case .notes: "com.apple.Notes"
        case .voiceMemos: "com.apple.VoiceMemos"
        case .music: "com.apple.Music"
        }
    }

    // MARK: Approving

    public func approve(_ plugin: String, storingWith store: @escaping @MainActor (String) async -> String?) async {
        guard let manager, let served = BridgePlugin(rawValue: plugin), approving[served] != .approving else { return }
        approving[served] = .approving
        forgetProblem()
        do {
            try await manager.approve(served) { key in
                if let reason = await store(key) { throw NotStored(reason: reason) }
            }
            approving[served] = nil
            // Recorded now: a read that starts during the settle below makes the settle drop what it read.
            approvals[served] = .now
        } catch let refused as NotStored {
            approving[served] = .notStored(refused.reason)
        } catch {
            approving[served] = nil
            failure = words(BridgeFailure(error))
        }
        await settle(manager)
    }

    /// Revokes `plugin` in the bridge, then has `clear` remove its key from the Marfa.
    ///
    /// The bridge revokes off the main actor: it waits there for an approve of the same plugin to end, and that
    /// approve's store runs on the main actor.
    public func revoke(_ plugin: String, clearingWith clear: @escaping @MainActor () async -> Bool) async {
        await revoke(plugin, asShown: nil, clearingWith: clear)
    }

    /// With `asked`, the bridge as it was when the person was asked, revokes nothing unless it is still so.
    func revoke(
        _ plugin: String, asShown asked: ProgramFacts?, clearingWith clear: @escaping @MainActor () async -> Bool
    ) async {
        guard let manager, let served = BridgePlugin(rawValue: plugin) else { return }
        forgetProblem()
        changedSinceShown = false
        if await hasChanged(manager, since: asked) {
            changedSinceShown = true
            await settle(manager)
            return
        }
        let revoked = await withCheckedContinuation { done in
            DispatchQueue.global().async {
                done.resume(returning: Result { () throws(BridgeFailure) in try manager.revoke(served) })
            }
        }
        if case .failure(let failure) = revoked {
            self.failure = words(failure)
            return
        }
        approvals[served] = nil
        approving[served] = await clear() ? nil : .revokedKeyKept
        await settle(manager)
    }

    /// Whether `plugin` can be revoked now: not while it is being approved.
    func canRevoke(_ plugin: BridgePlugin) -> Bool { approving[plugin] != .approving }

    /// The Marfa's refusal of a new key, which keeps the old one in force.
    private struct NotStored: Error {
        let reason: String
    }

    // MARK: A plugin's standing

    public func standing(of plugin: String) -> ThisMacBridgeStanding? {
        guard let served = BridgePlugin(rawValue: plugin) else { return nil }
        let app = served.app
        var readNeeds = app.readNeeds.map(Self.grant)
        if app == .music { readNeeds.insert(.signedIn, at: 1) }
        var grants: [ThisMacBridgeGrant: ThisMacGrantState] = [:]
        if let reading, reading.isRunning {
            for permission in app.readNeeds + app.changeNeeds {
                grants[Self.grant(permission)] = reading.permissions[permission].map(Self.grantState) ?? .unknown
            }
            if app == .music { grants[.signedIn] = reading.musicSignedIn.map { $0 ? .on : .off } ?? .unknown }
        }
        return ThisMacBridgeStanding(
            app: app.displayName, keySetting: BridgePlugin.keySetting, readOnlySetting: served.readOnlySetting,
            readNeeds: readNeeds,
            changeNeeds: app.changeNeeds.map(Self.grant), grants: grants,
            approval: approving[served] ?? approvals[served].map { .approved($0) } ?? .notApproved,
            holdsKey: approvals[served] != nil, answer: answers[served])
    }

    static func grant(_ permission: BridgePermission) -> ThisMacBridgeGrant {
        switch permission {
        case .fullDiskAccess: .fullDiskAccess
        case .remindersFullAccess: .appAccess
        case .notesShortcut: .shortcut
        case .notesControl, .musicControl: .appControl
        case .mediaLibrary: .mediaLibrary
        }
    }

    static func grantState(_ state: PermissionState) -> ThisMacGrantState {
        switch state {
        case .granted: .on
        case .addOnly: .addOnly
        case .denied: .off
        case .restricted: .restricted
        case .notAsked: .notSetUp
        case .unknown: .unknown
        }
    }

    // MARK: The walk-through

    public func walkThrough(_ request: ThisMacBridgeWalkThrough) -> AnyView {
        AnyView(BridgeWalkThrough(bridge: self, request: request))
    }

    // MARK: Words

    /// The words for `failure`, or `nil` where ``state`` or ``needsHost`` already says it or the person stopped it.
    func words(_ failure: BridgeFailure) -> String? {
        switch failure {
        case .anotherProgram, .turnedOffInLoginItems, .cancelled, .noHost: nil
        case .notSigned: Words.bridgeProblemNotSigned.string
        case .damaged: Words.bridgeProblemDamaged.string
        case .notRunning: Words.bridgeProblemNotRunning.string
        case .timedOut: Words.bridgeProblemTimedOut.string
        case .stillStopping: Words.bridgeProblemStillStopping.string
        case .putBack: Words.bridgeProblemPutBack.string
        case .hostBusy: Words.bridgeProblemHostBusy.string
        case .hostNotUpdated(let reason): Words.bridgeProblemHostNotUpdated(reason)
        case .noConnection: Words.bridgeProblemNoConnection.string
        case .needsNewerMacOS: Words.bridgeProblemMacOS.string
        case .wouldServeOwnFolder: Words.bridgeProblemOwnFolder.string
        case .refused(let reason): Words.bridgeProblemRefused(reason)
        case .notInstalled(let reason): Words.bridgeProblemNotInstalled(reason)
        case .other(let detail): Words.bridgeProblem(detail)
        }
    }
}
