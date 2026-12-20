import BrowserCore
import BrowserDesign
import Marfa
import MarfaAPI
import SwiftUI

/// A plugin's Apple Bridge section, for a plugin the Apple bridge serves.
///
/// It shows this Mac's bridge, the permissions the plugin's app needs, its approval and what the bridge would answer it
/// now. On another machine's host, one row says the bridge there answers it.
struct AppleBridgeSection: View {
    let surface: OwnerSurface
    let plugin: Plugin
    let connector: ConnectorModel
    let facts: PluginBridge
    @State private var walking = false
    @State private var revoking = false

    private var bridge: any ThisMacAppleBridge { surface.bridge }

    var body: some View {
        if case .otherHost(let host) = facts.place {
            SurfaceSection(Text(Words.bridgeHeading.string)) {
                SurfaceRow(Text(Words.bridgeName.string), detail: Text(verbatim: Words.bridgeOtherHost(host))) {
                    RowTile(mark: Self.mark, fallback: .plugin)
                } trailing: {
                    EmptyView()
                }
            }
        } else {
            SurfaceSection(
                Text(Words.bridgeHeading.string), caption: Text(Words.bridgeCaption.string),
                action: Text(Words.actionShowThisMac.string),
                onAction: showThisMac
            ) {
                ForEach(facts.rows) { row in
                    self.row(row)
                }
            }
            .sheet(isPresented: $walking) {
                bridge.walkThrough(walkThrough)
                    .presentationPreventsAppTermination(false)
            }
            .alert(Text(verbatim: Words.bridgeRevokeTitle(plugin.title)), isPresented: $revoking) {
                Button(role: .cancel) {
                } label: {
                    Text(BrowserDesign.Words.cancel)
                }
                .keyboardShortcut(.defaultAction)
                Button(role: .destructive) {
                    Task { await bridge.revoke(plugin.name, clearingWith: clearKey) }
                } label: {
                    Text(Words.actionRevoke.string)
                }
            } message: {
                Text(Words.bridgeRevokeMessage.string)
            }
            .dialogPreventsAppTermination(false)
        }
    }

    /// The Apple mark the plugins the bridge serves carry, drawn for the bridge's own row.
    private static let mark = "simple-icons:apple"

    // MARK: Rows

    private func row(_ row: PluginBridge.Row) -> some View {
        SurfaceRow(Text(verbatim: name(of: row.kind))) {
            if row.kind == .bridge { RowTile(mark: Self.mark, fallback: .plugin) }
        } detail: {
            VStack(alignment: .leading, spacing: Spacing.tight) {
                if let line = row.line { self.line(line, row.tone) }
                if row.kind == .bridge, let problem = bridge.problem {
                    RowDetail(Text(verbatim: problem), tone: .needsYou)
                }
            }
            .help(Text(verbatim: row.tip ?? ""))
        } trailing: {
            if let action = row.action { button(action, in: row) }
        }
    }

    private func name(of kind: PluginBridge.Row.Kind) -> String {
        switch kind {
        case .bridge: Words.bridgeName.string
        case .permissions: Words.bridgePermissions.string
        case .approval: Words.bridgeApproval.string
        case .answer: Words.bridgeAppRow(facts.standing.app)
        }
    }

    @ViewBuilder private func line(_ words: String, _ tone: PluginBridge.Row.Tone) -> some View {
        switch tone {
        case .quiet: RowDetail(Text(verbatim: words))
        case .needsYou: RowDetail(Text(verbatim: words), tone: .needsYou)
        case .needsYouDot: RowStatus(Text(verbatim: words), tone: .needsYou, says: true)
        case .working: RowStatus(Text(verbatim: words), tone: .working)
        }
    }

    // MARK: Buttons

    @ViewBuilder private func button(_ action: PluginBridge.Action, in row: PluginBridge.Row) -> some View {
        let kind: CommandKind = row.isMain ? .main : .standard
        switch action {
        case .approve, .approveAgain, .tryAgain, .revoke:
            CommandButton(kind, role: action == .revoke ? .destructive : nil, isSmall: true) {
                if action == .revoke { revoking = true } else { Task { await approve() } }
            } label: {
                Text(verbatim: words(of: action))
            }
            .disabled(!row.canAct(cannotStore: cannotStore))
            .help(Text(verbatim: action == .revoke ? "" : cannotStore ?? ""))
        default:
            CommandButton(kind, isSmall: true) {
                act(action)
            } label: {
                Text(verbatim: words(of: action))
            }
            .disabled(!row.canAct)
        }
    }

    private func words(of action: PluginBridge.Action) -> String {
        switch action {
        case .turnOn: Words.actionTurnOn.string
        case .restart: Words.actionRestart.string
        case .openLoginItems: Words.actionOpenSystemSettings.string
        case .setUp: Words.actionSetUp.string
        case .approve: Words.actionApprove.string
        case .approveAgain: Words.actionApproveAgain.string
        case .tryAgain: Words.actionTryAgain.string
        case .revoke: Words.actionRevoke.string
        case .openApp: Words.actionOpenApp(facts.standing.app)
        case .acceptNewSize: Words.actionAcceptNewSize.string
        case .showThisMac: Words.actionShowThisMac.string
        }
    }

    /// Does what a button of the bridge's own asks, which needs no answer from the Marfa.
    private func act(_ action: PluginBridge.Action) {
        switch action {
        case .turnOn:
            Task {
                await bridge.turnOn()
                walking = surface.pluginBridge(of: plugin, settings: connector.settings)?.needsWalkThrough == true
            }
        case .restart, .openLoginItems: Task { await bridge.restart() }
        case .setUp: walking = true
        case .openApp: bridge.openApp(of: plugin.name)
        case .acceptNewSize: Task { await bridge.acceptLibrarySize(of: plugin.name) }
        case .showThisMac: showThisMac()
        case .approve, .approveAgain, .tryAgain, .revoke: break
        }
    }

    // MARK: The key

    /// Why the page can't store or remove the plugin's key in the Marfa now, or `nil` when it can.
    private var cannotStore: String? {
        OwnerWriteGate.blockedTip(for: surface.access(.plugins), needs: [.connectorsManage], grants: surface.grants)
            ?? (connector.canManage ? nil : Words.permissionNotAllowedTo(Words.allowedTo(.connectorsManage)))
    }

    private func approve() async {
        await surface.approveOnBridge(plugin, connector: connector, storingWith: storeKey)
    }

    private func showThisMac() {
        walking = false
        surface.navigation.go(to: .yourMarfa(.thisMac))
    }

    /// Stores the key the bridge made in the Marfa, and the bridge's port when the plugin's differs, then forgets both.
    private func storeKey(_ key: String, port: Int) async -> String? {
        let standing = facts.standing
        return await connector.storeBridgeKey(
            key, port: port, keySetting: standing.keySetting, portSetting: standing.portSetting,
            defaultPort: standing.defaultPort)
    }

    private func clearKey() async -> Bool {
        await connector.clearSecret(facts.standing.keySetting)
    }

    private var walkThrough: ThisMacBridgeWalkThrough {
        ThisMacBridgeWalkThrough(
            plugin: plugin.name, title: plugin.title, readOnly: facts.readOnly,
            hasHost: plugin.connectorHost != nil, needsApproval: facts.needsApproval,
            cannotApprove: cannotStore ?? facts.cannotAct, approve: approve, showThisMac: showThisMac,
            close: { walking = false })
    }
}
