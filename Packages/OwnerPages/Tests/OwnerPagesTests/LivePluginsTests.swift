import Foundation
import Marfa
import MarfaAPI
import Testing

@testable import OwnerPages

/// A test Marfa named by the environment, with a key that holds every owner permission.
private struct LiveMarfa {
    let url: URL
    let key: String
    /// Whether the environment allows a plugin to be installed and removed: it repeats the Marfa's address.
    let allowsWrites: Bool

    init?() {
        let environment = ProcessInfo.processInfo.environment
        guard let address = environment["MARFA_API_URL"], let url = URL(string: address),
            let key = environment["MARFA_API_KEY"], !key.isEmpty
        else { return nil }
        self.url = url
        self.key = key
        allowsWrites = environment["MARFA_LIVE_DELETES"] == address
    }

    static var isConfigured: Bool { LiveMarfa() != nil }
    static var allowsWrites: Bool { LiveMarfa()?.allowsWrites ?? false }
}

/// The Plugins page's model against a test Marfa and the published plugin list.
///
/// They run only when `MARFA_API_URL` and `MARFA_API_KEY` name a test instance. Installing and removing a plugin also
/// needs `MARFA_LIVE_DELETES` equal to `MARFA_API_URL`. The test removes the plugin it installed, and its types stay,
/// as a removal keeps them.
@MainActor
@Suite(.enabled(if: LiveMarfa.isConfigured), .serialized, .timeLimit(.minutes(2)))
struct LivePluginsTests {
    private func model() throws -> PluginsModel {
        let live = try #require(LiveMarfa())
        let server = try Server(url: live.url, key: live.key)
        return PluginsModel(
            context: OwnerContext(server: server, grants: FixedGrants.everything), catalog: try PluginRelease())
    }

    @Test func thePluginsAndThePublishedListRead() async throws {
        let plugins = try model()

        await plugins.reload()

        #expect(plugins.load == .loaded)
        #expect(plugins.serverRelease != nil)
        #expect(plugins.catalogProblem == nil)
        #expect(!plugins.available.isEmpty)
        for plugin in plugins.installed {
            let listed = plugins.available.first { $0.entry.name == plugin.name }
            #expect(listed.map { $0.standing != .available } ?? true, "\(plugin.name) is installed")
        }
    }

    /// Installs a published plugin with no connector that the Marfa does not hold, then removes it again.
    @Test(.enabled(if: LiveMarfa.allowsWrites))
    func aPluginInstallsAndRemoves() async throws {
        let plugins = try model()
        await plugins.reload()
        try #require(plugins.catalogProblem == nil)
        let candidate = plugins.available.first { !$0.entry.hasConnector && $0.standing == .available }
        let entry = try #require(candidate?.entry, "every published plugin with no connector is already installed")

        await plugins.install(entry)

        #expect(plugins.progress[entry.name] == .installed)
        let installed = try #require(plugins.installed.first { $0.name == entry.name })
        #expect(installed.version == entry.version)
        #expect(plugins.available.first { $0.entry.name == entry.name }?.standing == .installed)

        let removal = try #require(await plugins.remove(installed))

        #expect(removal.name == entry.name)
        #expect(!plugins.installed.contains { $0.name == entry.name })
        #expect(plugins.rowProblems[entry.name] == nil)
    }
}
