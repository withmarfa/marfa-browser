import BrowserDesign
import Foundation
import Marfa
import MarfaAPI
import Synchronization
import Testing

@testable import OwnerPages

private typealias F = PluginFixtures

private let tickets = F.Published(
    name: "tickets", title: "Tickets", version: "1.2.0", marfa: "0.0.100", hasConnector: false)
private let raindrop = F.Published(
    name: "raindrop", title: "Raindrop.io", version: "0.4.0", marfa: "0.0.100", hasConnector: true)
private let calendar = F.Published(
    name: "calendar", title: "Calendar", version: "2.0.0", marfa: "0.0.200", hasConnector: true)

/// A scripted Marfa that holds a list of installed plugins, serves a published release under `/release`, and
/// installs and removes as the Marfa does.
private final class PluginMarfa: Sendable {
    let installed: Mutex<[String]>
    let release: [F.Published]
    let refuseInstall: (status: Int, code: String, details: String?)?

    init(
        installed: [String] = [], release: [F.Published] = [tickets, raindrop, calendar],
        refuseInstall: (status: Int, code: String, details: String?)? = nil
    ) {
        self.installed = Mutex(installed)
        self.release = release
        self.refuseInstall = refuseInstall
    }

    func answer(_ request: ScriptedMarfa.Request) -> ScriptedMarfa.Reply {
        switch (request.method, request.path) {
        case ("GET", "/overview"): return .ok(F.overview(release: "0.0.141"))
        case ("GET", "/plugins"): return .ok(F.list(installed.withLock { $0 }))
        case ("GET", "/release/plugins.json"): return .ok(F.index(release))
        case ("GET", let path) where path.hasPrefix("/release/"):
            let file = String(path.dropFirst("/release/".count))
            guard let published = release.first(where: { "\($0.name).plugin.json" == file }) else {
                return .status(404, "")
            }
            return .ok(published.bundle)
        case ("POST", "/plugins"):
            if let refuseInstall {
                return .refusal(refuseInstall.status, refuseInstall.code, details: refuseInstall.details)
            }
            guard let sent = request.json, let name = sent["name"] as? String, let title = sent["title"] as? String,
                let version = sent["version"] as? String
            else { return .refusal(400, "validation_error") }
            let had = installed.withLock { list in
                let had = list.contains { $0.contains("\"name\":\"\(name)\"") }
                list.removeAll { $0.contains("\"name\":\"\(name)\"") }
                list.append(F.plugin(name, title: title, version: version, types: ["common.\(name)"]))
                return had
            }
            return .ok(F.installed(name, title: title, version: version, outcome: had ? "updated" : "installed"))
        case ("DELETE", let path) where path.hasPrefix("/plugins/"):
            let name = String(path.dropFirst("/plugins/".count))
            installed.withLock { list in list.removeAll { $0.contains("\"name\":\"\(name)\"") } }
            return .ok(
                "{\"removed\":{\"name\":\"\(name)\",\"version\":\"1.0.0\",\"connector\":{\"source\":\"\(name)\","
                    + "\"key_id\":null,\"registrations\":[\"r1\",\"r2\"]}},"
                    + "\"kept\":{\"types\":[\"common.bookmark\",\"common.highlight\"],\"edge_types\":[],"
                    + "\"connector\":{\"source\":\"\(name)\",\"state\":true,\"agreements\":3}}}")
        default: return .refusal(404, "not_found")
        }
    }
}

@Suite(.timeLimit(.minutes(1)))
@MainActor
struct PluginsModelTests {
    private func model(_ scripted: ScriptedMarfa) throws -> PluginsModel {
        PluginsModel(
            context: OwnerContext(
                server: try scripted.server(), grants: FixedGrants.everything, instanceID: F.instance),
            catalog: try PluginRelease(address: scripted.url.absoluteString + "/release"))
    }

    @Test func installSendsTheBundleAsPublishedAndTheRowSaysInstalledInItsPlace() async throws {
        let marfa = PluginMarfa()
        let scripted = try await ScriptedMarfa.start { marfa.answer($0) }
        defer { scripted.stop() }
        let plugins = try model(scripted)
        await plugins.reload()
        let order = plugins.available.map(\.id)
        let entry = try #require(plugins.index.first { $0.name == "tickets" })

        await plugins.install(entry)

        let sent = try #require(scripted.requests(to: "/plugins").first { $0.method == "POST" })
        #expect(sent.text == tickets.bundle)
        #expect(sent.headers["x-marfa-instance-id"] == F.instance)
        #expect(plugins.progress["tickets"] == .installed)
        #expect(plugins.installed.map(\.name) == ["tickets"])
        #expect(plugins.available.map(\.id) == order)
        #expect(plugins.available.first { $0.id == "tickets" }?.standing == .installed)
    }

