import AuthenticationServices
import Foundation
import Marfa
import MarfaAPI
import MarfaTypes
import Observation
import SwiftUI

/// The list of plugins the owner may install: the published index and each plugin's bundle.
protocol PluginCatalog: Sendable {
    func index() async throws(PluginReleaseError) -> [PluginIndexEntry]
    func bundle(for entry: PluginIndexEntry) async throws(PluginReleaseError) -> ReleasedPlugin
}

extension PluginRelease: PluginCatalog {}

/// What a plugin brings: a connector, with any types it carries, or types alone.
enum PluginKind: Hashable, Sendable, CaseIterable {
    case connector
    case typeFamily

    init(_ plugin: Plugin) { self = plugin.connector == nil ? .typeFamily : .connector }
    init(_ entry: PluginIndexEntry) { self = entry.hasConnector ? .connector : .typeFamily }
}

/// The chips over a list of plugins: every plugin, or one kind.
enum PluginFilter: String, Hashable, Sendable, CaseIterable {
    case all
    case connectors
    case typeFamilies

    func includes(_ kind: PluginKind) -> Bool {
        switch self {
        case .all: true
        case .connectors: kind == .connector
        case .typeFamilies: kind == .typeFamily
        }
    }

    /// How many of `kinds` each chip stands for.
    static func counts(_ kinds: [PluginKind]) -> [PluginFilter: Int] {
        Dictionary(uniqueKeysWithValues: allCases.map { filter in (filter, kinds.count { filter.includes($0) }) })
    }
}

/// Where a plugin of the published list stands for this Marfa.
enum CatalogStanding: Hashable, Sendable {
    /// Not installed, and this Marfa can take it.
    case available
    /// Installed at this version or a later one.
    case installed
    /// Installed at `from`, and this Marfa can take the version listed.
    case update(from: PluginVersion)
    /// The version listed needs a later Marfa than the one running.
    case needsNewerServer(marfa: PluginVersion, server: PluginVersion)
}

/// One plugin of the published list, and where it stands for this Marfa.
struct AvailablePlugin: Hashable, Sendable, Identifiable {
    let entry: PluginIndexEntry
    let standing: CatalogStanding

    var id: String { entry.name }
    var kind: PluginKind { PluginKind(entry) }
}

/// Where an install the owner started stands, so its row says so and stays where it is.
enum InstallProgress: Hashable, Sendable {
    case installing
    case installed
    /// Why the install did not happen, in the owner's words.
    case failed(String)
}

/// Why the published list is not shown.
enum CatalogProblem: Hashable, Sendable {
    /// The list could not be read.
    case unreachable
    /// Nothing shows that the release comes from withmarfa/plugins.
    case unproven
    /// The proof of where the release comes from did not arrive, so it may hold when it does.
    case proofUnavailable

    init(_ error: PluginReleaseError) {
        self =
            switch error {
            case .releaseUntagged, .proofMissing, .proofFailed: .unproven
            case .proofUnavailable: .proofUnavailable
            case .addressCarriesCredentials, .addressUnreadable, .unreachable, .digestMismatch, .canceled: .unreachable
            }
    }

    var title: Words { self == .unreachable ? .catalogUnreachableTitle : .catalogUnprovenTitle }

    var detail: Words {
        switch self {
        case .unreachable: .pluginsCatalogUnavailable
        case .unproven: .catalogUnproven
        case .proofUnavailable: .catalogProofUnavailable
        }
    }

    /// Whether reading the list again may show it.
    var canTryAgain: Bool { self != .unproven }
}

/// The plugins of the Marfa: installed and available, install, update, remove, and install from a file.
@MainActor @Observable
final class PluginsModel {
    private(set) var load: OwnerLoad = .notLoaded
    private(set) var installed: [Plugin] = []
    /// The published list, as it was last read.
    private(set) var index: [PluginIndexEntry] = []
    /// Whether the published list has been read since the page opened.
    private(set) var catalogRead = false
    /// When the published list was last read.
    private(set) var catalogCheckedAt: Date?
    /// Why the list of available plugins could not be read, so the installed ones still show.
    private(set) var catalogProblem: CatalogProblem?
    /// The Marfa release that answers, which decides the plugins it can take; `nil` while it is not known.
    private(set) var serverRelease: PluginVersion?
    /// Each install or update the owner started, by plugin name.
    private(set) var progress: [String: InstallProgress] = [:]
    /// Why a change to one plugin did not happen, by plugin name, said under its row.
    private(set) var rowProblems: [String: String] = [:]
    private(set) var problem: OwnerFailure?
    /// What the last removal took away and kept.
    private(set) var removed: PluginRemoval?
    /// What the last install from a file did.
    private(set) var installedFromFile: Components.Schemas.PluginInstalled?

