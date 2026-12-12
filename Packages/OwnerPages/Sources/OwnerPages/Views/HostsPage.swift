import AppKit
import BrowserDesign
import Marfa
import MarfaAPI
import SwiftUI

/// A connector as a row of the Hosts page's tables: the plugin, its version and whether its host made it a key.
struct HostedConnector: Identifiable, Hashable {
    let plugin: String
    let title: String
    let version: String
    let keyMinted: Bool

    var id: String { plugin }
}

/// The machines that run connectors: each one's link and state, the connectors on it, and the way to move one.
struct HostsPage: View {
    let surface: OwnerSurface
    @State private var addingHost = false
    @State private var removingHost: ConnectorHost?
    /// A connector to move, and where to (`""` for no host), waiting for the owner to agree it revokes a key.
    @State private var pendingMove: (plugin: String, destination: String)?
    /// The connector row the arrow keys have selected, which only the tables read, through its binding.
    // periphery:ignore - read and written through `$selection` by `OwnerTable`
    @State private var selection: String?

    var body: some View {
        let connectors = surface.models.connectors
        OwnerPageView(
            surface: surface, page: .connectors, width: .yourMarfaWide,
            hasContent: connectors.load == .loaded || !connectors.hosts.isEmpty, load: connectors.load, reload: reload
        ) {
            head
        } content: {
            notes
            machines
            ForEach(connectors.hosts) { host in
                if !host.connectors.isEmpty { connectorsTable(on: host) }
            }
            onNoHost
        }
        .sheet(isPresented: showsSheet) {
            HostLinkSheet(connectors: connectors, addingHost: $addingHost)
        }
        .alert(
            Text(verbatim: Words.removeTitle(removingHost?.name ?? "")), isPresented: isRemoving,
            presenting: removingHost
        ) { host in
            Button(role: .cancel) {
            } label: {
                Text(BrowserDesign.Words.cancel)
            }
            .keyboardShortcut(.defaultAction)
            Button(role: .destructive) {
                Task { await connectors.remove(host) }
            } label: {
                Text(BrowserDesign.Words.remove)
            }
        } message: { host in
            Text(verbatim: Self.removeMessage(host, titles: titles))
        }
        .alert(Text(Words.moveConnectorTitle.string), isPresented: isMoving) {
            Button(role: .cancel) {
            } label: {
                Text(BrowserDesign.Words.cancel)
            }
            .keyboardShortcut(.defaultAction)
            Button {
                if let pendingMove { Task { await move(pendingMove.plugin, to: pendingMove.destination) } }
            } label: {
                Text(Words.actionMove.string)
            }
        } message: {
            let host = pendingMove.flatMap { connectors.host(ofPlugin: $0.plugin)?.name } ?? ""
            Text(
                verbatim: pendingMove?.destination.isEmpty == true
                    ? Words.moveRevokesToNoHost(host) : Words.moveRevokes(host))
        }
    }

    /// Opens the Add Host sheet with no failure left from an action before it.
    private func openAddHost() {
        surface.models.connectors.beginAddHost()
        addingHost = true
    }

    private var head: some View {
        let connectors = surface.models.connectors
        return MarfaHead(
            Text(Words.sectionHosts.string),
            count: connectors.load == .loaded ? Text(verbatim: connectors.hosts.count.formatted()) : nil,
            lead: Text(Words.hostsLead.string)
        ) {
            CommandButton(action: openAddHost) {
                Label(Words.actionAddHost.string, systemImage: Symbol.plus.systemName)
            }
            .disabled(!connectors.canManage)
            .ownerWriteControl(needs: .connectorsManage)
        }
    }

    @ViewBuilder private var notes: some View {
        let connectors = surface.models.connectors
        if let removal = connectors.hostRemoval {
            Notices {
                Notice(
                    Text(verbatim: Words.hostRemoved(removal.name)),
                    detail: Text(verbatim: Self.removalOutcome(removal, titles: titles)),
                    onDismiss: { connectors.clearHostRemoval() })
            }
        } else if let problem = connectors.problem {
            Notices {
                Notice(Text(verbatim: problem.message(keepingDraft: false)))
            }
        }
    }

    // MARK: Machines

