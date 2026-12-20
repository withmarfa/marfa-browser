import Foundation
import Observation
import SwiftUI

/// The Apple bridge on this Mac: a program the app carries and installs, which answers the plugins it serves for
/// Apple's apps.
///
/// `Setup` carries the bridge and `OwnerPages` shows a plugin's page; neither may depend on the other, so a plugin's
/// page reaches the bridge through this. The page never names a plugin the bridge serves: ``standing(of:)`` says
/// which. An implementation is `Observable` and app-wide, so This Mac and every plugin page show the same bridge, and
/// work started on a page carries on when it closes.
@MainActor
public protocol ThisMacAppleBridge: AnyObject, Observable {
    /// How the bridge stands, as the last read found it.
    var state: ThisMacBridgeState { get }

    /// Why the last thing asked of the bridge failed, as one sentence, or `nil`.
    var problem: String? { get }

    /// What the bridge knows of the plugin named `plugin`, or `nil` when it doesn't serve it.
    func standing(of plugin: String) -> ThisMacBridgeStanding?

    /// Reads the bridge again. While a permission an approved plugin needs is off, or after the person was sent to
    /// System Settings, it first has the bridge check its permissions, so a grant made there shows at once.
    func read() async

    /// Turns the bridge on: it starts now and whenever the person logs in.
    func turnOn() async

    /// Starts the bridge again.
    func restart() async

    /// Approves `plugin`: the bridge makes a new key and gives it to `store` with its port, then puts it in force only
    /// once `store` answers `nil`.
    ///
    /// `store` answers why the Marfa didn't store the key otherwise; the key is then thrown away and the plugin's old
    /// key, if any, keeps working. The key is never kept by the app.
    func approve(
        _ plugin: String, storingWith store: @escaping @MainActor (_ key: String, _ port: Int) async -> String?)
        async

    /// Revokes `plugin` on this Mac's bridge first, then has `clear` remove its key from the Marfa, which answers
    /// whether it did.
    func revoke(_ plugin: String, clearingWith clear: @escaping @MainActor () async -> Bool) async

    /// Opens the app `plugin` reads, such as Reminders.
    func openApp(of plugin: String)

    /// Accepts the size of the library `plugin` reads after it shrank, so the bridge answers it again.
    func acceptLibrarySize(of plugin: String) async

    /// The sheet that walks the person through what the bridge needs for `request`'s plugin, ending in approval.
    func walkThrough(_ request: ThisMacBridgeWalkThrough) -> AnyView
}

/// How the Apple bridge on this Mac stands.
public enum ThisMacBridgeState: Hashable, Sendable {
    /// Not read yet.
    case reading
    /// This build doesn't run the bridge.
    case notCarried
    case off
    /// The person turned it off in System Settings, in Login Items.
    case turnedOffInLoginItems
    /// Another app's bridge runs on this Mac.
    case carriedByAnother
    /// Being turned on or started, or it has not reported yet.
    case starting
    case running(port: Int)
    /// Another program holds the port; `byBridge` when that program is another Apple bridge.
    case portInUse(port: Int, byBridge: Bool)
    /// It runs, but can't serve, for the bridge's reason.
    case failed(String)
    /// It is on, but isn't running.
    case notRunning

    /// Whether the bridge is set to run, whether or not it runs now.
    public var isOn: Bool {
        switch self {
        case .starting, .running, .portInUse, .failed, .notRunning: true
        default: false
        }
    }

    /// The port it serves on, while it runs.
    public var port: Int? {
        if case .running(let port) = self { port } else { nil }
    }
}

/// What the Apple bridge knows of one plugin it serves.
public struct ThisMacBridgeStanding: Hashable, Sendable {
    /// The app the plugin reads, by the name macOS shows, such as Reminders.
    public let app: String
    /// The plugin's secret setting that holds its key, which its page leaves out of Settings.
    public let keySetting: String
    /// The plugin's setting that holds the bridge's port, which its page leaves out of Settings.
    public let portSetting: String
    /// The port the plugin's connector uses while its port setting is empty.
    public let defaultPort: Int
    /// The plugin's own setting that keeps it read only, or `nil` when it only reads.
    public let readOnlySetting: String?
    /// What the bridge needs to read the app, in the order they are set up.
    public let readNeeds: [ThisMacBridgeGrant]
    /// What it needs, besides, for changes made in Marfa to reach the app.
    public let changeNeeds: [ThisMacBridgeGrant]
    /// How each need stands, as the running bridge reports it; empty while it doesn't run.
    public let grants: [ThisMacBridgeGrant: ThisMacGrantState]
    public let approval: ThisMacBridgeApproval
    /// Whether the bridge holds a key for the plugin, whatever ``approval`` shows, as while it is approved again.
    public let holdsKey: Bool
    /// What the bridge would answer the plugin now, or `nil` while it doesn't run or hasn't approved it.
    public let answer: ThisMacBridgeAnswer?