    private let context: OwnerContext
    private let catalog: any PluginCatalog

    init(context: OwnerContext, catalog: any PluginCatalog) {
        self.context = context
        self.catalog = catalog
    }

    var allowance: OwnerAllowance { context.allowance(of: .schemaWrite) }

    func reload() async {
        if load != .loaded { load = .loading }
        switch await readInstalled() {
        case .success: load = .loaded
        case .failure(let failure):
            load = load.after(failure)
            return
        }
        if case .success(let overview) = await context.call({ server throws(MarfaError) in
            try await server.overview()
        }) {
            serverRelease = PluginVersion(overview.version)
        }
        await readCatalog()
    }

    /// Reads the installed plugins alone, without the published list, for the count beside the section and the Hosts
    /// page.
    func refreshInstalled() async {
        if load != .loaded { load = .loading }
        switch await readInstalled() {
        case .success: load = .loaded
        case .failure(let failure): load = load.after(failure)
        }
    }

    /// Reads the published list again, after it could not be read.
    func readCatalog() async {
        do {
            index = try await catalog.index()
            catalogProblem = nil
            catalogCheckedAt = .now
        } catch .canceled {
            // The page went away before the list came; what was read before still stands.
            return
        } catch {
            catalogProblem = CatalogProblem(error)
        }
        catalogRead = true
    }

    private func readInstalled() async -> Result<Void, OwnerFailure> {
        switch await context.call({ server throws(MarfaError) in try await server.plugins() }) {
        case .success(let read):
            installed = read.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
            return .success(())
        case .failure(let failure):
            return .failure(failure)
        }
    }

    // MARK: Lists

    /// The installed plugins the chip shows.
    func installed(_ filter: PluginFilter) -> [Plugin] {
        installed.filter { filter.includes(PluginKind($0)) }
    }

    /// The published list, each with where it stands, sorted by title.
    var available: [AvailablePlugin] {
        let byName = Dictionary(installed.map { ($0.name, $0.version) }, uniquingKeysWith: { first, _ in first })
        return index.map { AvailablePlugin(entry: $0, standing: standing(of: $0, installed: byName[$0.name])) }
            .sorted { $0.entry.title.localizedStandardCompare($1.entry.title) == .orderedAscending }
    }

    /// The published plugins that match `search` in their title, name or description, of the chip's kind.
    func available(matching search: String, _ filter: PluginFilter = .all) -> [AvailablePlugin] {
        found(search).filter { filter.includes($0.kind) }
    }

    /// How many published plugins match `search`, by chip.
    func availableCounts(matching search: String) -> [PluginFilter: Int] {
        PluginFilter.counts(found(search).map(\.kind))
    }

    private func found(_ search: String) -> [AvailablePlugin] {
        let words = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { return available }
        return available.filter { plugin in
            [plugin.entry.title, plugin.entry.name, plugin.entry.description].contains {
                $0.localizedStandardContains(words)
            }
        }
    }

    private func standing(of entry: PluginIndexEntry, installed version: PluginVersion?) -> CatalogStanding {
        if let version, version >= entry.version { return .installed }
        if let serverRelease, !serverRelease.takes(entry.marfa) {
            return .needsNewerServer(marfa: entry.marfa, server: serverRelease)
        }
        return version.map { .update(from: $0) } ?? .available
    }

    /// The later version the published list offers for an installed plugin, where this Marfa can take it.
    func update(for plugin: Plugin) -> PluginIndexEntry? {
        guard let entry = index.first(where: { $0.name == plugin.name }),
            case .update = standing(of: entry, installed: plugin.version)
        else { return nil }
        return entry
    }

