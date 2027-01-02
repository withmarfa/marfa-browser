import BrowserCore
import Foundation

/// The words of a plugin's Apple Bridge section that hold a name, a port or a time.
///
/// `app` is the app the bridge reads for the plugin, as the bridge names it, so the page never names an Apple plugin.
extension Words {
    /// The catalog keys of the words below.
    static let bridgeFormattedKeys: Set<String> = [
        "plugin.bridge.running", "plugin.bridge.portInUse", "plugin.bridge.portInUseByBridge",
        "plugin.bridge.otherHost", "plugin.bridge.runsOnOther", "plugin.bridge.approved", "plugin.bridge.revokeTitle",
        "plugin.bridge.appRow", "action.openApp", "plugin.bridge.grant.appAccess", "plugin.bridge.grant.shortcut",
        "plugin.bridge.grant.appControl", "plugin.bridge.grant.mediaLibrary", "plugin.bridge.grant.signedIn",
        "plugin.bridge.onceOn", "plugin.bridge.isOn", "plugin.bridge.areOn", "plugin.bridge.isOff",
        "plugin.bridge.signedOut", "plugin.bridge.changeWaits", "plugin.bridge.changesWait",
        "plugin.next.bridgeApproveOn", "plugin.next.bridgeSignIn", "plugin.next.bridgeControl",
        "plugin.next.bridgeLibrary", "plugin.next.bridgeSetUp", "plugin.bridge.reason.fullDiskAccess",
        "plugin.bridge.reason.noData", "plugin.bridge.reason.noAccount", "plugin.bridge.reason.shape",
        "plugin.bridge.reason.appAccess", "plugin.bridge.reason.shortcut", "plugin.bridge.reason.changesControl",
        "plugin.bridge.reason.control", "plugin.bridge.reason.signedOut", "plugin.bridge.reason.shrank",
        "plugin.bridge.reason.busy", "plugin.bridge.linkedElsewhere", "plugin.bridge.moveTo",
    ]

    private static func words(_ key: StaticString, _ value: String.LocalizationValue) -> String {
        String(localized: LocalizedStringResource(key, defaultValue: value, bundle: bundle))
    }

    /// `text` with its first letter a capital, for a list that starts a sentence.
    private static func sentence(_ text: String) -> String { text.prefix(1).uppercased() + text.dropFirst() }

    // MARK: The bridge

    /// "Running on port 47219.", with the port written without a separator.
    static func bridgeRunning(_ port: Int) -> String {
        let port = String(port)
        return words("plugin.bridge.running", "Running on port \(port).")
    }

    /// That another program, or another Apple bridge, holds the bridge's port.
    static func bridgePortInUse(_ port: Int, byBridge: Bool) -> String {
        let port = String(port)
        return byBridge
            ? words("plugin.bridge.portInUseByBridge", "Port \(port) is in use by another Apple bridge.")
            : words("plugin.bridge.portInUse", "Port \(port) is in use by another program.")
    }

    /// The one row for a plugin that `host`, on another machine, runs.
    static func bridgeOtherHost(_ host: String) -> String {
        words(
            "plugin.bridge.otherHost",
            "\(host) runs this plugin, so the Apple bridge on \(host) answers it. Set it up on that Mac.")
    }

    /// Why the page leaves this Mac's bridge alone: this Mac's host is linked to the Marfa at `address`, whose
    /// plugins the bridge's approvals are.
    static func bridgeLinkedElsewhere(_ address: String) -> String {
        words(
            "plugin.bridge.linkedElsewhere",
            "The connector host on this Mac is linked to \(address), so the Apple bridge here serves that Marfa.")
    }

    /// What moving a plugin onto `host`, on another machine, asks of the Apple bridge there.
    static func moveBridgeTo(_ host: String) -> String {
        words("plugin.bridge.moveTo", "Once it moves, approve it for the Apple bridge on \(host).")
    }

    /// The Runs on row's line for a plugin the bridge serves that `host`, on another machine, runs.
    static func bridgeRunsOnOther(_ host: String) -> String {
        words("plugin.bridge.runsOnOther", "It uses the Apple bridge on \(host).")
    }

    /// The approval line, with when the plugin was approved.
    static func bridgeApproved(_ when: String) -> String {
        words("plugin.bridge.approved", "Approved \(when).")
    }

    /// "Revoke Apple Reminders?", with the plugin's title.
    static func bridgeRevokeTitle(_ plugin: String) -> String {
        words("plugin.bridge.revokeTitle", "Revoke \(plugin)?")
    }

    /// "Reminders on this Mac": the row of what the bridge would answer.
    static func bridgeAppRow(_ app: String) -> String {
        words("plugin.bridge.appRow", "\(app) on this Mac")
    }

    static func actionOpenApp(_ app: String) -> String {
        words("action.openApp", "Open \(app)")
    }

    // MARK: Permissions

    /// The name of `grant` inside a sentence, such as "control of Notes".
    static func bridgeGrant(_ grant: ThisMacBridgeGrant, app: String) -> String {
        switch grant {
        case .fullDiskAccess: bridgeFullDiskAccess.string
        case .appAccess: words("plugin.bridge.grant.appAccess", "\(app) access")
        case .shortcut: words("plugin.bridge.grant.shortcut", "the \(app) shortcut")
        case .appControl: words("plugin.bridge.grant.appControl", "control of \(app)")
        case .mediaLibrary: words("plugin.bridge.grant.mediaLibrary", "\(app) library access")
        case .signedIn: words("plugin.bridge.grant.signedIn", "\(app) signed in")
        }
    }