    @Test func anUpdateIsAnInstallOfTheLaterVersion() async throws {
        let marfa = PluginMarfa(installed: [F.plugin("tickets", title: "Tickets", version: "1.0.0")])
        let scripted = try await ScriptedMarfa.start { marfa.answer($0) }
        defer { scripted.stop() }
        let plugins = try model(scripted)
        await plugins.reload()
        let installed = try #require(plugins.installed.first)
        #expect(plugins.update(for: installed)?.version.description == "1.2.0")
        #expect(
            PluginStatus.of(installed, registration: nil, control: nil, needsOwner: false, hasUpdate: true)
                == .updateAvailable)

        await plugins.update(installed)

        let sent = try #require(scripted.writes.first)
        #expect(sent.method == "POST" && sent.path == "/plugins")
        #expect(sent.json?["version"] as? String == "1.2.0")
        #expect(plugins.installed.first?.version.description == "1.2.0")
        #expect(plugins.update(for: try #require(plugins.installed.first)) == nil)
    }

    @Test func aRefusedInstallKeepsItsRowAndSaysWhy() async throws {
        let marfa = PluginMarfa(refuseInstall: (409, "type_exists", nil))
        let scripted = try await ScriptedMarfa.start { marfa.answer($0) }
        defer { scripted.stop() }
        let plugins = try model(scripted)
        await plugins.reload()
        let order = plugins.available.map(\.id)
        let entry = try #require(plugins.index.first { $0.name == "tickets" })

        await plugins.install(entry)

        #expect(plugins.progress["tickets"] == .failed(Words.installTypeExists.string))
        #expect(plugins.available.map(\.id) == order)
        #expect(plugins.available.first { $0.id == "tickets" }?.standing == .available)
        #expect(plugins.installed.isEmpty)

        plugins.clearRefusals(ofPlugin: "tickets")
        #expect(plugins.progress["tickets"] == nil)
    }

    @Test func aRemovalOfAPluginAlreadyGoneTakesItOffTheListAndSaysNothingUnderIt() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/plugins"): .ok(F.list([F.plugin("raindrop", title: "Raindrop.io")]))
            case ("DELETE", "/plugins/raindrop"): .refusal(404, "plugin_not_found")
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let plugins = try model(scripted)
        await plugins.refreshInstalled()
        let plugin = try #require(plugins.installed.first)

        #expect(await plugins.remove(plugin) == nil)

        #expect(plugins.installed.isEmpty)
        #expect(plugins.rowProblems["raindrop"] == nil)
        #expect(plugins.load == .loaded)
    }

    @Test func aBundleThatDoesNotMatchTheIndexIsNeverSent() async throws {
        let altered = F.Published(
            name: "tickets", title: "Tickets", version: "1.2.0", marfa: "0.0.100", hasConnector: false)
        let marfa = PluginMarfa(release: [altered])
        let scripted = try await ScriptedMarfa.start { request in
            request.path == "/release/tickets.plugin.json" ? .ok(altered.bundle + " ") : marfa.answer(request)
        }
        defer { scripted.stop() }
        let plugins = try model(scripted)
        await plugins.reload()

        await plugins.install(try #require(plugins.index.first))

        #expect(scripted.writes.isEmpty)
        #expect(plugins.progress["tickets"] == .failed(Words.installBundleAltered.string))
    }

    @Test func removeSendsTheDeleteAndSaysWhatTheMarfaKept() async throws {
        let marfa = PluginMarfa(installed: [
            F.plugin("raindrop", title: "Raindrop.io", connector: true, types: ["common.bookmark", "common.highlight"])
        ])
        let scripted = try await ScriptedMarfa.start { marfa.answer($0) }
        defer { scripted.stop() }
        let plugins = try model(scripted)
        await plugins.reload()
        let plugin = try #require(plugins.installed.first)

        let removal = try #require(await plugins.remove(plugin))

        let sent = try #require(scripted.writes.first)
        #expect(sent.method == "DELETE" && sent.path == "/plugins/raindrop")
        #expect(sent.headers["x-marfa-instance-id"] == F.instance)
        #expect(plugins.installed.isEmpty)
        #expect(plugins.removed == removal)
        let outcome = PluginRemovalWords.outcome(removal)
        #expect(outcome.contains(Words.removedKept(Words.typeCount(2))))
        #expect(outcome.contains(Words.removedRegistrations(2)))
        #expect(outcome.contains(Words.removedSourceKept(3)))
    }

    @Test func theRemoveAlertSaysWhatGoesAndWhatStays() async throws {
        let connector = try await F.decodedPlugin(
            F.plugin("raindrop", title: "Raindrop.io", connector: true, types: ["common.bookmark"], edgeTypes: ["e1"]))
        let alert = PluginRemovalWords.alert(for: connector)
        #expect(
            alert.hasPrefix(
                Words.removeKeeps([Words.pluginTypeOne.string, Words.edgeTypeOne.string].formatted(.list(type: .and)))))
        #expect(alert.contains(Words.removeConnectorGoes.string))
        #expect(alert.contains(Words.removeConnectorSettingsGo.string))
        #expect(alert.contains(Words.removeSourceKeeps.string))

        let family = try await F.decodedPlugin(F.plugin("tickets", title: "Tickets", types: ["a", "b", "c"]))
        let familyAlert = PluginRemovalWords.alert(for: family)
        #expect(familyAlert == Words.removeKeeps(Words.typeCount(3)))
        #expect(!familyAlert.contains(Words.removeConnectorGoes.string))
    }

    @Test func theChipsCountEachKind() async throws {
        let marfa = PluginMarfa(installed: [
            F.plugin("raindrop", title: "Raindrop.io", connector: true),
            F.plugin("github", title: "GitHub", connector: true),
            F.plugin("tickets", title: "Tickets"),
        ])
        let scripted = try await ScriptedMarfa.start { marfa.answer($0) }
        defer { scripted.stop() }
        let plugins = try model(scripted)
        await plugins.reload()

        let counts = PluginFilter.counts(plugins.installed.map(PluginKind.init))
        #expect(counts == [.all: 3, .connectors: 2, .typeFamilies: 1])
        #expect(plugins.installed(.typeFamilies).map(\.name) == ["tickets"])
        #expect(plugins.availableCounts(matching: "") == [.all: 3, .connectors: 2, .typeFamilies: 1])
    }

    @Test func theCatalogFiltersBySearchAndByTheMarfaRelease() async throws {
        let marfa = PluginMarfa()
        let scripted = try await ScriptedMarfa.start { marfa.answer($0) }
        defer { scripted.stop() }
        let plugins = try model(scripted)
        await plugins.reload()

        #expect(plugins.available(matching: "rain").map(\.id) == ["raindrop"])
        #expect(plugins.available(matching: "  TICK ").map(\.id) == ["tickets"])
        #expect(plugins.available(matching: "for marfa", .typeFamilies).map(\.id) == ["tickets"])
        #expect(plugins.available(matching: "nothing like it").isEmpty)
        let needs = try #require(plugins.available.first { $0.id == "calendar" })
        guard case .needsNewerServer(let wanted, let running) = needs.standing else {
            Issue.record("Calendar needs Marfa 0.0.200, and the Marfa runs 0.0.141")
            return
        }
        #expect(wanted.description == "0.0.200" && running.description == "0.0.141")
        #expect(plugins.available.first { $0.id == "tickets" }?.standing == .available)
    }

    @Test func anUnreachableIndexLeavesTheInstalledListUsable() async throws {
        let marfa = PluginMarfa(installed: [F.plugin("tickets", title: "Tickets")])
        let scripted = try await ScriptedMarfa.start { request in
            request.path.hasPrefix("/release/") ? .status(500, "") : marfa.answer(request)
        }
        defer { scripted.stop() }
        let plugins = try model(scripted)
        await plugins.reload()

        #expect(plugins.load == .loaded)
        #expect(plugins.installed.map(\.name) == ["tickets"])
        #expect(plugins.catalogProblem == Words.pluginsCatalogUnavailable.string)
        #expect(plugins.available.isEmpty)
    }

    @Test func aReadOfTheIndexCanceledAsThePageGoesKeepsTheListItHad() async throws {
        let marfa = PluginMarfa(installed: [])
        let scripted = try await ScriptedMarfa.start { marfa.answer($0) }
        defer { scripted.stop() }
        let plugins = try model(scripted)
        await plugins.reload()
        let listed = plugins.index.count

        let read = Task { await plugins.readCatalog() }
        read.cancel()
        await read.value

        #expect(plugins.catalogProblem == nil)
        #expect(plugins.index.count == listed && listed > 0)
    }

    @Test func theStatusSaysWhatNeedsTheOwnerFirst() async throws {
        let connector = try await F.decodedPlugin(
            F.plugin("raindrop", title: "Raindrop.io", connector: true, host: "h1"))
        let noHost = try await F.decodedPlugin(F.plugin("raindrop", title: "Raindrop.io", connector: true))
        let family = try await F.decodedPlugin(F.plugin("tickets", title: "Tickets", types: ["a", "b"]))

        #expect(
            PluginStatus.of(connector, registration: nil, control: nil, needsOwner: false, hasUpdate: false)
                == .notRunYet)
        #expect(
            PluginStatus.of(noHost, registration: nil, control: nil, needsOwner: true, hasUpdate: true) == .needsYou)
        let types = PluginStatus.of(family, registration: nil, control: nil, needsOwner: false, hasUpdate: false)
        #expect(types == .types(2) && types.words == Words.typeCount(2))
        #expect(PluginStatus.active.tone == .quiet && PluginStatus.waiting.tone == .working)
        #expect(PluginStatus.needsYou.tone == .needsYou && PluginStatus.failed.tone == .needsYou)
        #expect(
            PluginDetail.line(for: family, hostName: nil, onThisMac: false, update: nil)
                == Words.detailTypeFamily("1.0.0"))
        #expect(
            PluginDetail.line(for: connector, hostName: "Studio Mac", onThisMac: false, update: nil)
                == Words.detailConnector("1.0.0") + " " + Words.runsOnHost("Studio Mac"))
        #expect(
            PluginDetail.line(for: connector, hostName: "Studio Mac", onThisMac: true, update: nil)
                == Words.detailConnector("1.0.0") + " " + Words.pluginRunsOnThisMac.string)
    }
}