    public init(
        app: String, keySetting: String, portSetting: String, defaultPort: Int, readOnlySetting: String?,
        readNeeds: [ThisMacBridgeGrant], changeNeeds: [ThisMacBridgeGrant],
        grants: [ThisMacBridgeGrant: ThisMacGrantState], approval: ThisMacBridgeApproval, holdsKey: Bool,
        answer: ThisMacBridgeAnswer?
    ) {
        self.app = app
        self.keySetting = keySetting
        self.portSetting = portSetting
        self.defaultPort = defaultPort
        self.readOnlySetting = readOnlySetting
        self.readNeeds = readNeeds
        self.changeNeeds = changeNeeds
        self.grants = grants
        self.approval = approval
        self.holdsKey = holdsKey
        self.answer = answer
    }

    /// The settings the bridge fills, which a plugin's page leaves out of Settings.
    public var filledSettings: Set<String> { [keySetting, portSetting] }

    /// The first read need that is off, or `nil`.
    ///
    /// A need not known, as while the bridge doesn't run, isn't off.
    public var readNeedOff: ThisMacBridgeGrant? {
        readNeeds.first { grants[$0]?.isOff == true }
    }

    /// The change needs that are off.
    public var changeNeedsOff: [ThisMacBridgeGrant] {
        changeNeeds.filter { grants[$0]?.isOff == true }
    }
}

/// One thing the bridge needs of macOS or of the app it reads.
///
/// Its words name the app with ``ThisMacBridgeStanding/app``.
public enum ThisMacBridgeGrant: String, Hashable, Sendable, CaseIterable {
    case fullDiskAccess
    /// Access to the app's data through macOS, such as Reminders access.
    case appAccess
    /// The app's shortcut, which creates and edits its items.
    case shortcut
    /// Control of the app with Apple events.
    case appControl
    /// Access to the media library.
    case mediaLibrary
    /// The app signed in to an Apple Account.
    case signedIn
}

/// How one grant stands.
public enum ThisMacGrantState: Hashable, Sendable {
    case on
    case off
    /// Set to add only, short of full access.
    case addOnly
    /// The Mac's settings don't allow it.
    case restricted
    /// Not asked for yet.
    case notSetUp
    /// Not known, as while the app it controls isn't open.
    case unknown

    /// Whether it keeps the bridge from what the grant is for.
    public var isOff: Bool {
        switch self {
        case .on, .unknown: false
        case .off, .addOnly, .restricted, .notSetUp: true
        }
    }
}

/// Whether this Mac's bridge has approved a plugin.
public enum ThisMacBridgeApproval: Hashable, Sendable {
    case notApproved
    case approving
    case approved(Date)
    /// The last approval was thrown away because the Marfa didn't store the key, for this reason.
    case notStored(String)
    /// Revoked here, but the Marfa still holds the old key.
    case revokedKeyKept
}

/// What the bridge would answer a plugin now.
public enum ThisMacBridgeAnswer: Hashable, Sendable {
    /// It reads the app; `changesWait` while a change permission is off.
    case available(changesWait: Bool)
    /// It can't, for the reason given, with the bridge's own message.
    case unavailable(ThisMacBridgeUnavailable, message: String)
}

/// Why the bridge can't answer a plugin.
public enum ThisMacBridgeUnavailable: Hashable, Sendable {
    case fullDiskAccess
    /// The app has no data on this Mac yet.
    case noData
    case noAccount
    /// The app's data has a shape this bridge doesn't know.
    case unknownShape
    case notSupported
    case appAccess
    case shortcut
    case appControl
    case signedOut
    /// The app's library holds far fewer items than before.
    case libraryShrank
    /// The app was busy or starting; the next run may succeed.
    case busy
    /// A reason this build doesn't know.
    case other
}

/// What a plugin's page tells the walk-through.
public struct ThisMacBridgeWalkThrough {
    public let plugin: String
    /// The plugin's title, as the person sees it.
    public let title: String
    /// Whether the plugin is kept read only, so the walk-through leaves out the change permissions.
    public let readOnly: Bool
    /// Whether a host runs the plugin's connector.
    public let hasHost: Bool
    /// Whether the plugin still needs approving, as when the Marfa holds no key from this Mac's bridge.
    public let needsApproval: Bool
    /// Why the page can't approve the plugin now, empty while it can't yet tell, or `nil` when it can.
    public let cannotApprove: String?
    /// Approves the plugin through ``ThisMacAppleBridge/approve(_:storingWith:)``, with the page's store, and does
    /// what the page does after.
    public let approve: @MainActor () async -> Void
    /// Closes the sheet and shows This Mac, where the bridge's port is changed.
    public let showThisMac: @MainActor () -> Void
    /// Closes the sheet.
    public let close: @MainActor () -> Void

    public init(
        plugin: String, title: String, readOnly: Bool, hasHost: Bool, needsApproval: Bool, cannotApprove: String?,
        approve: @escaping @MainActor () async -> Void, showThisMac: @escaping @MainActor () -> Void,
        close: @escaping @MainActor () -> Void
    ) {
        self.plugin = plugin
        self.title = title
        self.readOnly = readOnly
        self.hasHost = hasHost
        self.needsApproval = needsApproval
        self.cannotApprove = cannotApprove
        self.approve = approve
        self.showThisMac = showThisMac
        self.close = close
    }
}
