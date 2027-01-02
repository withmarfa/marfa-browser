import AppKit
import AppleBridgeControl
import BrowserCore
import BrowserDesign
import SwiftUI

/// One step of the walk-through.
enum WalkStep: Hashable, Sendable {
    case turnOn
    case permission(BridgePermission)
    /// Music signed in to an Apple Account.
    case signIn
    case approve
}

/// What the walk-through knows of the bridge, as it last reported.
struct WalkFacts: Equatable, Sendable {
    var state: ThisMacBridgeState
    var permissions: [BridgePermission: PermissionState] = [:]
    var signedIn: Bool?
    /// Whether the plugin is approved and its key stored, so it needs no approving.
    var approved = false
}

/// The walk-through's steps for one plugin, in order, and which one is the person's to take now.
struct BridgeWalk: Equatable, Sendable {
    let plugin: BridgePlugin
    let readOnly: Bool

    var steps: [WalkStep] {
        let app = plugin.app
        var read = app.readNeeds.map(WalkStep.permission)
        if app == .music { read.insert(.signIn, at: min(1, read.count)) }
        return [.turnOn] + read + (readOnly ? [] : app.changeNeeds.map(WalkStep.permission)) + [.approve]
    }

    /// Whether the step only lets changes through, so the person can skip it and still read.
    func canSkip(_ step: WalkStep) -> Bool {
        if case .permission(let permission) = step { plugin.app.changeNeeds.contains(permission) } else { false }
    }

    static func isDone(_ step: WalkStep, _ facts: WalkFacts) -> Bool {
        switch step {
        case .turnOn: facts.state.port != nil
        case .permission(let permission): facts.permissions[permission] == .granted
        case .signIn: facts.signedIn == true
        case .approve: facts.approved
        }
    }

    /// The step the person takes now, or `nil` once every step is done or skipped.
    func current(_ facts: WalkFacts, skipping skipped: Set<WalkStep>) -> WalkStep? {
        steps.first { !Self.isDone($0, facts) && !skipped.contains($0) }
    }

    /// Why `step` can't be taken as it stands, or `nil`. `asked` holds the steps the person acted on.
    func refusal(of step: WalkStep, _ facts: WalkFacts, asked: Set<WalkStep>, bridge: String, app: String) -> String? {
        switch step {
        case .turnOn:
            switch facts.state {
            case .portInUse(let port, let byBridge): Words.bridgePortInUse(port, byBridge: byBridge)
            case .failed: Words.bridgeFailed.string
            case .notRunning: Words.bridgeNotRunning.string
            case .turnedOffInLoginItems: Words.bridgeLoginItems.string
            case .anotherProgram: Words.bridgeAnother.string
            case .unrecognized: Words.bridgeUnrecognized(app)
            case .notInThisBuild: Words.bridgeNotInThisBuild.string
            case .reading, .off, .installing, .starting, .running: nil
            }
        case .permission(let permission):
            switch (facts.permissions[permission], permission) {
            case (.restricted, _): Words.walkRestricted.string
            case (.granted, _): nil
            case (_, .fullDiskAccess) where asked.contains(step): Words.walkFullDiskAccessStillOff(bridge)
            case (.denied, .remindersFullAccess): Words.walkRemindersOff.string
            case (.addOnly, .remindersFullAccess): Words.walkRemindersAddOnly.string
            case (.denied, .notesControl), (.denied, .musicControl): Words.walkAutomationOff.string
            case (.denied, .mediaLibrary): Words.walkMediaLibraryOff.string
            default: nil
            }
        case .signIn, .approve: nil
        }
    }
}

/// The sheet that walks the person through what the bridge needs for one plugin, in order, ending in approval.
struct BridgeWalkThrough: View {
    let bridge: AppleBridge
    let request: ThisMacBridgeWalkThrough
    @State private var skipped: Set<WalkStep> = []
    @State private var asked: Set<WalkStep> = []
    /// The step whose System Settings pane, prompt or app the person was sent to, until they come back.
    @State private var waitingOn: WalkStep?
    @State private var approvedHere = false

    private var plugin: BridgePlugin? { BridgePlugin(rawValue: request.plugin) }