    // MARK: Installing

    /// Installs a published plugin, or updates an installed one to the version listed.
    ///
    /// The row keeps its place: ``progress`` says it is installing, then installed, or why it was not. An update is an
    /// install of a later version. When the Marfa asks the owner to confirm it is them, `session` shows the sign-in and the
    /// same bundle goes once more.
    func install(_ entry: PluginIndexEntry, confirmingWith session: WebAuthenticationSession?) async {
        guard allowance.isAllowed else {
            progress[entry.name] = .failed(OwnerFailure.permissionLine(InstancePermission.schemaWrite.rawValue))
            return
        }
        progress[entry.name] = .installing
        rowProblems[entry.name] = nil
        let bytes: Data
        do {
            bytes = try await catalog.bundle(for: entry).bytes
        } catch {
            progress[entry.name] = .failed(Self.reason(error))
            return
        }
        switch await send(bytes, confirmingWith: session) {
        case .installed:
            progress[entry.name] = .installed
            _ = await readInstalled()
        case .refused(let reason):
            progress[entry.name] = .failed(reason)
        }
    }

    /// Updates an installed plugin to the later version the published list offers.
    func update(_ plugin: Plugin, confirmingWith session: WebAuthenticationSession?) async {
        guard let entry = update(for: plugin) else { return }
        await install(entry, confirmingWith: session)
    }

    /// Installs a bundle the owner chose from a file, and answers whether it was installed.
    ///
    /// When the Marfa asks the owner to confirm it is them, the same bytes go once more.
    @discardableResult
    func install(file bytes: Data, confirmingWith session: WebAuthenticationSession?) async -> Bool {
        problem = nil
        installedFromFile = nil
        switch await send(bytes, confirmingWith: session) {
        case .installed(let answer):
            installedFromFile = answer
            _ = await readInstalled()
            return true
        case .refused(let reason):
            problem = .rejected(reason)
            return false
        }
    }

    /// Says the file the owner chose could not be read.
    func fileUnreadable() {
        installedFromFile = nil
        problem = .rejected(Words.installFileUnreadable.string)
    }

    /// Forgets the note of the last install from a file.
    func clearInstalledFromFile() {
        installedFromFile = nil
        problem = nil
    }

    /// Sends a bundle's bytes as they are, and answers what the Marfa did or why it refused, in the owner's words.
    ///
    /// A bundle that writes a type's guidance, or changes its connector's code or sign-in, needs a recent sign-in. When
    /// the Marfa asks for one, the owner confirms it is them through `session` and the same bytes go once more; a second
    /// challenge is a failure, so the owner is asked at most once for each install they start.
    private func send(_ bytes: Data, confirmingWith session: WebAuthenticationSession?) async -> InstallAnswer {
        var answer = await post(bytes)
        if case .failure(.confirmationNeeded) = answer {
            if let failure = await context.confirmItsYou(using: session) {
                answer = .failure(failure)
            } else {
                answer = await post(bytes)
            }
        }
        switch answer {
        case .success(let answer): return answer
        case .failure(let failure):
            await context.askForMore(failure)
            return .refused(failure.message)
        }
    }

    private func post(_ bytes: Data) async -> Result<InstallAnswer, OwnerFailure> {
        let instance = context.instanceID
        return await context.call { server throws(MarfaError) -> InstallAnswer in
            do throws(MarfaError) {
                return .installed(try await server.install(pluginBundle: bytes, expecting: instance))
            } catch {
                if let refusal = Self.refusal(error) { return .refused(refusal) }
                throw error
            }
        }
    }

    private enum InstallAnswer: Sendable {
        case installed(Components.Schemas.PluginInstalled)
        case refused(String)
    }

    /// The owner's words for a refusal that names the plugin, or `nil` for one the pages word for every call.
    nonisolated static func refusal(_ error: MarfaError) -> String? {
        switch error.pluginInstallRefusal {
        case .needsNewerServer(let marfa, let server)?: return Words.installNeedsNewerServer(marfa, server)
        case .carriesGuidance?: return Words.installCarriesGuidance.string
        case nil: break
        }
        guard case .server(409, let code, _, _, _) = error else { return nil }
        switch code {
        case "plugin_narrows": return Words.installNarrows.string
        case "plugin_version_older": return Words.installVersionOlder.string
        case "plugin_child_conflict": return Words.installChildConflict.string
        case "type_exists": return Words.installTypeExists.string
        case "connector_source_held": return Words.installSourceHeld.string
        default: return nil
        }
    }

