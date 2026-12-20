import AppKit
import AppleBridgeControl
import BrowserCore
import Foundation
import MarfaAPI
import Observation
import SwiftUI

/// The Apple bridge this app carries, as This Mac and every plugin's page show it.
///
/// `AppRoot` makes one for the app, so work started on a page carries on when the page closes. It never turns the
/// bridge on unless the person asks, or at launch while it is already on, so an update of the app updates the bridge.
@MainActor @Observable public final class AppleBridge: ThisMacAppleBridge {
    public private(set) var state: ThisMacBridgeState = .reading
    public private(set) var problem: String?
    /// What the bridge last wrote of itself.
    private(set) var reading: BridgeReading?
    /// When each plugin was approved on this Mac.
    private(set) var approvals: [BridgePlugin: Date] = [:]
    /// Whether removing the bridge asked macOS to forget its permissions, so the person checks Full Disk Access.
    private(set) var removedPermissions = false
    /// The port the Marfa this Mac's connector host is linked to wasn't told of after it changed, or `nil`.
    private(set) var portNotTold: Int?
    private var answers: [BridgePlugin: ThisMacBridgeAnswer] = [:]
    private var approving: [BridgePlugin: ThisMacBridgeApproval] = [:]
    private var service: BridgeServiceState?
    private var working = false
    /// How many reads of the bridge have begun, so one that ends after a newer one began changes nothing.
    private var reads = 0
    /// Whether the person was sent to System Settings or a macOS prompt since the bridge last checked its permissions.
    private var askedMacOS = false
    /// The read under way, which a second read waits for instead of reading again.
    private var reread: Task<Void, Never>?
    private let carrier: (any BridgeCarrying)?
    /// The app's name, as the words say it.
    let appName: String

    init(carrier: (any BridgeCarrying)?, appName: String) {
        self.carrier = carrier
        self.appName = appName
        if carrier == nil { state = .notCarried }
    }

    /// The person's own bridge, run as a service that outlives the app.
    // periphery:ignore - the app calls it only in a Release build, which the index does not hold.
    public static func onThisMac(appName: String) -> AppleBridge {
        let home = BridgeHome.resolve(environment: [:])
        let carrier = BridgeProgram.carried().map {
            CarriedBridge(home: home, program: $0, runner: .service(BridgeService(home: home)))
        }
        return AppleBridge(carrier: carrier, appName: appName)
    }

    /// A Debug build's bridge: the carried helper, run by the app in the test home while it runs.
    ///
    /// Without `MARFA_INSTALL_TEST_HOME` it has none. It never touches the person's own bridge.
    public static func inTestHome(environment: [String: String], appName: String) -> AppleBridge {
        let carrier = testHome(environment: environment).flatMap { home in
            BridgeProgram.carried().map { CarriedBridge(home: home, program: $0, runner: .child(ChildBridge())) }
        }
        return AppleBridge(carrier: carrier, appName: appName)
    }

    static func testHome(environment: [String: String]) -> BridgeHome? {
        guard let home = environment["MARFA_INSTALL_TEST_HOME"], !home.isEmpty else { return nil }
        return BridgeHome(
            folder: URL(filePath: home, directoryHint: .isDirectory).appending(
                path: "Library/Application Support/WithMarfa/Apple Bridge", directoryHint: .isDirectory))
    }

    /// The bridge's name, as System Settings lists it.
    var displayName: String { carrier?.displayName ?? "" }

    /// Whether This Mac shows the bridge: while it is on, or has approved a plugin.
    var isShown: Bool {
        switch state {
        case .turnedOffInLoginItems, .carriedByAnother: true
        default: state.isOn || !approvals.isEmpty
        }
    }

    /// The port the bridge serves on, or would.
    var port: Int { reading?.port ?? BridgeProtocol.defaultPort }

    /// Whether this build carries the bridge, so it has a port and can be turned on.
    var isCarried: Bool { carrier != nil }

    /// Whether the person can turn the bridge on or off from its switch.
    var canSwitch: Bool {
        switch state {
        case .reading, .notCarried, .turnedOffInLoginItems, .carriedByAnother, .starting: false
        case .off, .running, .portInUse, .failed, .notRunning: !working
        }
    }

