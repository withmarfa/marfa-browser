import Foundation
import Marfa
import MarfaAPI
import Observation

/// The list of plugins the owner may install: the published index and each plugin's bundle.
protocol PluginCatalog: Sendable {
    func index() async throws(PluginReleaseError) -> [PluginIndexEntry]
}

extension PluginRelease: PluginCatalog {}

/// One plugin the owner may install or update.
struct AvailablePlugin: Hashable, Sendable, Identifiable {
    let entry: PluginIndexEntry
    var id: String { entry.name }
}

/// The plugins of the Marfa: installed and available, install, update, remove, and install from a file.
@MainActor @Observable
final class PluginsModel {
    private(set) var load: OwnerLoad = .notLoaded
    private(set) var installed: [Plugin] = []
    private(set) var available: [AvailablePlugin] = []
    /// Why the list of available plugins could not be read, so the installed ones still show.
    private(set) var catalogProblem: String?
    private(set) var problem: OwnerFailure?
    /// What the last removal kept.
    private(set) var removed: PluginRemoval?
    private(set) var working: String?

    private let context: OwnerContext
    private let catalog: any PluginCatalog

    init(context: OwnerContext, catalog: any PluginCatalog) {
        self.context = context
        self.catalog = catalog
    }

    func reload() async {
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
            available = entries.map { AvailablePlugin(entry: $0) }
        } catch {
            available = []
            catalogProblem = String(
                localized: "The list of plugins to install needs a connection. Plugins you have still work.",
                bundle: .module)
        }
    }
}
