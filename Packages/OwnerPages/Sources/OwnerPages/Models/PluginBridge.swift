import BrowserCore
import Foundation
import Marfa
import MarfaAPI

/// What a plugin's page knows of a plugin the Apple bridge on this Mac serves: how the bridge stands and what it knows
/// of the plugin, where the plugin runs, and what the Marfa holds of the settings the bridge fills.
///
/// It says what the plugin needs of the bridge next and what each row of the page's Apple Bridge section shows.
struct PluginBridge: Hashable, Sendable {
    /// Where the plugin runs, as far as the bridge on this Mac is concerned.
    enum Place: Hashable, Sendable {
        /// No host runs it yet.
        case noHost
        /// This Mac's host runs it, or the page can't yet tell whose host does.
        case thisMac
        /// The host named here, on another machine, runs it, so the bridge there answers it.
        case otherHost(String)
    }

    /// What a button of the section does.
    enum Action: Hashable, Sendable {
        case turnOn
        case restart
        case openLoginItems
        case setUp
        case approve
        case approveAgain
        case tryAgain
        case revoke
        case openApp
        case acceptNewSize
        case showThisMac
    }

    /// What the plugin needs of the bridge next, and the button that meets it.
    struct Need: Hashable, Sendable {
        let step: ThisMacNeed.Step
        let words: String
        var action: Action?
    }

    /// One row of the section.
    struct Row: Hashable, Sendable, Identifiable {
        enum Kind: Hashable, Sendable {
            case bridge
            case permissions
            case approval
            case answer
        }

        enum Tone: Hashable, Sendable {
            case quiet
            /// Orange words.
            case needsYou
            /// Orange words after an orange dot.
            case needsYouDot
            case working
        }

        let kind: Kind
        var line: String?
        var tone = Tone.quiet
        var action: Action?
        /// Whether the button may act; one that can't yet is dimmed, not hidden.
        var canAct = true
        /// The row's tip, such as the reason the bridge gives.
        var tip: String?
        /// Whether the button is the page's one blue button, the one that meets the next-step line.
        var isMain = false

        var id: Kind { kind }

        /// Whether the button may act while the page can't store or remove the plugin's key for the reason
        /// `cannotStore`: Revoke still can, since the bridge revokes first and says when the Marfa keeps the key.
        func canAct(cannotStore: String?) -> Bool {
            canAct && (action == .revoke || cannotStore == nil)
        }
    }

    let standing: ThisMacBridgeStanding
    let state: ThisMacBridgeState
    let place: Place
    /// Whether the Marfa holds the plugin's key, or `nil` while its settings aren't read.
    let keySet: Bool?
    /// Whether the plugin's own setting keeps it read only.
    let readOnly: Bool
    /// Why the page leaves this Mac's bridge alone for the plugin, or `nil` when it may act on it; empty while that
    /// isn't known yet.
    var cannotAct: String? = nil

    /// Why the page may not act on this Mac's bridge with this Mac's host as it stands, or `nil` when it may.
    ///
    /// The bridge holds one key for each plugin, and only the Marfa this Mac's host is linked to can use it, so while
    /// that is another Marfa, approving or revoking here would change that Marfa's key. A host not known yet, one not
    /// read or that can't be read, is empty.
    static func cannotAct(thisMac: ThisMacHostState) -> String? {
        switch thisMac {
        case .linkedToAnother(let address): Words.bridgeLinkedElsewhere(address)
        case .unknown: ""
        case .canInstall, .installing, .failed, .linked, .unavailable: nil
        }
    }

    /// Whether removing the plugin revokes it in this Mac's bridge: the page may act on the bridge, and the bridge is
    /// approving it or holds a key the Marfa also holds.
    var removalRevokes: Bool {
        cannotAct == nil && (standing.approval == .approving || (standing.holdsKey && keySet == true))
    }

    /// Where a plugin runs on the host with ID `host`, from how this Mac's host stands and the name of the plugin's.
    ///
    /// While this Mac's host or the plugin's host's name isn't known, it is taken to be this Mac's, so the page shows the
    /// whole section rather than a row it may take back.
    static func place(host: String?, thisMac: ThisMacHostState, hostName: String?) -> Place {
        guard let host else { return .noHost }
        if case .linked(let id) = thisMac, id == host { return .thisMac }
        guard thisMac != .unknown, let hostName else { return .thisMac }
        return .otherHost(hostName)
    }

    /// Whether the Marfa holds the secret `name`, or `nil` while `settings` aren't read.
    ///
    /// A secret the Marfa can't read is as good as none.
    static func keySet(in settings: ConnectorSettings?, _ name: String) -> Bool? {
        guard case .secret(let state)? = settings?.settings.first(where: { $0.name == name })?.state else { return nil }
        return state == .set
    }

    /// Whether the boolean setting `name` is on in `settings`.
    static func isOn(in settings: ConnectorSettings?, _ name: String?) -> Bool {
        guard let name,
            case .plain(let value, let defaultValue, let isSet)? = settings?.settings.first(where: {
                $0.name == name
            })?.state
        else { return false }
        return (isSet ? value : defaultValue)?.bool == true
    }