    /// Why a plugin's bundle could not be fetched from the published list, in the owner's words.
    static func reason(_ error: PluginReleaseError) -> String {
        switch error {
        case .digestMismatch: Words.installBundleAltered.string
        case .canceled: Words.installCanceled.string
        case .releaseUntagged, .proofMissing, .proofFailed: Words.installUnproven.string
        case .proofUnavailable: Words.installProofUnavailable.string
        case .addressCarriesCredentials, .addressUnreadable, .unreachable: Words.installBundleUnreachable.string
        }
    }

    // MARK: Removing

    /// Removes an installed plugin, and answers what the Marfa took away and kept, or `nil` when it refused.
    ///
    /// Its types, edge types and items stay. Its connector's settings, secrets, mapping and registrations go.
    @discardableResult
    func remove(_ plugin: Plugin) async -> PluginRemoval? {
        guard allowance.isAllowed else {
            rowProblems[plugin.name] = OwnerFailure.permissionLine(InstancePermission.schemaWrite.rawValue)
            return nil
        }
        rowProblems[plugin.name] = nil
        let name = plugin.name
        let instance = context.instanceID
        switch await context.call({ server throws(MarfaError) in
            try await server.removePlugin(named: name, expecting: instance)
        }) {
        case .success(let removal):
            removed = removal
            progress[name] = nil
            installed.removeAll { $0.name == name }
            _ = await readInstalled()
            return removal
        case .failure(let failure):
            if failure.isGone {
                installed.removeAll { $0.name == name }
            } else {
                rowProblems[name] = failure.message
            }
            await context.askForMore(failure)
            return nil
        }
    }

    /// Forgets the note of the last removal.
    func clearRemoved() { removed = nil }

    /// Forgets why the last install, update or removal of `name` was refused.
    func clearRefusals(ofPlugin name: String) {
        rowProblems[name] = nil
        if case .failed? = progress[name] { progress[name] = nil }
    }
}

/// The words of a plugin's removal: what goes and what stays, before and after.
enum PluginRemovalWords {
    /// The alert's message before the owner removes `plugin`: what goes and what stays.
    static func alert(for plugin: Plugin) -> String {
        let kept = typesPhrase(plugin.types.count, plugin.edgeTypes.count)
        var lines = [kept.map(Words.removeKeeps) ?? Words.removeKeepsItems.string]
        if plugin.connector != nil {
            lines.append(Words.removeConnectorGoes.string)
            lines.append(Words.removeConnectorSettingsGo.string)
            lines.append(Words.removeSourceKeeps.string)
        }
        return lines.joined(separator: " ")
    }

    /// "3 types and 1 edge type", or `nil` when there are none.
    static func typesPhrase(_ types: Int, _ edgeTypes: Int) -> String? {
        var parts: [String] = []
        if types > 0 { parts.append(types == 1 ? Words.pluginTypeOne.string : Words.typeCount(types)) }
        if edgeTypes > 0 { parts.append(edgeTypes == 1 ? Words.edgeTypeOne.string : Words.edgeTypeCount(edgeTypes)) }
        return parts.isEmpty ? nil : parts.formatted(.list(type: .and))
    }

    /// What the Marfa said it took away and kept.
    static func outcome(_ removal: PluginRemoval) -> String {
        let kept = typesPhrase(removal.keptTypes.count, removal.keptEdgeTypes.count)
        var lines = [kept.map(Words.removedKept) ?? Words.removedKeptItems.string]
        if let connector = removal.removedConnector {
            lines.append(Words.removedRegistrations(connector.registrations.count))
        }
        if let kept = removal.keptConnector {
            lines.append(
                kept.hasState
                    ? Words.removedSourceKept(kept.agreements) : Words.removedSourceKeptNoState(kept.agreements))
        }
        return lines.joined(separator: " ")
    }
}
