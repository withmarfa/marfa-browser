import AppKit
import AppleBridgeControl
import BrowserCore
import BrowserDesign
import SwiftUI

/// This Mac's Apple Bridge section: the bridge and its switch, its port, the permissions its approved plugins need,
/// those plugins, and removing it.
///
/// It shows while the bridge is on or has approved a plugin.
struct BridgeSection: View {
    let bridge: AppleBridge
    let control: (any MarfaControl)?
    /// This Mac's connector host in the open Marfa, or `nil` when it has none linked here.
    let hostID: String?
    @Binding var question: ThisMacPage.Question?
    @State private var changingPort = false

    var body: some View {
        let approved = bridge.approvedPlugins
        SurfaceSection(
            Text(verbatim: Words.bridgeTitle.string),
            caption: Text(verbatim: approved.isEmpty ? Words.bridgeCaptionNone.string : Words.bridgeCaption.string)
        ) {
            bridgeRow
            if bridge.isCarried { portRow }
            ForEach(bridge.permissionsNeeded, id: \.self) { permission in
                PermissionRow(bridge: bridge, permission: permission)
            }
            ForEach(approved, id: \.self) { plugin in
                pluginRow(plugin)
            }
            SurfaceRow(Text(verbatim: Words.bridgeRemoveRow.string)) {
                CommandButton(command: .remove, isSmall: true) { question = .removeBridge }
                    .disabled(!bridge.state.isOn && bridge.state != .off)
            }
        }
        .sheet(isPresented: $changingPort) {
            PortSheet(port: bridge.port) { port in
                changingPort = false
                Task { await bridge.changePort(port, telling: control, onHost: hostID) }
            } cancel: {
                changingPort = false
            }
            .presentationPreventsAppTermination(false)
        }
    }

    // MARK: The bridge

    private var bridgeRow: some View {
        SurfaceRow(Text(verbatim: Words.bridgeName.string)) {
            RowTile(mark: "simple-icons:apple", fallback: .plugin)
        } detail: {
            VStack(alignment: .leading, spacing: Spacing.tight) {
                line
                if let problem = bridge.problem {
                    RowDetail(Text(verbatim: problem), tone: .needsYou)
                }
                if bridge.removedPermissions {
                    RowDetail(Text(verbatim: Words.bridgeRemoved(bridge.displayName)))
                }
            }
        } trailing: {
            HStack(spacing: Spacing.step8) {
                switch bridge.state {
                case .portInUse(_, byBridge: false), .failed, .notRunning:
                    CommandButton(.standard, isSmall: true) {
                        Task { await bridge.restart() }
                    } label: {
                        Text(verbatim: Words.actionRestart.string)
                    }
                case .turnedOffInLoginItems:
                    CommandButton(.standard, isSmall: true) {
                        BridgeService.openLoginItemsSettings()
                    } label: {
                        Text(verbatim: Words.actionOpenSystemSettings.string)
                    }
                case .carriedByAnother:
                    CommandButton(.standard, isSmall: true) {
                        question = .replaceBridge
                    } label: {
                        Text(verbatim: Words.actionReplace.string)
                    }
                default:
                    EmptyView()
                }
                Toggle(
                    Words.bridgeName.string,
                    isOn: Binding(get: { bridge.state.isOn }, set: switched)
                )
                .labelsHidden()
                .toggleStyle(.switch)
                .disabled(!bridge.canSwitch)
            }
        }
    }

    @ViewBuilder private var line: some View {
        switch bridge.state {
        case .reading:
            EmptyView()
        case .running(let port):
            RowDetail(Text(verbatim: Words.bridgeRunning(port)))
        case .starting:
            RowStatus(Text(verbatim: Words.workStarting.string), tone: .working)
        case .off:
            RowDetail(Text(verbatim: Words.bridgeOff.string))
        case .notCarried:
            RowDetail(Text(verbatim: Words.bridgeNotCarried.string))
        case .portInUse(let port, let byBridge):
            RowStatus(Text(verbatim: Words.bridgePortInUse(port, byBridge: byBridge)), tone: .needsYou, says: true)
        case .failed(let reason):
            RowStatus(Text(verbatim: Words.bridgeFailed.string), tone: .needsYou, says: true)
                .help(Text(verbatim: reason))
        case .notRunning:
            RowStatus(Text(verbatim: Words.bridgeNotRunning.string), tone: .needsYou, says: true)
        case .turnedOffInLoginItems:
            RowStatus(Text(verbatim: Words.bridgeLoginItems.string), tone: .needsYou, says: true)
        case .carriedByAnother:
            RowStatus(Text(verbatim: Words.bridgeAnother.string), tone: .needsYou, says: true)
        }
    }