    @ViewBuilder private var machines: some View {
        let connectors = surface.models.connectors
        if connectors.hosts.isEmpty, let failure = connectors.load.failure {
            EmptyState(
                Text(Words.hostsReadFailedTitle.string),
                detail: Text(verbatim: failure.message(keepingDraft: false)),
                actionTitle: Text(Words.actionTryAgain.string), actionSymbol: nil, isDefaultAction: true,
                onAction: { Task { await reload() } })
        } else if connectors.hosts.isEmpty {
            EmptyState(
                Text(Words.hostsNoneTitle.string), detail: Text(Words.hostsNoneDetail.string),
                actionTitle: connectors.canManage ? Text(Words.actionAddHost.string) : nil, isDefaultAction: true,
                onAction: openAddHost)
        } else {
            SurfaceSection(BrowsePluginsPage.heading(Words.headingMachines.string, count: connectors.hosts.count)) {
                ForEach(connectors.hosts) { host in
                    SurfaceRow(Text(verbatim: host.name)) {
                        RowTile(.devices)
                    } detail: {
                        if let reason = connectors.rowProblems[host.id] {
                            RowDetail(Text(verbatim: reason), tone: .needsYou)
                        } else {
                            RowDetail(Text(verbatim: Self.hostLine(host)), tone: host.isLinked ? .quiet : .needsYou)
                        }
                    } trailing: {
                        HStack(spacing: Spacing.step8) {
                            CommandButton(isSmall: true, action: { Task { await connectors.newLink(for: host) } }) {
                                Text(Words.actionNewLink.string)
                            }
                            CommandButton(command: .remove, isSmall: true, action: { removingHost = host })
                        }
                        .disabled(!connectors.canManage)
                        .ownerWriteControl(needs: .connectorsManage)
                    }
                }
            }
        }
    }

    /// "Linked. Last seen today at 09:16.", or that it waits for its link.
    static func hostLine(_ host: ConnectorHost, now: Date = .now) -> String {
        if host.isLinked {
            guard let seen = host.lastSeenAt else { return Words.hostLinkedNotSeen.string }
            return Words.hostLinkedSeen(Words.when(seen, now: now))
        }
        if let ends = host.linkExpiresAt, ends > now { return Words.hostLinkWaiting(Words.when(ends, now: now)) }
        return Words.hostNotLinked.string
    }

    // MARK: Connectors

    /// The installed plugins' titles, by name.
    private var titles: [String: String] {
        Dictionary(
            surface.models.plugins.installed.map { ($0.name, $0.title) }, uniquingKeysWith: { first, _ in first })
    }

    private func connectorsTable(on host: ConnectorHost) -> some View {
        let titles = titles
        let rows = host.connectors.map { assigned in
            HostedConnector(
                plugin: assigned.plugin, title: titles[assigned.plugin] ?? assigned.plugin, version: assigned.version,
                keyMinted: assigned.keyMinted)
        }
        return table(
            BrowsePluginsPage.heading(Words.connectorsOn(host.name), count: rows.count), rows: rows)
    }

    /// The connectors no host runs, which do not run until one is chosen.
    @ViewBuilder private var onNoHost: some View {
        let rows = surface.models.plugins.installed
            .filter { $0.connector != nil && surface.models.connectors.host(ofPlugin: $0.name) == nil }
            .map {
                HostedConnector(plugin: $0.name, title: $0.title, version: $0.version.description, keyMinted: false)
            }
        if !rows.isEmpty {
            table(BrowsePluginsPage.heading(Words.headingNoHost.string, count: rows.count), rows: rows)
        }
    }

    private func table(_ heading: Text, rows: [HostedConnector]) -> some View {
        let connectors = surface.models.connectors
        return VStack(alignment: .leading, spacing: Spacing.step8) {
            heading
                .textStyle(.headline)
                .foregroundStyle(DesignColor.text)
                .accessibilityAddTraits(.isHeader)
                .padding(.horizontal, Spacing.textEdge)
            OwnerTable(
                nameTitle: Text(Words.columnConnector.string),
                columns: [
                    OwnerColumn(Text(Words.columnVersion.string), width: 120, priority: 1, kind: .numeric),
                    OwnerColumn(Text(Words.columnKey.string), width: 120, priority: 0),
                    OwnerColumn(Text(Words.columnRunsOn.string), width: 176, priority: 2, alignsTrailing: true),
                ],
                rows: rows, selection: $selection
            ) { row in
                VStack(alignment: .leading, spacing: Spacing.tight) {
                    Text(verbatim: row.title)
                    if let reason = connectors.rowProblems[row.plugin] {
                        Text(verbatim: reason)
                            .textStyle(.callout)
                            .foregroundStyle(DesignColor.needsYou)
                    }
                }
            } cell: { row, column in
                switch column {
                case 0: Text(verbatim: row.version).foregroundStyle(DesignColor.textSecondary)
                case 1:
                    Text(row.keyMinted ? Words.keyCreated.string : Words.keyNotYet.string)
                        .foregroundStyle(DesignColor.textSecondary)
                default: runsOn(row)
                }
            } actions: { _ in
                EmptyView()
            }
        }
    }