    /// Whether the person can change the port: not while other work on the bridge is under way.
    var canChangePort: Bool { isCarried && !working }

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
        guard let carrier else { return }
        let task = Task {
            if reading?.isRunning == true, askedMacOS || needsAreOff {
                askedMacOS = false
                _ = try? await carrier.ask(.refresh, waitingUpTo: .seconds(10))
            }
            await settle(carrier)
        }
        reread = task
        await task.value
        reread = nil
    }

    /// Updates the bridge as the app starts while it is on, so an update of the app updates the bridge.
    public func turnOnAtLaunch() async {
        await work { carrier throws(BridgeFailure) in
            if await carrier.service() == .on { try await carrier.turnOn(replacingAnother: false) }
        }
    }

    /// Stops what the app started for this run alone, as it quits.
    public func appEnded() {
        carrier?.appEnded()
    }

    private func settle(_ carrier: any BridgeCarrying) async {
        reads += 1
        let read = reads
        let service = await carrier.service()
        let reading = carrier.status()
        var approvals = self.approvals
        var failure: BridgeFailure?
        do {
            approvals = try carrier.approvals()
        } catch {
            failure = error
        }
        var answers: [BridgePlugin: ThisMacBridgeAnswer] = [:]
        if let port = Self.state(service: service, reading: reading, working: false).port {
            for plugin in approvals.keys.sorted(by: { $0.rawValue < $1.rawValue }) {
                answers[plugin] = await carrier.answer(plugin, port: port)
            }
        }
        guard read == reads else { return }
        self.service = service
        self.reading = reading
        self.approvals = approvals
        if let failure { problem = words(failure) }
        state = Self.state(service: service, reading: reading, working: working)
        self.answers = answers
    }

    /// How the bridge stands, from what was read of it.
    static func state(service: BridgeServiceState?, reading: BridgeReading?, working: Bool) -> ThisMacBridgeState {
        switch service {
        case nil: return .reading
        case .carriedByAnother: return .carriedByAnother
        case .turnedOffInLoginItems: return .turnedOffInLoginItems
        case .off: return working ? .starting : .off
        case .on:
            if working { return .starting }
            guard let reading, reading.isRunning else { return .notRunning }
            switch reading.server {
            case .starting: return .starting
            case .running(let port): return .running(port: port)
            case .portInUse(let port, let byBridge): return .portInUse(port: port, byBridge: byBridge)
            case .failed(let reason): return .failed(reason)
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
        await turnOn(replacingAnother: false)
    }

    /// Turns the bridge on; `replacingAnother` takes over from another app's bridge, which the person was asked about.
    func turnOn(replacingAnother: Bool) async {
        await work { carrier throws(BridgeFailure) in try await carrier.turnOn(replacingAnother: replacingAnother) }
    }

    public func restart() async {
        if state == .turnedOffInLoginItems {
            BridgeService.openLoginItemsSettings()
            return
        }
        await work { carrier throws(BridgeFailure) in
            do throws(BridgeFailure) {
                try await carrier.restart()
            } catch .notRunning {
                try await carrier.turnOn(replacingAnother: false)
            }
        }
    }

    func turnOff() async {
        await work { carrier throws(BridgeFailure) in try await carrier.turnOff() }
    }

    /// Turns the bridge off and removes its copy; its approvals stay, so it serves them again once turned on.
    func remove() async {
        await work { carrier throws(BridgeFailure) in
            removedPermissions = try await carrier.uninstall()
        }
    }

    /// Moves the bridge to `port`, then tells the open Marfa, through `control`, once the bridge has moved.
    ///
    /// - Parameter hostID: This Mac's connector host in the open Marfa, or `nil` when it has none here.
    func changePort(_ port: Int, telling control: (any MarfaControl)?, onHost hostID: String?) async {
        guard await work({ carrier throws(BridgeFailure) in try await carrier.setPort(port) }) else { return }
        await tellPort(port, to: control, onHost: hostID)
    }

    /// Tells the open Marfa the bridge's port again, for each approved plugin whose connector runs on `hostID`, this
    /// Mac's connector host; plugins on another Mac's host reach that Mac's bridge.
    ///
    /// `hostID` is `nil` while the host isn't linked to the open Marfa, so the Marfa it is linked to isn't told.
    func tellPort(_ port: Int, to control: (any MarfaControl)?, onHost hostID: String?) async {
        portNotTold = nil
        guard !approvedPlugins.isEmpty else { return }
        guard let control, let hostID else {
            portNotTold = port
            return
        }
        for plugin in approvedPlugins {
            do {
                guard try await control.connectorHost(ofPlugin: plugin.rawValue) == hostID else { continue }
                try await control.changeConnectorSettings(
                    [BridgePlugin.portSetting: .number(port)], ofPlugin: plugin.rawValue)
            } catch let error where !error.isNotFound {
                portNotTold = port
            } catch {}
        }
    }

    /// Does `act` unless other work on the bridge is under way, then reads the bridge again; answers whether `act`
    /// ran and succeeded.
    @discardableResult private func work(_ act: (any BridgeCarrying) async throws(BridgeFailure) -> Void) async -> Bool
    {
        guard let carrier, !working else { return false }
        working = true
        problem = nil
        state = Self.state(service: service, reading: reading, working: true)
        var succeeded = true
        do {
            try await act(carrier)
        } catch {
            problem = words(error)
            succeeded = false
        }
        working = false
        await settle(carrier)
        return succeeded
    }

    // MARK: Permissions

    /// Has the bridge ask macOS for `permission`, or open where the person gives it.
    func ask(for permission: BridgePermission) async {
        guard let carrier else { return }
        askedMacOS = true
        problem = nil
        do {
            if let message = try await carrier.ask(.permission(permission), waitingUpTo: .seconds(120)) {
                problem = message
            }
        } catch {
            problem = words(error)
        }
        await settle(carrier)
    }

    /// Opens System Settings where the person turns `permission` on.
    func openSettings(for permission: BridgePermission) {
        askedMacOS = true
        if let url = permission.settingsURL { NSWorkspace.shared.open(url) }
    }

    func revealInstalledCopy() {
        carrier?.revealInstalledCopy()
    }

    public func openApp(of plugin: String) {
        guard let app = BridgePlugin(rawValue: plugin)?.app,
            let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.bundleIdentifier(of: app))
        else { return }
        askedMacOS = true
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    public func acceptLibrarySize(of plugin: String) async {
        guard let carrier, BridgePlugin(rawValue: plugin)?.app == .music else { return }
        problem = nil
        do {
            try carrier.acceptLibrarySize()
        } catch {
            problem = words(error)
        }
        await settle(carrier)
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

    public func approve(_ plugin: String, storingWith store: @escaping @MainActor (String, Int) async -> String?) async
    {
        guard let carrier, let served = BridgePlugin(rawValue: plugin), approving[served] != .approving else { return }
        let port = port
        approving[served] = .approving
        problem = nil
        do {
            try await carrier.approve(served) { key in
                if let reason = await store(key, port) { throw NotStored(reason: reason) }
            }
            approving[served] = nil
            // Recorded now: a read that starts during the settle below makes the settle drop what it read.
            approvals[served] = .now
        } catch let refused as NotStored {
            approving[served] = .notStored(refused.reason)
        } catch {
            approving[served] = nil
            problem = words(BridgeFailure(error))
        }
        await settle(carrier)
    }

    /// Revokes `plugin` in the bridge, then has `clear` remove its key from the Marfa.
    ///
    /// The bridge revokes off the main actor: it waits there for an approve of the same plugin to end, and that
    /// approve's store runs on the main actor.
    public func revoke(_ plugin: String, clearingWith clear: @escaping @MainActor () async -> Bool) async {
        guard let carrier, let served = BridgePlugin(rawValue: plugin) else { return }
        problem = nil
        let revoked = await withCheckedContinuation { done in
            DispatchQueue.global().async {
                done.resume(returning: Result { () throws(BridgeFailure) in try carrier.revoke(served) })
            }
        }
        if case .failure(let failure) = revoked {
            problem = words(failure)
            return
        }
        approvals[served] = nil
        approving[served] = await clear() ? nil : .revokedKeyKept
        await settle(carrier)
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
            app: app.displayName, keySetting: BridgePlugin.keySetting, portSetting: BridgePlugin.portSetting,
            defaultPort: BridgeProtocol.defaultPort, readOnlySetting: served.readOnlySetting, readNeeds: readNeeds,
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

    /// The words for `failure`, or `nil` where the bridge's state already says it or the person stopped it.
    func words(_ failure: BridgeFailure) -> String? {
        switch failure {
        case .carriedByAnother, .turnedOffInLoginItems, .cancelled: nil
        case .signedWithoutTeam: Words.bridgeProblemUnsigned(appName)
        case .notAnApp: Words.bridgeProblemNotAnApp(appName)
        case .notRunning: Words.bridgeProblemNotRunning.string
        case .timedOut: Words.bridgeProblemTimedOut.string
        case .other(let detail): Words.bridgeProblem(detail)
        }
    }
}
