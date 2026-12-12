import BrowserCore
import BrowserDesign
import Marfa
import MarfaAPI
import Observation
import SwiftUI

/// Gives the Browse Plugins search field the keyboard when the owner chooses Find.
@MainActor @Observable
final class CatalogFind: PageFinding {
    private(set) var requests = 0

    func showFind() { requests += 1 }
    func findNext() { showFind() }
    func findPrevious() { showFind() }
}

/// The plugins the published list offers, by kind, with where each stands for this Marfa and a way to install it.
///
/// A row keeps its place as it installs: it says Installing, then Installed, or why it was not installed with Try Again.
struct BrowsePluginsPage: View {
    let surface: OwnerSurface
    private var search: String { surface.pluginSearch }
    @State private var filter: PluginFilter = .all
    @State private var find = CatalogFind()
    @Environment(\.findTarget) private var findTarget

    var body: some View {
        let plugins = surface.models.plugins
        OwnerPageView(
            surface: surface, page: .plugins, width: .yourMarfa, hasContent: plugins.catalogRead,
            load: plugins.catalogRead ? .loaded : plugins.load, reload: reload
        ) {
            head
        } content: {
            if let problem = plugins.catalogProblem {
                EmptyState(
                    Text(Words.catalogUnreachableTitle.string), detail: Text(verbatim: problem),
                    actionTitle: Text(Words.actionTryAgain.string), actionSymbol: nil, isDefaultAction: true,
                    onAction: { Task { await plugins.readCatalog() } })
            } else {
                PluginChips(counts: plugins.availableCounts(matching: search), filter: $filter)
                let shown = plugins.available(matching: search, filter)
                if shown.isEmpty {
                    EmptyState(
                        Text(BrowserDesign.Words.noResults),
                        detail: search.isEmpty ? nil : Text(verbatim: Words.noResultsFor(search)))
                } else {
                    group(shown.filter { $0.kind == .connector }, kind: .connector)
                    group(shown.filter { $0.kind == .typeFamily }, kind: .typeFamily)
                }
            }
        }
        .onAppear { findTarget?.show(find) }
        .onDisappear { findTarget?.remove(find) }
    }

    /// Goes back to the list of installed plugins from the head's trail.
    private func backToPlugins(_: Int) {
        surface.pluginsPlace = .list
    }

    private var head: some View {
        let plugins = surface.models.plugins
        return MarfaHead(
            Text(Words.actionBrowsePlugins.string),
            crumb: [Text(Words.sectionPlugins.string), Text(Words.actionBrowsePlugins.string)],
            onCrumb: backToPlugins,
            count: plugins.catalogProblem == nil && plugins.catalogRead
                ? Text(verbatim: plugins.available(matching: search, filter).count.formatted()) : nil,
            facts: plugins.catalogCheckedAt.map { [Text(verbatim: Words.checked(Words.when($0)))] } ?? []
        ) {
            PageSearchField(
                text: Bindable(surface).pluginSearch, prompt: Words.searchPlugins.string, focusRequests: find.requests
            )
            .scaledFrame(width: ControlWidth.text)
            .accessibilityLabel(Text(Words.searchPlugins.string))
        }
    }

    @ViewBuilder private func group(_ shown: [AvailablePlugin], kind: PluginKind) -> some View {
        if !shown.isEmpty {
            SurfaceSection(
                Self.heading(
                    kind == .connector ? Words.filterConnectors.string : Words.filterTypeFamilies.string,
                    count: shown.count),
                caption: kind == .connector ? Text(Words.connectorsAlphaCaption.string) : nil
            ) {
                ForEach(shown) { plugin in
                    row(plugin)
                }
            }
        }
    }

    /// A section's name with its count after it, in the quiet gray, as a heading with a count is drawn.
    static func heading(_ name: String, count: Int) -> Text {
        let count = Text(verbatim: count.formatted()).foregroundStyle(DesignColor.textSecondary)
        return Text("\(Text(verbatim: name))\u{2002}\(count)")
    }

    private func row(_ plugin: AvailablePlugin) -> some View {
        let plugins = surface.models.plugins
        let progress = plugins.progress[plugin.id]
        return SurfaceRow(Text(verbatim: plugin.entry.title)) {
            RowTile(mark: plugin.entry.mark, fallback: plugin.kind == .connector ? .sync : .types)
        } detail: {
            if case .failed(let reason) = progress {
                RowDetail(Text(verbatim: reason), tone: .needsYou)
            } else {
                RowDetail(Text(verbatim: plugin.entry.description))
            }
        } trailing: {
            trailing(plugin, progress: progress)
        }
    }

    /// What installing or updating a plugin writes: its bundle needs `schema.write`, and its connector `connectors.manage`.
    private func installNeeds(_ entry: PluginIndexEntry) -> [InstancePermission] {
        entry.hasConnector ? [.schemaWrite, .connectorsManage] : [.schemaWrite]
    }

    @ViewBuilder private func trailing(_ plugin: AvailablePlugin, progress: InstallProgress?) -> some View {
        let plugins = surface.models.plugins
        switch progress {
        case .installing?:
            RowStatus(Text(Words.pluginInstalling.string), tone: .working)
        case .installed?:
            RowStatus(Text(Words.pluginInstalled.string))
        case .failed?:
            CommandButton(isSmall: true, action: { Task { await plugins.install(plugin.entry) } }) {
                Text(Words.actionTryAgain.string)
            }
            .ownerWriteControl(needing: installNeeds(plugin.entry))
        case nil:
            switch plugin.standing {
            case .installed:
                RowStatus(Text(Words.pluginInstalled.string))
            case .needsNewerServer(let marfa, _):
                RowStatus(Text(verbatim: Words.needsMarfa(marfa.description)))
            case .update:
                CommandButton(isSmall: true, action: { Task { await plugins.install(plugin.entry) } }) {
                    Text(Words.actionUpdate.string)
                }
                .disabled(!plugins.allowance.isAllowed)
                .ownerWriteControl(needing: installNeeds(plugin.entry))
            case .available:
                CommandButton(isSmall: true, action: { Task { await plugins.install(plugin.entry) } }) {
                    Text(Words.actionInstall.string)
                }
                .disabled(!plugins.allowance.isAllowed)
                .ownerWriteControl(needing: installNeeds(plugin.entry))
            }
        }
    }

    private func reload() async {
        let plugins = surface.models.plugins
        if plugins.load == .loaded {
            await plugins.readCatalog()
        } else {
            await plugins.reload()
        }
    }
}
