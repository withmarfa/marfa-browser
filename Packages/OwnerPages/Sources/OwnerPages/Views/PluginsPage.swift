import BrowserDesign
import Marfa
import MarfaAPI
import MarfaTypes
import SwiftUI
import UniformTypeIdentifiers

/// The Plugins section: its list, the published plugins, or one plugin's page, as the owner goes between them.
struct PluginsSection: View {
    let surface: OwnerSurface

    var body: some View {
        switch surface.pluginsPlace {
        case .list: PluginsPage(surface: surface)
        case .browse: BrowsePluginsPage(surface: surface)
        case .plugin(let name): PluginPage(surface: surface, name: name)
        }
    }
}

/// The plugins installed on the Marfa: each connector and type family, how it stands, and the way to more.
struct PluginsPage: View {
    let surface: OwnerSurface
    @State private var filter: PluginFilter = .all
    @State private var choosingFile = false

    var body: some View {
        let plugins = surface.models.plugins
        OwnerPageView(
            surface: surface, page: .plugins, width: .yourMarfa,
            hasContent: plugins.load == .loaded || !plugins.installed.isEmpty, load: plugins.load, reload: reload
        ) {
            head
        } content: {
            notes
            if plugins.installed.isEmpty, let failure = plugins.load.failure {
                EmptyState(
                    Text(Words.pluginsReadFailedTitle.string),
                    detail: Text(verbatim: failure.message(keepingDraft: false)),
                    actionTitle: Text(Words.actionTryAgain.string), actionSymbol: nil, isDefaultAction: true,
                    onAction: { Task { await reload() } })
            } else if plugins.installed.isEmpty {
                EmptyState(
                    Text(Words.pluginsNoneTitle.string), detail: Text(Words.pluginsNoneDetail.string),
                    actionTitle: Text(Words.actionBrowsePlugins.string), actionSymbol: nil, isDefaultAction: true,
                    onAction: { surface.pluginsPlace = .browse })
            } else {
                PluginChips(counts: PluginFilter.counts(plugins.installed.map(PluginKind.init)), filter: $filter)
                list
            }
        }
        .fileImporter(isPresented: $choosingFile, allowedContentTypes: [.json]) { result in
            guard case .success(let url) = result else { return }
            Task { await install(from: url) }
        }
    }

    private var head: some View {
        let plugins = surface.models.plugins
        return MarfaHead(
            Text(Words.sectionPlugins.string),
            count: plugins.load == .loaded ? Text(verbatim: plugins.installed.count.formatted()) : nil
        ) {
            // The bundle's connector is known only once a file is chosen, so the button needs `schema.write` alone; a
            // bundle with a connector that the sign-in cannot manage is refused by the server, and the refusal is shown.
            CommandButton(action: { choosingFile = true }) { Text(Words.actionInstallFromFile.string) }
                .disabled(!plugins.allowance.isAllowed)
                .ownerWriteControl(needs: .schemaWrite)
            CommandButton(.main, action: { surface.pluginsPlace = .browse }) {
                Text(Words.actionBrowsePlugins.string)
            }
        }
    }

    /// What the last removal or install from a file did, and why one was refused.
    @ViewBuilder private var notes: some View {
        let plugins = surface.models.plugins
        if let removal = plugins.removed {
            Notices {
                Notice(
                    Text(verbatim: Words.pluginRemoved(removal.name)),
                    detail: Text(verbatim: PluginRemovalWords.outcome(removal)),
                    onDismiss: { plugins.clearRemoved() })
            }
        } else if let installed = plugins.installedFromFile {
            Notices {
                Notice(
                    Text(verbatim: Self.outcome(installed)), onDismiss: { plugins.clearInstalledFromFile() })
            }
        } else if let problem = plugins.problem {
            Notices {
                Notice(
                    Text(Words.installFileRefused.string), detail: Text(verbatim: problem.message(keepingDraft: false)),
                    onDismiss: { plugins.clearInstalledFromFile() })
            }
        }
    }

    private var list: some View {
        let plugins = surface.models.plugins
        let connectors = surface.models.connectors
        return SurfaceSection(caption: Text(Words.pluginsRemoveCaption.string)) {
            ForEach(plugins.installed(filter)) { plugin in
                let update = plugins.update(for: plugin)?.version
                let status = PluginStatus.of(
                    plugin, registration: plugin.connector.flatMap { connectors.registration(ofSource: $0.source) },
                    control: connectors.controls[plugin.name], hasUpdate: update != nil)
                Button {
                    surface.pluginsPlace = .plugin(plugin.name)
                } label: {
                    SurfaceRow(Text(verbatim: plugin.title)) {
                        RowTile(mark: plugin.mark, fallback: plugin.connector == nil ? .types : .sync)
                    } detail: {
                        if let reason = plugins.rowProblems[plugin.name] {
                            RowDetail(Text(verbatim: reason), tone: .needsYou)
                        } else {
                            RowDetail(
                                Text(
                                    verbatim: PluginDetail.line(
                                        for: plugin,
                                        hostName: plugin.connectorHost.flatMap { id in
                                            connectors.hosts.first { $0.id == id }?.name
                                        },
                                        update: update)))
                        }
                    } trailing: {
                        HStack(spacing: Spacing.step8) {
                            RowStatus(
                                Text(verbatim: status.words), tone: status.needsOwner ? .needsYou : .quiet,
                                says: status == .needsYou)
                            SymbolIcon(.forward, size: IconSize.rowChevron)
                                .foregroundStyle(DesignColor.textTertiary)
                                .accessibilityHidden(true)
                        }
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
    }

    /// What the Marfa did with a bundle from a file, in a sentence.
    static func outcome(_ installed: Components.Schemas.PluginInstalled) -> String {
        switch installed.outcome {
        case .installed: Words.installedFromFile(installed.title, installed.version)
        case .updated: Words.updatedFromFile(installed.title, installed.version)
        case .unchanged: Words.unchangedFromFile(installed.title, installed.version)
        }
    }

    private func install(from url: URL) async {
        let reading = url.startAccessingSecurityScopedResource()
        defer { if reading { url.stopAccessingSecurityScopedResource() } }
        guard let bytes = try? Data(contentsOf: url) else {
            surface.models.plugins.fileUnreadable()
            return
        }
        await surface.models.plugins.install(file: bytes)
    }

    /// Reads the plugins, then what the list says of each connector: its registration, its host and whether it is paused.
    private func reload() async {
        let plugins = surface.models.plugins
        await plugins.reload()
        let connectors = surface.models.connectors
        guard connectors.canManage else { return }
        await connectors.reload()
        await connectors.reloadControls(for: plugins.installed.filter { $0.connector != nil }.map(\.name))
    }
}

/// The chips over a list of plugins: All, Connectors and Type Families, each with its count.
struct PluginChips: View {
    let counts: [PluginFilter: Int]
    @Binding var filter: PluginFilter

    var body: some View {
        Chips(
            PluginFilter.allCases.map { filter in
                Chip(id: filter.rawValue, title: Text(verbatim: filter.title), count: counts[filter] ?? 0)
            },
            selection: Binding(
                get: { filter.rawValue },
                set: { filter = PluginFilter(rawValue: $0) ?? .all }))
    }
}

extension PluginFilter {
    var title: String {
        switch self {
        case .all: Words.filterAll.string
        case .connectors: Words.filterConnectors.string
        case .typeFamilies: Words.filterTypeFamilies.string
        }
    }
}