    // MARK: The next step

    /// What the plugin needs of the bridge next, or `nil` when the bridge needs nothing of the owner.
    ///
    /// On another machine's host, the bridge there answers the plugin, so only a key the Marfa lacks is named.
    var need: Need? {
        switch place {
        case .otherHost(let host):
            return keySet == false ? Need(step: .onThisMac, words: Words.nextBridgeApproveOn(host)) : nil
        case .noHost:
            if let cannotAct, !cannotAct.isEmpty { return Need(step: .onThisMac, words: cannotAct) }
            return Need(step: .whereItRuns, words: Words.nextBridgeRunHere.string)
        case .thisMac:
            break
        }
        switch state {
        case .reading, .installing, .starting, .running, .anotherProgram: break
        case .off: return Need(step: .onThisMac, words: Words.nextBridgeTurnOn.string, action: .turnOn)
        case .notInThisBuild: return Need(step: .onThisMac, words: Words.bridgeNotInThisBuild.string)
        case .unrecognized: return Need(step: .onThisMac, words: Words.bridgeUnrecognized.string)
        case .turnedOffInLoginItems:
            return Need(step: .onThisMac, words: Words.nextBridgeNotRunning.string, action: .openLoginItems)
        case .portInUse(_, byBridge: true):
            return Need(step: .onThisMac, words: Words.nextBridgeChoosePort.string, action: .showThisMac)
        case .portInUse(_, byBridge: false), .failed, .notRunning:
            return Need(step: .onThisMac, words: Words.nextBridgeNotRunning.string, action: .restart)
        }
        if let off = standing.readNeedOff {
            return Need(step: .onThisMac, words: Words.nextBridgeGive(off, app: standing.app), action: .setUp)
        }
        if needsApproval {
            if let cannotAct, !cannotAct.isEmpty { return Need(step: .onThisMac, words: cannotAct) }
            return Need(step: .onThisMac, words: Words.nextBridgeApprove.string, action: approvalRow.action)
        }
        if case .unavailable(let reason, let message)? = standing.answer, stopsReads(reason) {
            let row = answerRow(reason, message)
            return Need(step: .onThisMac, words: row.line ?? message, action: row.action)
        }
        return nil
    }

    /// Whether the plugin needs approving: this Mac's bridge hasn't approved it, or the Marfa holds no key from it.
    var needsApproval: Bool {
        guard case .approved = standing.approval else { return true }
        return keySet == false
    }

    /// Whether the bridge runs and the walk-through still has a step for the plugin: a permission it needs, or approving.
    var needsWalkThrough: Bool {
        state.port != nil
            && (standing.readNeedOff != nil || needsApproval || (!readOnly && !standing.changeNeedsOff.isEmpty))
    }

    /// Whether the bridge answering `reason` keeps the plugin from reading, rather than only its changes waiting or the
    /// app being busy.
    private func stopsReads(_ reason: ThisMacBridgeUnavailable) -> Bool {
        switch reason {
        case .busy, .appAccess, .shortcut: false
        case .appControl: standing.readNeeds.contains(.appControl)
        default: true
        }
    }

    // MARK: The rows

    /// The section's rows, in order, with the button that meets the next-step line blue.
    var rows: [Row] {
        var rows = [bridgeRow, permissionsRow, approvalRow]
        if state.port != nil, let answer = standing.answer { rows.append(answerRow(answer)) }
        if let action = need?.action, let main = rows.firstIndex(where: { $0.action == action && $0.canAct }) {
            rows[main].isMain = true
        }
        return rows
    }

    /// The bridge itself: how it stands, and the button that starts it again.
    var bridgeRow: Row {
        switch state {
        case .reading: Row(kind: .bridge)
        case .off: Row(kind: .bridge, line: Words.bridgeOff.string, tone: .needsYouDot, action: .turnOn)
        case .installing: Row(kind: .bridge, line: Words.bridgeInstalling.string, tone: .working)
        case .starting: Row(kind: .bridge, line: Words.bridgeStarting.string, tone: .working)
        case .running(let port): Row(kind: .bridge, line: Words.bridgeRunning(port))
        case .portInUse(let port, let byBridge):
            Row(
                kind: .bridge, line: Words.bridgePortInUse(port, byBridge: byBridge), tone: .needsYouDot,
                action: byBridge ? .showThisMac : .restart)
        case .failed(let reason):
            Row(kind: .bridge, line: Words.bridgeFailed.string, tone: .needsYouDot, action: .restart, tip: reason)
        case .notRunning:
            Row(kind: .bridge, line: Words.bridgeNotRunning.string, tone: .needsYouDot, action: .restart)
        case .turnedOffInLoginItems:
            Row(kind: .bridge, line: Words.bridgeLoginItems.string, tone: .needsYouDot, action: .openLoginItems)
        case .unrecognized: Row(kind: .bridge, line: Words.bridgeUnrecognized.string, tone: .needsYouDot)
        case .anotherProgram: Row(kind: .bridge, line: Words.bridgeAnother.string, tone: .needsYouDot)
        case .notInThisBuild: Row(kind: .bridge, line: Words.bridgeNotInThisBuild.string)
        }
    }