    private func switched(_ on: Bool) {
        if on {
            Task { await bridge.turnOn() }
        } else if bridge.approvedPlugins.isEmpty {
            Task { await bridge.turnOff() }
        } else {
            question = .turnOffBridge(bridge.approvedPlugins.count)
        }
    }

    // MARK: The port

    private var portRow: some View {
        let inUse = if case .portInUse = bridge.state { true } else { false }
        return SurfaceRow(Text(verbatim: Words.bridgePort.string)) {
            if let port = bridge.portNotTold {
                let words = hostID == nil ? Words.bridgePortNotToldElsewhere(port) : Words.bridgePortNotTold(port)
                RowStatus(Text(verbatim: words), tone: .needsYou, says: true)
            } else {
                RowDetail(Text(verbatim: Words.bridgePortDetail.string))
            }
        } trailing: {
            HStack(spacing: Spacing.step8) {
                RowDetail(Text(verbatim: String(bridge.port)))
                if let port = bridge.portNotTold, hostID != nil {
                    CommandButton(.standard, isSmall: true) {
                        Task { await bridge.tellPort(port, to: control, onHost: hostID) }
                    } label: {
                        Text(verbatim: Words.actionTryAgain.string)
                    }
                }
                CommandButton(inUse ? .main : .standard, isSmall: true) {
                    changingPort = true
                } label: {
                    Text(verbatim: Words.actionChange.string)
                }
                .disabled(!bridge.canChangePort)
            }
        }
    }

    // MARK: Approved plugins

    private func pluginRow(_ plugin: BridgePlugin) -> some View {
        let app = plugin.app.displayName
        let line: String =
            switch bridge.answer(of: plugin) {
            case .available: Words.bridgePluginAvailable(app)
            case .unavailable: Words.bridgePluginUnavailable(app)
            case nil:
                Words.bridgePluginApproved(
                    (bridge.approvedAt(plugin) ?? .now).formatted(date: .abbreviated, time: .omitted))
            }
        return SurfaceRow(Text(verbatim: Words.bridgePluginTitle(app))) {
            RowTile(.plugin)
        } detail: {
            RowDetail(Text(verbatim: line))
        } trailing: {
            CommandButton(.standard, role: .destructive, isSmall: true) {
                question = .revokeBridge(plugin)
            } label: {
                Text(verbatim: Words.actionRevoke.string)
            }
            .disabled(!bridge.canRevoke(plugin))
        }
    }
}

/// One permission the approved plugins need: what it does, how it stands, and how to give it.
private struct PermissionRow: View {
    let bridge: AppleBridge
    let permission: BridgePermission

    var body: some View {
        SurfaceRow(Text(verbatim: name), detail: Text(verbatim: detail)) {
            HStack(spacing: Spacing.step8) {
                if let state = bridge.grantState(of: permission) {
                    status(state)
                    button(state)
                }
            }
        }
    }

    private var name: String {
        switch permission {
        case .fullDiskAccess: Words.permissionFullDiskAccess.string
        case .remindersFullAccess: Words.permissionReminders.string
        case .notesShortcut: Words.permissionNotesShortcut.string
        case .notesControl: Words.permissionNotesControl.string
        case .musicControl: Words.permissionMusicControl.string
        case .mediaLibrary: Words.permissionMediaLibrary.string
        }
    }

