import Foundation
import Marfa
import MarfaAPI
import Observation

/// The list of plugins the owner may install: the published index and each plugin's bundle.
public protocol PluginCatalog: Sendable {
    func index() async throws(PluginReleaseError) -> [PluginIndexEntry]
    func bundle(for entry: PluginIndexEntry) async throws(PluginReleaseError) -> ReleasedPlugin
}

extension PluginRelease: PluginCatalog {}

/// One plugin the owner may install or update.
public struct AvailablePlugin: Hashable, Sendable, Identifiable {
    public let entry: PluginIndexEntry
    /// The version the Marfa holds, or `nil` where the plugin is not installed.
    public let installed: PluginVersion?
    public var id: String { entry.name }
    public var isUpdate: Bool { installed.map { entry.version > $0 } ?? false }
    public var isInstalled: Bool { installed != nil }
}

/// The plugins of the Marfa: installed and available, install, update, remove, and install from a file.
@MainActor @Observable
public final class PluginsModel {
    public private(set) var load: OwnerLoad = .notLoaded
    public private(set) var installed: [Plugin] = []
    public private(set) var available: [AvailablePlugin] = []
    /// Why the list of available plugins could not be read, so the installed ones still show.
    public private(set) var catalogProblem: String?
    public private(set) var problem: OwnerFailure?
    /// What the last removal kept.
    public private(set) var removed: PluginRemoval?
    public private(set) var working: String?

    private let context: OwnerContext
    private let catalog: any PluginCatalog

    public init(context: OwnerContext, catalog: any PluginCatalog) {
        self.context = context
        self.catalog = catalog
    }

    public var allowance: OwnerAllowance { context.allowance(of: .schemaWrite) }
    public var canChange: Bool { allowance.isAllowed }

    /// The plugins an update is waiting for.
    public var updates: [AvailablePlugin] { available.filter(\.isUpdate) }
    /// The plugins not installed yet.
    public var toInstall: [AvailablePlugin] { available.filter { !$0.isInstalled } }

    public func reload() async {
        if installed.isEmpty { load = .loading }
        switch await context.call({ server throws(MarfaError) in try await server.plugins() }) {
        case .success(let read):
            installed = read.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
            load = .loaded
        case .failure(let failure):
            load = .failed(failure)
            return
        }
        await readCatalog()
    }

    private func readCatalog() async {
        catalogProblem = nil
        do {
            let entries = try await catalog.index()
            let held = Dictionary(installed.map { ($0.name, $0.version) }, uniquingKeysWith: { first, _ in first })
            available = entries.map { AvailablePlugin(entry: $0, installed: held[$0.name]) }
        } catch {
            available = []
            catalogProblem = String(
                localized: "The list of plugins to install needs a connection. Plugins you have still work.",
                bundle: .module)
        }
    }

    /// Installs a plugin from the published list, or updates it to the version listed.
    @discardableResult
    public func install(_ plugin: AvailablePlugin) async -> Bool {
        guard canChange, working == nil else { return false }
        problem = nil
        working = plugin.id
        defer { working = nil }
        let released: ReleasedPlugin
        do {
            released = try await catalog.bundle(for: plugin.entry)
        } catch {
            problem = .failed(
                String(
                    localized: "The plugin could not be downloaded. Check the connection and try again.",
                    bundle: .module))
            return false
        }
        return await install(bundle: released.bytes)
    }

    /// Installs a plugin from a bundle file the owner chose.
    @discardableResult
    public func install(bundle: Data) async -> Bool {
        guard canChange else { return false }
        problem = nil
        let instance = context.instanceID
        switch await context.call({ server throws(MarfaError) in
            try await server.install(pluginBundle: bundle, expecting: instance)
        }) {
        case .success:
            await reload()
            return true
        case .failure(let failure):
            problem = failure
            await context.askForMore(failure)
            return false
        }
    }

    /// Removes a plugin.
    ///
    /// Its types stay and its connector's state is kept, as ``removed`` says.
    @discardableResult
    public func remove(_ plugin: Plugin) async -> Bool {
        guard canChange, working == nil else { return false }
        problem = nil
        working = plugin.id
        defer { working = nil }
        let instance = context.instanceID
        switch await context.call({ server throws(MarfaError) in
            try await server.removePlugin(named: plugin.name, expecting: instance)
        }) {
        case .success(let removal):
            removed = removal
            await reload()
            return true
        case .failure(let failure):
            if failure.isGone { await reload() } else { problem = failure }
            await context.askForMore(failure)
            return false
        }
    }
}