    /// The permissions the plugin's app needs, as the running bridge sees them.
    ///
    /// A plugin kept read only needs only those that read. One the bridge can't tell, such as control of an app that
    /// isn't open, is left out.
    var permissionsRow: Row {
        let app = standing.app
        let needed = readOnly ? standing.readNeeds : standing.readNeeds + standing.changeNeeds
        guard state.port != nil else {
            return Row(
                kind: .permissions, line: Words.bridgeOnceOn(Words.bridgeGrants(needed, app: app)), action: .setUp,
                canAct: false)
        }
        if let off = standing.readNeedOff {
            return Row(kind: .permissions, line: Words.bridgeGrantOff(off, app: app), tone: .needsYou, action: .setUp)
        }
        let changesOff = readOnly ? [] : standing.changeNeedsOff
        guard changesOff.isEmpty else {
            return Row(
                kind: .permissions, line: Words.bridgeChangesWait(changesOff, app: app), tone: .needsYou,
                action: .setUp)
        }
        let on = needed.filter { standing.grants[$0] == .on }
        guard !on.isEmpty else { return Row(kind: .permissions, line: Words.backupsWhereUnknown.string) }
        let line = Words.bridgeGrantsOn(on, app: app)
        return Row(
            kind: .permissions,
            line: readOnly && on == needed ? line + " " + Words.bridgeReadOnlyEnough.string : line)
    }

    /// Whether this Mac's bridge has approved the plugin and the Marfa holds its key, or why the page leaves the bridge
    /// alone.
    var approvalRow: Row {
        var row = standingRow
        guard let cannotAct else { return row }
        row.canAct = false
        if !cannotAct.isEmpty {
            row.line = cannotAct
            row.tone = .needsYou
            row.tip = nil
        }
        return row
    }

    private var standingRow: Row {
        let running = state.port != nil
        switch standing.approval {
        case .approving:
            return Row(kind: .approval, line: Words.bridgeApproving.string, tone: .working)
        case .approved(let date) where keySet != false:
            return Row(kind: .approval, line: Words.bridgeApproved(Words.when(date)), action: .revoke)
        case .approved:
            return Row(
                kind: .approval, line: Words.bridgeNoKey.string, tone: .needsYou, action: .approveAgain,
                canAct: running)
        case .notStored(let reason):
            return Row(
                kind: .approval, line: Words.bridgeNotStored.string, tone: .needsYou, action: .tryAgain,
                canAct: running, tip: reason)
        case .revokedKeyKept:
            return Row(
                kind: .approval, line: Words.bridgeKeyKept.string, tone: .needsYou, action: .approve, canAct: running)
        case .notApproved:
            let line = keySet == true ? Words.bridgeKeyElsewhere : Words.bridgeNotApproved
            return Row(kind: .approval, line: line.string, tone: .needsYou, action: .approve, canAct: running)
        }
    }

    /// What the bridge would answer the plugin now.
    func answerRow(_ answer: ThisMacBridgeAnswer) -> Row {
        switch answer {
        case .available where standing.changeNeeds.isEmpty || readOnly:
            Row(kind: .answer, line: Words.bridgeAvailable.string)
        case .available(changesWait: true):
            Row(kind: .answer, line: Words.bridgeAvailableReading.string, tone: .needsYou, action: .setUp)
        case .available:
            Row(kind: .answer, line: Words.bridgeAvailableAll.string)
        case .unavailable(let reason, let message):
            answerRow(reason, message)
        }
    }

    /// The bridge's answer for `reason` in the app's own words, since the bridge's `message` is written for its own
    /// menu; a reason this build doesn't know shows the message as it is.
    private func answerRow(_ reason: ThisMacBridgeUnavailable, _ message: String) -> Row {
        let app = standing.app
        let row = { (line: String, action: Action?) in
            Row(kind: .answer, line: line, tone: .needsYou, action: action)
        }
        return switch reason {
        case .fullDiskAccess: row(Words.bridgeReasonFullDiskAccess(app), .setUp)
        case .noData: row(Words.bridgeReasonNoData(app), .openApp)
        case .noAccount: row(Words.bridgeReasonNoAccount(app), .openApp)
        case .unknownShape: row(Words.bridgeReasonShape(app), nil)
        case .notSupported: row(Words.bridgeReasonNotSupported.string, nil)
        case .appAccess: row(Words.bridgeReasonAppAccess(app), .setUp)
        case .shortcut: row(Words.bridgeReasonShortcut(app), .setUp)
        case .appControl where standing.readNeeds.contains(.appControl): row(Words.bridgeReasonControl(app), .setUp)
        case .appControl: row(Words.bridgeReasonChangesControl(app), .setUp)
        case .signedOut: row(Words.bridgeReasonSignedOut(app), .openApp)
        case .libraryShrank: row(Words.bridgeReasonShrank(app), .acceptNewSize)
        case .busy: Row(kind: .answer, line: Words.bridgeReasonBusy(app))
        case .other: row(message, nil)
        }
    }
}