    private var detail: String {
        switch permission {
        case .fullDiskAccess:
            Words.permissionFullDiskAccessDetail(
                bridge.approvedPlugins.map(\.app).filter { $0.readNeeds.contains(.fullDiskAccess) }
                    .map(\.displayName).formatted(.list(type: .and)))
        case .remindersFullAccess: Words.permissionRemindersDetail.string
        case .notesShortcut: Words.permissionNotesShortcutDetail.string
        case .notesControl: Words.permissionNotesControlDetail.string
        case .musicControl: Words.permissionMusicControlDetail.string
        case .mediaLibrary: Words.permissionMediaLibraryDetail.string
        }
    }

    /// How the permission stands; macOS says how control of an app stands only while that app is open.
    @ViewBuilder private func status(_ state: ThisMacGrantState) -> some View {
        let words: String? =
            switch (state, permission) {
            case (.unknown, .notesControl), (.unknown, .musicControl): Words.permissionOpenToCheck(controlledApp)
            case (.unknown, _): nil
            case (.on, .notesShortcut): Words.permissionAdded.string
            case (_, .notesShortcut): Words.permissionNotAdded.string
            case (.on, _): Words.permissionOn.string
            case (.off, _): Words.permissionOff.string
            case (.notSetUp, .fullDiskAccess): Words.permissionOff.string
            case (.notSetUp, _): Words.permissionNotSetUp.string
            case (.addOnly, _): Words.permissionAddOnly.string
            case (.restricted, _): Words.permissionRestricted.string
            }
        if let words {
            RowStatus(Text(verbatim: words), tone: state.isOff && state != .restricted ? .needsYou : .quiet)
        }
    }

    @ViewBuilder private func button(_ state: ThisMacGrantState) -> some View {
        switch (state, permission) {
        case (.on, _), (.restricted, _), (.unknown, _):
            EmptyView()
        case (_, .fullDiskAccess):
            command(Words.actionOpenSystemSettings) { await bridge.ask(for: permission) }
        case (_, .notesShortcut):
            command(Words.actionAddShortcut) { await bridge.ask(for: permission) }
        case (.notSetUp, .notesControl), (.notSetUp, .musicControl):
            command(Words.actionAllowControl) { await bridge.ask(for: permission) }
        case (.notSetUp, _):
            command(Words.actionAllowAccess) { await bridge.ask(for: permission) }
        case (.off, _), (.addOnly, _):
            command(Words.actionOpenSystemSettings) { bridge.openSettings(for: permission) }
        }
    }

    private func command(_ words: Words, _ act: @escaping @MainActor () async -> Void) -> some View {
        CommandButton(.standard, isSmall: true) {
            Task { await act() }
        } label: {
            Text(verbatim: words.string)
        }
    }

    /// The app a control permission controls, which must be open to say how it stands.
    private var controlledApp: String {
        (permission == .musicControl ? BridgedApp.music : .notes).displayName
    }
}

/// The sheet that changes the bridge's port.
private struct PortSheet: View {
    let change: @MainActor (Int) -> Void
    let cancel: @MainActor () -> Void
    @State private var text: String

    init(port: Int, change: @escaping @MainActor (Int) -> Void, cancel: @escaping @MainActor () -> Void) {
        self.change = change
        self.cancel = cancel
        _text = State(initialValue: String(port))
    }

    /// The port typed, while it is one the bridge can use.
    private var port: Int? {
        Int(text.trimmingCharacters(in: .whitespaces)).flatMap { BridgeSettings.portRange.contains($0) ? $0 : nil }
    }

    var body: some View {
        SheetForm(
            Text(verbatim: Words.portSheetTitle.string), message: Text(verbatim: Words.portSheetMessage.string)
        ) {
            BoxedTextField(Text(verbatim: Words.bridgePort.string), text: $text)
                .onSubmit(submit)
            if port == nil {
                RowDetail(Text(verbatim: Words.portSheetRefusal.string), tone: .needsYou)
            }
        } foot: {
            CommandButton(BrowserDesign.Words.cancel, action: cancel)
                .keyboardShortcut(.cancelAction)
            CommandButton(.main, action: submit) { Text(verbatim: Words.actionChange.string) }
                .keyboardShortcut(.defaultAction)
                .disabled(port == nil)
        }
    }

    private func submit() {
        if let port { change(port) }
    }
}
