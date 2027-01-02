import AuthenticationServices
import BrowserCore
import BrowserDesign
import Marfa
import MarfaAPI
import Observation
import SwiftUI

/// Gives the Browse Plugins search field the keyboard when the owner chooses Find.
@MainActor @Observable
final class PageFind: PageFinding {
    private(set) var requests = 0

    func showFind() { requests += 1 }
    func findNext() { showFind() }
    func findPrevious() { showFind() }
}

/// The plugins the published list offers, by kind, with where each stands for this Marfa and a way to install it.
///
/// A row keeps its place as it installs: it says Installing, or why it was not installed with Try Again. An installed
/// plugin's row leads to its page: with Set Up while its connector needs the owner, or as a whole row once it needs
/// nothing.
struct BrowsePluginsPage: View {
    let surface: OwnerSurface
    private var search: String { surface.pluginSearch }
    @State private var filter: PluginFilter = .all
    @State private var find = PageFind()
    @Environment(\.findTarget) private var findTarget
    @Environment(\.webAuthenticationSession) private var session

    var body: some View {
        let plugins = surface.models.plugins
        OwnerPageView(
            surface: surface, page: .plugins, hasContent: plugins.catalogRead,
            load: plugins.catalogRead ? .loaded : plugins.load, reload: reload
        ) {
            head
        } content: {
            if let problem = plugins.catalogProblem {
                EmptyState(
                    Text(problem.title.string), detail: Text(problem.detail.string),
                    actionTitle: problem.canTryAgain ? Text(Words.actionTryAgain.string) : nil, actionSymbol: nil,
                    isDefaultAction: true, onAction: { Task { await plugins.readCatalog() } })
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
    private func backToPlugins() {
        surface.pluginsPlace = .list
    }

    private var head: some View {
        let plugins = surface.models.plugins
        return MarfaHead(
            Text(Words.actionBrowsePlugins.string),
            crumb: [Text(Words.sectionPlugins.string), Text(Words.actionBrowsePlugins.string)],
            crumbAction: backToPlugins,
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

    @ViewBuilder private func row(_ plugin: AvailablePlugin) -> some View {
        let progress = surface.models.plugins.progress[plugin.id]
        if let installed = installed(plugin, progress: progress), !needsSetUp(installed) {
            Button {
                surface.pluginsPlace = .plugin(installed.name)
            } label: {
                rowContent(plugin, progress: progress)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
        } else {
            rowContent(plugin, progress: progress)
        }
    }

    /// The installed plugin a row stands for, once it is installed and listed, or `nil`.
    private func installed(_ plugin: AvailablePlugin, progress: InstallProgress?) -> Plugin? {
        switch progress {
        case .installed?: break
        case nil where plugin.standing == .installed: break
        default: return nil
        }
        return surface.models.plugins.installed.first { $0.name == plugin.id }
    }

    /// Whether an installed plugin's connector needs the owner before it runs.
    private func needsSetUp(_ plugin: Plugin) -> Bool {
        plugin.connector != nil && surface.nextNeed(of: plugin) != nil
    }

    private func rowContent(_ plugin: AvailablePlugin, progress: InstallProgress?) -> some View {
        SurfaceRow(Text(verbatim: plugin.entry.title)) {
            RowTile(mark: plugin.entry.mark, fallback: plugin.kind == .connector ? .sync : .types)
        } detail: {
            if let reason = PluginPage.failedReason(progress) {
                RowDetail(Text(verbatim: reason), tone: .needsYou)
            } else {
                RowDetail(Text(marfaWords: plugin.entry.description))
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
            installedEnd(plugin, progress: progress)
        case .failed?:
            CommandButton(isSmall: true, action: { install(plugin) }) {
                Text(Words.actionTryAgain.string)
            }
            .ownerWriteControl(needing: installNeeds(plugin.entry))
        case .refused?:
            EmptyView()
        case nil:
            switch plugin.standing {
            case .installed:
                installedEnd(plugin, progress: progress)
            case .needsNewerServer(let marfa, _):
                RowStatus(Text(verbatim: Words.needsMarfa(marfa.description)))
            case .update:
                CommandButton(isSmall: true, action: { install(plugin) }) {
                    Text(Words.actionUpdate.string)
                }
                .disabled(!plugins.allowance.isAllowed)
                .ownerWriteControl(needing: installNeeds(plugin.entry))
            case .available:
                CommandButton(isSmall: true, action: { install(plugin) }) {
                    Text(Words.actionInstall.string)
                }
                .disabled(!plugins.allowance.isAllowed)
                .ownerWriteControl(needing: installNeeds(plugin.entry))
            }
        }
    }

    /// Installs or updates `plugin`, and has the owner confirm it is them over this window when the Marfa asks.
    private func install(_ plugin: AvailablePlugin) {
        Task { await surface.models.plugins.install(plugin.entry, confirmingWith: session) }
    }

    /// The end of an installed plugin's row: Set Up while its connector needs the owner, otherwise Installed with the
    /// chevron of a row that opens the plugin's page.
    @ViewBuilder private func installedEnd(_ plugin: AvailablePlugin, progress: InstallProgress?) -> some View {
        if let installed = installed(plugin, progress: progress) {
            if needsSetUp(installed) {
                CommandButton(.main, isSmall: true) {
                    surface.pluginsPlace = .plugin(installed.name)
                } label: {
                    Text(Words.actionSetUp.string)
                }
            } else {
                HStack(spacing: Spacing.step8) {
                    RowStatus(Text(Words.pluginInstalled.string))
                    SymbolIcon(.forward, size: IconSize.rowChevron)
                        .foregroundStyle(DesignColor.textTertiary)
                        .accessibilityHidden(true)
                }
            }
        } else {
            RowStatus(Text(Words.pluginInstalled.string))
        }
    }

    /// Reads the published plugins, or the installed ones and the published ones on the first read, then what an
    /// installed connector still needs.
    private func reload() async {
        let plugins = surface.models.plugins
        if plugins.load == .loaded {
            await plugins.readCatalog()
        } else {
            await plugins.reload()
        }
        await surface.readPluginStandings()
    }
}