    var body: some View {
        Group {
            if let plugin {
                sheet(BridgeWalk(plugin: plugin, readOnly: request.readOnly))
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task {
                await bridge.read()
                waitingOn = nil
            }
        }
        .presentationPreventsAppTermination(false)
    }

    private var facts: WalkFacts {
        var facts = bridge.walkFacts
        let approval = bridge.standing(of: request.plugin)?.approval
        facts.approved = approvedHere || (!request.needsApproval && approval.map(Self.isApproved) == true)
        return facts
    }

    private static func isApproved(_ approval: ThisMacBridgeApproval) -> Bool {
        if case .approved = approval { true } else { false }
    }

    private func sheet(_ walk: BridgeWalk) -> some View {
        let facts = facts
        let current = walk.current(facts, skipping: skipped)
        return SheetForm(
            Text(verbatim: title(current)), message: Text(verbatim: message(current, walk)),
            width: PartSize.wideDialog
        ) {
            Steps(
                walk.steps.enumerated().map { index, step in
                    item(index, step, walk: walk, facts: facts, isCurrent: step == current)
                })
            if current == .permission(.fullDiskAccess) {
                CommandButton(.plain, isSmall: true) {
                    bridge.revealInstalledCopy()
                } label: {
                    Text(verbatim: Words.actionShowBridgeInFinder.string)
                }
            }
        } foot: {
            foot(current, walk: walk, facts: facts)
        }
    }

    // MARK: Steps

    private func item(_ index: Int, _ step: WalkStep, walk: BridgeWalk, facts: WalkFacts, isCurrent: Bool)
        -> StepItem
    {
        let refusal = isCurrent ? refusal(of: step, walk: walk, facts: facts) : nil
        let state: StepState =
            if BridgeWalk.isDone(step, facts) {
                .done
            } else if isCurrent, waitingOn == step || isUnderWay(step, facts) {
                .underWay
            } else if refusal != nil {
                .stopped
            } else {
                .waiting
            }
        return StepItem(
            index, Text(verbatim: label(step)), state: state,
            detail: (refusal ?? detail(step)).map { Text(verbatim: $0) })
    }

    private func refusal(of step: WalkStep, walk: BridgeWalk, facts: WalkFacts) -> String? {
        guard step == .approve else {
            return walk.refusal(
                of: step, facts, asked: asked, bridge: bridge.displayName, app: bridge.appName)
                ?? (step == .turnOn ? bridge.problem : nil)
        }
        if case .notStored(let reason) = bridge.standing(of: request.plugin)?.approval {
            return Words.walkApproveNotStored(reason)
        }
        return request.cannotApprove?.isEmpty == false ? request.cannotApprove : nil
    }

    private func isUnderWay(_ step: WalkStep, _ facts: WalkFacts) -> Bool {
        switch step {
        case .turnOn: facts.state == .starting || facts.state == .installing
        case .approve: bridge.standing(of: request.plugin)?.approval == .approving
        case .permission, .signIn: false
        }
    }

    private func label(_ step: WalkStep) -> String {
        switch step {
        case .turnOn: Words.walkTurnOnStep.string
        case .permission(.fullDiskAccess): Words.permissionFullDiskAccess.string
        case .permission(.remindersFullAccess): Words.walkRemindersStep.string
        case .permission(.notesShortcut): Words.permissionNotesShortcut.string
        case .permission(.notesControl): Words.permissionNotesControl.string
        case .permission(.musicControl): Words.permissionMusicControl.string
        case .permission(.mediaLibrary): Words.walkMediaLibraryStep.string
        case .signIn: Words.walkSignInStep.string
        case .approve: Words.walkApproveTitle(request.title)
        }
    }

    private func detail(_ step: WalkStep) -> String? {
        switch step {
        case .turnOn: bridge.state == .installing ? Words.walkInstalling.string : nil
        case .approve: nil
        case .permission(.fullDiskAccess): Words.walkFullDiskAccessDetail(plugin?.app.displayName ?? "")
        case .permission(.remindersFullAccess): Words.permissionRemindersDetail.string
        case .permission(.notesShortcut): Words.walkShortcutDetail.string
        case .permission(.notesControl): Words.walkNotesControlDetail.string
        case .permission(.musicControl): Words.walkMusicControlDetail.string
        case .permission(.mediaLibrary): Words.walkMediaLibraryDetail.string
        case .signIn: Words.walkSignInDetail.string
        }
    }

    // MARK: Title and message

    private func title(_ step: WalkStep?) -> String {
        switch step {
        case nil: Words.walkReadyTitle(request.title)
        case .turnOn: Words.walkTurnOnTitle.string
        case .permission(.fullDiskAccess): Words.walkFullDiskAccessTitle.string
        case .permission(.remindersFullAccess): Words.walkRemindersTitle.string
        case .permission(.notesShortcut): Words.walkShortcutTitle.string
        case .permission(.notesControl): Words.walkNotesControlTitle.string
        case .permission(.musicControl): Words.walkMusicControlTitle.string
        case .permission(.mediaLibrary): Words.walkMediaLibraryTitle.string
        case .signIn: Words.walkSignInTitle.string
        case .approve: Words.walkApproveTitle(request.title)
        }
    }

    private func message(_ step: WalkStep?, _ walk: BridgeWalk) -> String {
        switch step {
        case nil: request.hasHost ? Words.walkReadyHosted.string : Words.walkReadyNoHost.string
        case .turnOn: Words.walkTurnOnMessage.string
        case .permission(.fullDiskAccess): Words.walkFullDiskAccessMessage(bridge.displayName)
        case .permission(.remindersFullAccess): Words.walkRemindersMessage.string
        case .permission(.notesShortcut): Words.walkShortcutMessage(BridgePermission.notesShortcutName)
        case .permission(.notesControl): Words.walkNotesControlMessage.string
        case .permission(.musicControl): Words.walkMusicControlMessage.string
        case .permission(.mediaLibrary): Words.walkMediaLibraryMessage.string
        case .signIn: Words.walkSignInMessage.string
        case .approve: Words.walkApproveMessage(request.title, app: walk.plugin.app.displayName)
        }
    }

    // MARK: Buttons

    @ViewBuilder private func foot(_ step: WalkStep?, walk: BridgeWalk, facts: WalkFacts) -> some View {
        if let step {
            if walk.canSkip(step) {
                CommandButton(.standard) {
                    skipped.insert(step)
                } label: {
                    Text(verbatim: Words.actionSkip.string)
                }
                .keyboardShortcut(.cancelAction)
            } else {
                CommandButton(.standard, action: request.close) { Text(verbatim: Words.actionLater.string) }
                    .keyboardShortcut(.cancelAction)
            }
            main(step, facts: facts)
        } else {
            CommandButton(BrowserDesign.Words.done, .main, action: request.close)
                .keyboardShortcut(.defaultAction)
        }
    }

    @ViewBuilder private func main(_ step: WalkStep, facts: WalkFacts) -> some View {
        let busy = waitingOn == step || isUnderWay(step, facts)
        switch step {
        case .turnOn:
            switch facts.state {
            case .off where bridge.needsHost:
                button(Words.actionShowThisMac.string, busy: false) { request.showThisMac() }
            case .off, .reading, .installing:
                button(Words.actionTurnOn.string, busy: busy) { await bridge.turnOn() }
            case .portInUse(_, byBridge: true):
                button(Words.actionShowThisMac.string, busy: false) { request.showThisMac() }
            case .portInUse(_, byBridge: false), .failed, .notRunning:
                button(Words.actionRestart.string, busy: busy) { await bridge.restart() }
            case .turnedOffInLoginItems:
                button(Words.actionOpenSystemSettings.string, busy: busy) {
                    waitingOn = step
                    BridgeService.openLoginItemsSettings()
                }
            case .starting, .running, .unrecognized, .anotherProgram, .notInThisBuild:
                EmptyView()
            }
        case .permission(let permission):
            permissionButton(permission, step: step, facts: facts, busy: busy)
        case .signIn:
            button(Words.actionOpenApp(BridgedApp.music.displayName), busy: busy) {
                waitingOn = step
                bridge.openApp(of: request.plugin)
            }
        case .approve:
            let notStored = if case .notStored = bridge.standing(of: request.plugin)?.approval { true } else { false }
            button(
                notStored ? Words.actionTryAgain.string : Words.actionApprove.string, busy: busy,
                isEnabled: request.cannotApprove == nil && facts.state.port != nil
            ) {
                await approve()
            }
        }
    }

    @ViewBuilder private func permissionButton(
        _ permission: BridgePermission, step: WalkStep, facts: WalkFacts, busy: Bool
    ) -> some View {
        let state = facts.permissions[permission]
        switch (state, permission) {
        case (.restricted, _):
            EmptyView()
        case (_, .fullDiskAccess):
            button(Words.actionOpenSystemSettings.string, busy: busy) {
                waitingOn = step
                asked.insert(step)
                await bridge.ask(for: permission)
            }
        case (_, .notesShortcut):
            button(Words.actionAddShortcut.string, busy: busy) {
                waitingOn = step
                asked.insert(step)
                await bridge.ask(for: permission)
            }
        case (.denied, _), (.addOnly, _):
            button(Words.actionOpenSystemSettings.string, busy: busy) {
                waitingOn = step
                bridge.openSettings(for: permission)
            }
        case (_, .notesControl), (_, .musicControl):
            button(Words.actionAllowControl.string, busy: busy) { await prompt(for: permission, step: step) }
        default:
            button(Words.actionAllowAccess.string, busy: busy) { await prompt(for: permission, step: step) }
        }
    }

    /// Has the bridge ask macOS, which answers in a prompt of its own.
    private func prompt(for permission: BridgePermission, step: WalkStep) async {
        waitingOn = step
        asked.insert(step)
        await bridge.ask(for: permission)
        waitingOn = nil
    }

    private func button(
        _ words: String, busy: Bool, isEnabled: Bool = true, act: @escaping @MainActor () async -> Void
    ) -> some View {
        CommandButton(.main) {
            Task { await act() }
        } label: {
            WaitingLabel(Text(verbatim: words), isWaiting: busy)
        }
        .keyboardShortcut(.defaultAction)
        .disabled(busy || !isEnabled)
    }

    private func approve() async {
        await request.approve()
        guard let approval = bridge.standing(of: request.plugin)?.approval, Self.isApproved(approval) else { return }
        approvedHere = true
    }
}