    /// "Full Disk Access and Reminders access".
    static func bridgeGrants(_ grants: [ThisMacBridgeGrant], app: String) -> String {
        grants.map { bridgeGrant($0, app: app) }.formatted(.list(type: .and))
    }

    /// The permissions line while the bridge is off, naming the permissions in `list`.
    static func bridgeOnceOn(_ list: String) -> String {
        let list = sentence(list)
        return words("plugin.bridge.onceOn", "\(list), once the bridge is on.")
    }

    /// The permissions line when every one in `grants` is on.
    static func bridgeGrantsOn(_ grants: [ThisMacBridgeGrant], app: String) -> String {
        let list = sentence(bridgeGrants(grants, app: app))
        return grants.count == 1
            ? words("plugin.bridge.isOn", "\(list) is on.") : words("plugin.bridge.areOn", "\(list) are on.")
    }

    /// The permissions line when `grant`, which reading needs, is off.
    static func bridgeGrantOff(_ grant: ThisMacBridgeGrant, app: String) -> String {
        guard grant != .signedIn else { return words("plugin.bridge.signedOut", "\(app) isn’t signed in.") }
        let name = sentence(bridgeGrant(grant, app: app))
        return words("plugin.bridge.isOff", "\(name) is off.")
    }

    /// The permissions line when the change permissions in `grants` are off, so changes wait.
    static func bridgeChangesWait(_ grants: [ThisMacBridgeGrant], app: String) -> String {
        let list = sentence(bridgeGrants(grants, app: app))
        return grants.count == 1
            ? words("plugin.bridge.changeWaits", "\(list) isn’t set up, so changes made in Marfa wait.")
            : words("plugin.bridge.changesWait", "\(list) aren’t set up, so changes made in Marfa wait.")
    }

    // MARK: The next step

    /// The next step when the Marfa holds no key from the bridge on another machine's `host`.
    static func nextBridgeApproveOn(_ host: String) -> String {
        words("plugin.next.bridgeApproveOn", "Approve this plugin for the Apple bridge on \(host).")
    }

    /// The next step for a permission the bridge needs to read the app.
    static func nextBridgeGive(_ grant: ThisMacBridgeGrant, app: String) -> String {
        switch grant {
        case .fullDiskAccess: nextBridgeFullDiskAccess.string
        case .signedIn: words("plugin.next.bridgeSignIn", "Sign in to \(app) with your Apple Account.")
        case .appControl: words("plugin.next.bridgeControl", "Let the Apple bridge control \(app).")
        case .mediaLibrary: words("plugin.next.bridgeLibrary", "Let the Apple bridge read your \(app) library.")
        case .appAccess, .shortcut:
            nextBridgeSetUp(bridgeGrant(grant, app: app))
        }
    }

    private static func nextBridgeSetUp(_ grant: String) -> String {
        words("plugin.next.bridgeSetUp", "Set up \(grant) for the Apple bridge.")
    }

    // MARK: What the bridge answers

    static func bridgeReasonFullDiskAccess(_ app: String) -> String {
        words("plugin.bridge.reason.fullDiskAccess", "The bridge can’t read \(app). It needs Full Disk Access.")
    }

    static func bridgeReasonNoData(_ app: String) -> String {
        words("plugin.bridge.reason.noData", "\(app) has no data on this Mac yet. Open \(app) once.")
    }

    static func bridgeReasonNoAccount(_ app: String) -> String {
        words("plugin.bridge.reason.noAccount", "\(app) has no account on this Mac. Add one in \(app).")
    }

    static func bridgeReasonShape(_ app: String) -> String {
        words(
            "plugin.bridge.reason.shape",
            "\(app)’s data has a shape this bridge doesn’t know, as after a macOS update. The connector host installs a newer bridge once there is one."
        )
    }

    static func bridgeReasonAppAccess(_ app: String) -> String {
        words("plugin.bridge.reason.appAccess", "Reads work. Changes made in Marfa wait for \(app) access.")
    }

    static func bridgeReasonShortcut(_ app: String) -> String {
        words("plugin.bridge.reason.shortcut", "Reads work. New notes and edits wait for the \(app) shortcut.")
    }

    static func bridgeReasonChangesControl(_ app: String) -> String {
        words(
            "plugin.bridge.reason.changesControl", "Reads work. Moves, deletes and restores wait for control of \(app)."
        )
    }

    static func bridgeReasonControl(_ app: String) -> String {
        words("plugin.bridge.reason.control", "The bridge can’t control \(app) yet.")
    }

    static func bridgeReasonSignedOut(_ app: String) -> String {
        words("plugin.bridge.reason.signedOut", "\(app) isn’t signed in to an Apple Account.")
    }

    static func bridgeReasonShrank(_ app: String) -> String {
        words(
            "plugin.bridge.reason.shrank",
            """
            \(app) holds far fewer songs than before, as when it’s signed out of iCloud Music Library. If you removed \
            them on purpose, accept the new size.
            """)
    }

    static func bridgeReasonBusy(_ app: String) -> String {
        words("plugin.bridge.reason.busy", "\(app) was busy or starting. The next run may succeed.")
    }
}
