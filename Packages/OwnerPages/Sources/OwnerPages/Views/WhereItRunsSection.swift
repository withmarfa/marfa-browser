import BrowserCore
import BrowserDesign
import Marfa
import MarfaAPI
import SwiftUI

/// A connector's Where It Runs: the host it runs on, with Run on This Mac while none does or while the Apple bridge on
/// another machine serves it, and how often it runs.
struct WhereItRunsSection: View {
    let surface: OwnerSurface
    let plugin: Plugin
    let connector: ConnectorModel
    /// Moves the connector to the host with this ID, or to none with `""`, asking first when the move revokes a key.
    let choose: @MainActor (String) -> Void
    /// Runs the connector on this Mac's host, installing and linking one first when this Mac has none.
    let runOnThisMac: @MainActor () -> Void

    var body: some View {
        SurfaceSection(
            Text(Words.headingWhereItRuns.string), action: Text(Words.actionShowHosts.string),
            onAction: { surface.navigation.go(to: .yourMarfa(.hosts)) },
            content: {
                if !connector.canManage {
                    SurfaceRow(Text(verbatim: OwnerPage.connectors.lockedLine))
                } else {
                    hostRow
                    if let control = connector.control { intervalRow(control) }
                }
            }
        )
    }

    // MARK: Runs on

    private var hostRow: some View {
        let connectors = surface.models.connectors
        let current = connectors.host(ofPlugin: plugin.name)
        let thisMac = surface.thisMacHost.state
        let failure = thisMac.failure
        let installing =
            connectors.isRunningOnThisMac(plugin.name) || (current == nil && thisMac == .installing)
        // A plugin the Apple bridge serves on another machine's host uses the bridge there, not this Mac's.
        let bridgeHost: String? =
            if case .otherHost(let host)? = surface.pluginBridge(of: plugin, settings: connector.settings)?.place {
                host
            } else {
                nil
            }
        return SurfaceRow(Text(Words.runsOn.string)) {
            if installing {
                RowStatus(Text(Words.hostInstallingHere.string), tone: .working)
            } else if let line = line(current: current, thisMac: thisMac) {
                RowDetail(Text(verbatim: line), tone: .needsYou)
            } else if let current, connectors.movedWhileInstalling[plugin.name] == current.id {
                RowDetail(Text(verbatim: Words.movedWhileInstalling(current.name)))
            } else if let bridgeHost {
                RowDetail(Text(verbatim: Words.bridgeRunsOnOther(bridgeHost)))
            } else if current == nil {
                RowStatus(Text(Words.pluginRunsOnNoHost.string), tone: .needsYou, says: true)
            }
        } trailing: {
            if !installing {
                HStack(spacing: Spacing.step8) {
                    if current == nil {
                        if failure?.hasLog == true {
                            CommandButton(isSmall: true, action: { surface.thisMacHost.showLog() }) {
                                Text(Words.actionShowLog.string)
                            }
                        }
                        if failure?.canTryAgain != false {
                            CommandButton(.main, isSmall: true, action: runOnThisMac) {
                                Text(failure != nil ? Words.actionTryAgain.string : Words.actionRunOnThisMac.string)
                            }
                            .disabled(Self.cannotRunHere(thisMac) != nil)
                            .help(Text(verbatim: Self.cannotRunHere(thisMac) ?? ""))
                            .ownerWriteControl(needs: .connectorsManage)
                        }
                    }
                    if bridgeHost != nil {
                        CommandButton(isSmall: true, action: runOnThisMac) { Text(Words.actionRunOnThisMac.string) }
                            .disabled(Self.cannotRunHere(thisMac) != nil)
                            .help(Text(verbatim: Self.cannotRunHere(thisMac) ?? ""))
                            .ownerWriteControl(needs: .connectorsManage)
                    }
                    // After a failed install that can be tried again, the row holds only Show Log, where there is
                    // one, and Try Again; Show Hosts still moves it.
                    if current != nil || (!connectors.hosts.isEmpty && failure?.canTryAgain != true) {
                        hostPopUp(current: current?.id ?? "")
                    }
                }
            }
        }
    }

    /// The orange line under Runs on: why this Mac's host could not be installed, why the host it runs on cannot run
    /// it, or `nil` when nothing does.
    private func line(current: ConnectorHost?, thisMac: ThisMacHostState) -> String? {
        let need = surface.thisMacHost.need(of: ThisMacPlugin(host: plugin.connectorHost))?.words
        guard let current else { return thisMac.failure != nil ? need : nil }
        if current.id == surface.thisMacHostID { return need }
        return current.isLinked ? nil : Words.hostNotLinked(current.name)
    }

    /// Why Run on This Mac cannot act with this Mac's host as it stands, or `nil` when it can.
    ///
    /// A host not yet read is dimmed without a reason, since the page reads it as it opens.
    static func cannotRunHere(_ state: ThisMacHostState) -> String? {
        switch state {
        case .unavailable(let reason): reason
        case .linkedToAnother(let address): Words.hostLinkedElsewhere(address)
        case .unknown, .installing: ""
        case .canInstall, .failed, .linked: nil
        }
    }

    private func hostPopUp(current: String) -> some View {
        PopUp(
            Text(Words.runsOn.string),
            selection: Binding(get: { current }, set: { choose($0) }),
            width: .fixed(ControlWidth.text)
        ) {
            HostChoices(hosts: surface.models.connectors.hosts, thisMac: surface.thisMacHostID)
        }
        .ownerWriteControl(needs: .connectorsManage)
    }

    // MARK: Runs every

    /// How often the connector runs, once its controls are read: before, the Marfa's default is not known.
    private func intervalRow(_ control: ConnectorControl) -> some View {
        let chosen = control.runEveryMinutesSet ?? 0
        let choices =
            ConnectorModel.intervals.contains(chosen) || chosen == 0
            ? ConnectorModel.intervals : (ConnectorModel.intervals + [chosen]).sorted()
        return SurfaceRow(Text(Words.runsEvery.string)) {
            PopUp(
                Text(Words.runsEvery.string),
                selection: Binding(
                    get: { chosen },
                    set: { minutes in Task { await connector.setInterval(minutes: minutes == 0 ? nil : minutes) } }),
                width: .fixed(ControlWidth.text)
            ) {
                Text(verbatim: Words.intervalDefault(Self.interval(control.runEveryMinutesDefault)))
                    .tag(0)
                ForEach(choices, id: \.self) { minutes in
                    Text(verbatim: Self.interval(minutes)).tag(minutes)
                }
            }
            .ownerWriteControl(needs: .connectorsManage)
        }
    }

    /// "Every 15 Minutes", "Every Hour", "Every 6 Hours" or "Every Day".
    static func interval(_ minutes: Int) -> String {
        switch minutes {
        case 1440: Words.intervalDay.string
        case 60: Words.intervalHour.string
        case let minutes where minutes % 60 == 0: Words.intervalHours(minutes / 60)
        default: Words.intervalMinutes(minutes)
        }
    }
}

/// The hosts a connector can run on, each with the devices symbol and this Mac's named so, then No Host.
struct HostChoices: View {
    let hosts: [ConnectorHost]
    /// The ID of this Mac's host, while it is linked to the open Marfa.
    let thisMac: String?

    var body: some View {
        ForEach(hosts) { host in
            Label(host.id == thisMac ? Words.thisMacHost(host.name) : host.name, systemImage: Symbol.devices.systemName)
                .tag(host.id)
        }
        Text(Words.noHost.string).tag("")
    }
}