    private func runsOn(_ row: HostedConnector) -> some View {
        let connectors = surface.models.connectors
        let current = connectors.host(ofPlugin: row.plugin)?.id ?? ""
        return PopUp(
            Text(verbatim: Words.runsOnFor(row.title)),
            selection: Binding(
                get: { current },
                set: { chosen in
                    if connectors.moveRevokesKey(ofPlugin: row.plugin, to: chosen.isEmpty ? nil : chosen) {
                        pendingMove = (row.plugin, chosen)
                    } else {
                        Task { await move(row.plugin, to: chosen) }
                    }
                }),
            width: .fixed(ControlWidth.choice)
        ) {
            ForEach(connectors.hosts) { host in
                Label(host.name, systemImage: Symbol.devices.systemName).tag(host.id)
            }
            Text(Words.noHost.string).tag("")
        }
        .disabled(!connectors.canManage)
        .ownerWriteControl(needs: .connectorsManage)
    }

    // MARK: Words

    /// What removing `host` revokes, and the connectors it leaves on no host.
    static func removeMessage(_ host: ConnectorHost, titles: [String: String]) -> String {
        let names = host.connectors.map { titles[$0.plugin] ?? $0.plugin }
        guard !names.isEmpty else { return Words.removeHostRevokes.string }
        return Words.removeHostRevokes.string + " " + Words.removeHostLeaves(names.formatted(.list(type: .and)))
    }

    /// What the Marfa said it revoked, and the connectors it left on no host.
    static func removalOutcome(_ removal: ConnectorHostRemoval, titles: [String: String]) -> String {
        let revoked = removal.revokedKeys == 1 ? Words.hostRevokedOne.string : Words.hostRevoked(removal.revokedKeys)
        let names = removal.unassigned.map { titles[$0] ?? $0 }
        guard !names.isEmpty else { return revoked }
        return revoked + " " + Words.hostLeft(names.formatted(.list(type: .and)))
    }

    // MARK: Acting

    private var showsSheet: Binding<Bool> {
        Binding(
            get: { addingHost || surface.models.connectors.link != nil },
            set: { shown in
                if !shown {
                    addingHost = false
                    surface.models.connectors.forgetLink()
                }
            })
    }

    private var isRemoving: Binding<Bool> {
        Binding(get: { removingHost != nil }, set: { if !$0 { removingHost = nil } })
    }

    private var isMoving: Binding<Bool> {
        Binding(get: { pendingMove != nil }, set: { if !$0 { pendingMove = nil } })
    }

    private func move(_ plugin: String, to destination: String) async {
        await surface.models.connectors.assign(plugin: plugin, toHost: destination.isEmpty ? nil : destination)
        await surface.models.plugins.refreshInstalled()
    }

    private func reload() async {
        let connectors = surface.models.connectors
        await connectors.reloadHosts()
        await surface.models.plugins.refreshInstalled()
    }
}

/// The sheet that names a new host, then shows the one-time link a host program takes, once.
struct HostLinkSheet: View {
    let connectors: ConnectorsModel
    @Binding var addingHost: Bool
    @State private var adding = false

    var body: some View {
        if let link = connectors.link {
            SheetForm(
                Text(verbatim: Words.linkFor(link.host.name)), message: Text(Words.linkCaption.string)
            ) {
                Text(verbatim: link.link)
                    .textStyle(.body)
                    .monospaced()
                    .textSelection(.enabled)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            } foot: {
                CommandButton(action: copy) { Text(Words.actionCopy.string) }
                CommandButton(BrowserDesign.Words.done, .main, action: close)
                    .keyboardShortcut(.defaultAction)
            }
        } else {
            SheetForm(Text(Words.actionAddHost.string), message: Text(Words.addHostMessage.string)) {
                BoxedTextField(
                    Text(Words.hostNamePrompt.string),
                    text: Binding(get: { connectors.hostName }, set: { connectors.hostName = $0 })
                )
                .onSubmit(add)
                if let problem = connectors.problem {
                    Text(verbatim: problem.message(keepingDraft: true))
                        .textStyle(.callout)
                        .foregroundStyle(DesignColor.needsYou)
                }
            } foot: {
                CommandButton(BrowserDesign.Words.cancel, action: cancel)
                    .keyboardShortcut(.cancelAction)
                CommandButton(BrowserDesign.Words.add, .main, action: add)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!connectors.hasUnsavedDraft || adding)
            }
        }
    }

    /// Closes the sheet unsent, dropping the name typed and any failure.
    private func cancel() {
        connectors.cancelAddHost()
        addingHost = false
    }

    private func add() {
        guard connectors.hasUnsavedDraft, !adding else { return }
        adding = true
        Task {
            if await connectors.addHost() { addingHost = false }
            adding = false
        }
    }

    private func copy() {
        guard let link = connectors.link else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(link.link, forType: .string)
    }

    private func close() {
        addingHost = false
        connectors.forgetLink()
    }
}
