import BrowserCore
import Foundation
import Observation
import SwiftUI

/// The Apple bridge on this Mac as a test sets it: how it stands, what it knows of each plugin it serves, and what was
/// asked of it.
@MainActor @Observable
final class FakeBridge: ThisMacAppleBridge {
    var state: ThisMacBridgeState
    var problem: String?
    var standings: [String: ThisMacBridgeStanding]
    private(set) var revoked: [String] = []

    init(_ state: ThisMacBridgeState = .notCarried, standings: [String: ThisMacBridgeStanding] = [:]) {
        self.state = state
        self.standings = standings
    }

    func standing(of plugin: String) -> ThisMacBridgeStanding? { standings[plugin] }

    func read() async {}

    func turnOn() async { state = .running(port: 47219) }

    func restart() async {}

    func approve(_ plugin: String, storingWith store: @escaping @MainActor (String, Int) async -> String?) async {
        guard let port = state.port, let standing = standings[plugin] else { return }
        let refusal = await store("made-by-the-bridge", port)
        standings[plugin] = standing.with(approval: refusal.map { .notStored($0) } ?? .approved(.now))
    }

    func revoke(_ plugin: String, clearingWith clear: @escaping @MainActor () async -> Bool) async {
        revoked.append(plugin)
        guard let standing = standings[plugin] else { return }
        standings[plugin] = standing.with(approval: await clear() ? .notApproved : .revokedKeyKept)
    }

    func openApp(of plugin: String) {}

    func acceptLibrarySize(of plugin: String) async {}

    func walkThrough(_ request: ThisMacBridgeWalkThrough) -> AnyView { AnyView(EmptyView()) }
}

extension ThisMacBridgeStanding {
    /// Apple Reminders as the bridge serves it, with every permission on and the answer it would give while running.
    ///
    /// The bridge holds a key while the approval is one it made, unless `holdsKey` says otherwise.
    static func reminders(
        approval: ThisMacBridgeApproval = .notApproved,
        grants: [ThisMacBridgeGrant: ThisMacGrantState] = [.fullDiskAccess: .on, .appAccess: .on],
        holdsKey: Bool? = nil,
        answer: ThisMacBridgeAnswer? = .available(changesWait: false)
    ) -> Self {
        ThisMacBridgeStanding(
            app: "Reminders", keySetting: "apple_bridge_key", portSetting: "apple_bridge_port", defaultPort: 47219,
            readOnlySetting: "apple_reminders_read_only", readNeeds: [.fullDiskAccess], changeNeeds: [.appAccess],
            grants: grants, approval: approval, holdsKey: holdsKey ?? Self.holdsKey(approval), answer: answer)
    }

    func with(approval: ThisMacBridgeApproval, holdsKey: Bool? = nil) -> Self {
        ThisMacBridgeStanding(
            app: app, keySetting: keySetting, portSetting: portSetting, defaultPort: defaultPort,
            readOnlySetting: readOnlySetting, readNeeds: readNeeds, changeNeeds: changeNeeds, grants: grants,
            approval: approval, holdsKey: holdsKey ?? Self.holdsKey(approval), answer: answer)
    }

    private static func holdsKey(_ approval: ThisMacBridgeApproval) -> Bool {
        if case .approved = approval { true } else { false }
    }
}
