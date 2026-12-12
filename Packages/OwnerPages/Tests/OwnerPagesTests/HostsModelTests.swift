import Foundation
import Marfa
import MarfaAPI
import Synchronization
import Testing

@testable import OwnerPages

private typealias F = PluginFixtures

/// A scripted Marfa with two hosts: Raindrop.io runs on Studio Mac, which made it a key, and GitHub on Server,
/// which has not yet.
private final class HostMarfa: Sendable {
    let hosts = Mutex<[(id: String, name: String, connectors: [(String, Bool)])]>([
        (F.studioID, "Studio Mac", [("raindrop", true)]),
        (F.serverID, "Server", [("github", false)]),
    ])
    let refuseMove: Bool

    init(refuseMove: Bool = false) { self.refuseMove = refuseMove }

    private func list() -> String {
        F.hosts(hosts.withLock { $0.map { F.host($0.id, name: $0.name, connectors: $0.connectors) } })
    }

    func answer(_ request: ScriptedMarfa.Request) -> ScriptedMarfa.Reply {
        switch (request.method, request.path) {
        case ("GET", "/connector-hosts"): return .ok(list())
        case ("GET", "/connectors"): return .ok("{\"data\":[]}")
        case ("POST", "/connector-hosts"):
            let name = request.json?["name"] as? String ?? ""
            let id = "0190a1b2-c3d4-7e5f-8a9b-0c1d2e3f4a5d"
            hosts.withLock { $0.append((id, name, [])) }
            return .ok(link(id, name))
        case ("POST", let path) where path.hasSuffix("/link"):
            let id = path.split(separator: "/")[1]
            let name = hosts.withLock { all in all.first { $0.id == id }?.name } ?? ""
            return .ok(link(String(id), name))
        case ("DELETE", let path) where path.hasPrefix("/connector-hosts/"):
            let id = String(path.dropFirst("/connector-hosts/".count))
            let gone = hosts.withLock { all in
                let gone = all.first { $0.id == id }
                all.removeAll { $0.id == id }
                return gone
            }
            guard let gone else { return .refusal(404, "connector_host_not_found") }
            let unassigned = gone.connectors.map { "\"\($0.0)\"" }.joined(separator: ",")
            let revoked = 1 + gone.connectors.count { $0.1 }
            return .ok(
                "{\"removed\":{\"id\":\"\(id)\",\"name\":\"\(gone.name)\"},\"revoked_keys\":\(revoked),"
                    + "\"unassigned\":[\(unassigned)]}")
        case ("PUT", let path) where path.hasSuffix("/connector"):
            if refuseMove { return .refusal(404, "connector_host_not_found", "That host has gone.") }
            let plugin = String(path.split(separator: "/")[1])
            let destination = request.json?["host"] as? String
            hosts.withLock { all in
                for index in all.indices { all[index].connectors.removeAll { $0.0 == plugin } }
                if let index = all.firstIndex(where: { $0.id == destination }) {
                    all[index].connectors.append((plugin, false))
                }
            }
            let host = destination.map { "\"\($0)\"" } ?? "null"
            return .ok("{\"plugin\":\"\(plugin)\",\"source\":\"\(plugin)\",\"host\":\(host),\"key_minted\":false}")
        case ("POST", "/plugins/raindrop/connector/pause"): return .ok(F.control("raindrop", paused: true))
        case ("POST", "/plugins/raindrop/connector/resume"): return .ok(F.control("raindrop", paused: false))
        case ("GET", "/plugins/raindrop/connector"): return .ok(F.control("raindrop", paused: false))
        default: return .refusal(404, "not_found")
        }
    }

    private func link(_ id: String, _ name: String) -> String {
        "{\"host\":\(F.host(id, name: name, linked: false)),\"link\":\"marfa-host://link/once-\(id)\","
            + "\"code\":\"ABCD-1234\",\"expires_at\":\"2026-12-12T09:31:00Z\"}"
    }
}

@Suite(.timeLimit(.minutes(1)))
@MainActor
struct HostsModelTests {
    private func model(_ scripted: ScriptedMarfa) throws -> ConnectorsModel {
        ConnectorsModel(
            context: OwnerContext(server: try scripted.server(), grants: FixedGrants.everything, instanceID: F.instance)
        )
    }

    @Test func addHostSendsTheNameShowsTheLinkOnceAndClearsTheName() async throws {
        let marfa = HostMarfa()
        let scripted = try await ScriptedMarfa.start { marfa.answer($0) }
        defer { scripted.stop() }
        let connectors = try model(scripted)
        await connectors.reloadHosts()
        connectors.hostName = "  Laptop  "
        #expect(connectors.hasUnsavedDraft)

        #expect(await connectors.addHost())

        let sent = try #require(scripted.writes.first)
        #expect(sent.method == "POST" && sent.path == "/connector-hosts")
        #expect(sent.json?["name"] as? String == "Laptop")
        #expect(sent.headers["x-marfa-instance-id"] == F.instance)
        #expect(connectors.link?.link.hasPrefix("marfa-host://link/once-") == true)
        #expect(connectors.hostName.isEmpty && !connectors.hasUnsavedDraft)
        #expect(connectors.hosts.map(\.name).contains("Laptop"))
        connectors.forgetLink()
        #expect(connectors.link == nil)
    }

    @Test func aNameNotAddedIsReportedAndNeverSent() async throws {
        let marfa = HostMarfa()
        let scripted = try await ScriptedMarfa.start { marfa.answer($0) }
        defer { scripted.stop() }
        let connectors = try model(scripted)
        connectors.hostName = "Laptop"

        let failure = await connectors.saveDraft()

        #expect(failure?.message == Words.draftHostNotMade.string)
        #expect(scripted.writes.isEmpty)
    }

    @Test func newLinkAsksForTheHostsLink() async throws {
        let marfa = HostMarfa()
        let scripted = try await ScriptedMarfa.start { marfa.answer($0) }
        defer { scripted.stop() }
        let connectors = try model(scripted)
        await connectors.reloadHosts()
        let studio = try #require(connectors.hosts.first { $0.id == F.studioID })

        #expect(await connectors.newLink(for: studio))

        #expect(scripted.writes.map(\.path) == ["/connector-hosts/\(F.studioID)/link"])
        #expect(connectors.link?.host.name == "Studio Mac")
    }

    @Test func removingAHostSaysWhatItRevokedAndLeftOnNoHost() async throws {
        let marfa = HostMarfa()
        let scripted = try await ScriptedMarfa.start { marfa.answer($0) }
        defer { scripted.stop() }
        let connectors = try model(scripted)
        await connectors.reloadHosts()
        let studio = try #require(connectors.hosts.first { $0.id == F.studioID })
        let titles = ["raindrop": "Raindrop.io"]
        #expect(
            HostsPage.removeMessage(studio, titles: titles)
                == Words.removeHostRevokes.string + " " + Words.removeHostLeaves("Raindrop.io"))

        let removal = try #require(await connectors.remove(studio))

        #expect(scripted.writes.map(\.method) == ["DELETE"])
        #expect(connectors.hosts.map(\.id) == [F.serverID])
        #expect(connectors.hostRemoval == removal)
        #expect(
            HostsPage.removalOutcome(removal, titles: titles)
                == Words.hostRevoked(2) + " " + Words.hostLeft("Raindrop.io"))
    }

    @Test func movingAConnectorSaysWhenItRevokesTheOldHostsKey() async throws {
        let marfa = HostMarfa()
        let scripted = try await ScriptedMarfa.start { marfa.answer($0) }
        defer { scripted.stop() }
        let connectors = try model(scripted)
        await connectors.reloadHosts()

        #expect(connectors.moveRevokesKey(ofPlugin: "raindrop", to: F.serverID))
        #expect(connectors.moveRevokesKey(ofPlugin: "raindrop", to: nil))
        #expect(!connectors.moveRevokesKey(ofPlugin: "raindrop", to: F.studioID))
        #expect(!connectors.moveRevokesKey(ofPlugin: "github", to: F.studioID))

        _ = try #require(await connectors.assign(plugin: "raindrop", toHost: F.serverID))

        let sent = try #require(scripted.writes.first)
        #expect(sent.method == "PUT" && sent.path == "/plugins/raindrop/connector")
        #expect(sent.json?["host"] as? String == F.serverID)
        #expect(connectors.host(ofPlugin: "raindrop")?.id == F.serverID)

        _ = try #require(await connectors.assign(plugin: "raindrop", toHost: nil))
        #expect(scripted.writes.last?.json?["host"] is NSNull)
        #expect(connectors.host(ofPlugin: "raindrop") == nil)
    }

    @Test func aRefusedMoveKeepsTheConnectorWhereTheMarfaHasItAndSaysWhy() async throws {
        let marfa = HostMarfa(refuseMove: true)
        let scripted = try await ScriptedMarfa.start { marfa.answer($0) }
        defer { scripted.stop() }
        let connectors = try model(scripted)
        await connectors.reloadHosts()

        #expect(await connectors.assign(plugin: "raindrop", toHost: F.serverID) == nil)

        #expect(connectors.host(ofPlugin: "raindrop")?.id == F.studioID)
        #expect(connectors.rowProblems["raindrop"]?.isEmpty == false)
    }

    @Test func pauseAndResumeSendTheirCallsAndShowTheAnswer() async throws {
        let marfa = HostMarfa()
        let scripted = try await ScriptedMarfa.start { marfa.answer($0) }
        defer { scripted.stop() }
        let connector = ConnectorModel(
            context: OwnerContext(
                server: try scripted.server(), grants: FixedGrants.everything, instanceID: F.instance),
            plugin: "raindrop")

        await connector.pause()
        #expect(connector.isPaused)
        await connector.resume()
        #expect(!connector.isPaused)

        #expect(
            scripted.writes.map(\.path) == ["/plugins/raindrop/connector/pause", "/plugins/raindrop/connector/resume"])
        #expect(scripted.writes.allSatisfy { $0.headers["x-marfa-instance-id"] == F.instance })
    }

    @Test func aReadCanceledAsThePageGoesLeavesNoFailure() async throws {
        let marfa = HostMarfa()
        let scripted = try await ScriptedMarfa.start { marfa.answer($0) }
        defer { scripted.stop() }
        let connectors = try model(scripted)

        let first = Task { await connectors.reload() }
        first.cancel()
        await first.value
        #expect(connectors.load == .notLoaded)

        await connectors.reload()
        let again = Task { await connectors.reload() }
        again.cancel()
        await again.value
        #expect(connectors.load == .loaded)
        #expect(connectors.hosts.count == 2)
    }

    @Test func aKindSwitchedOffDimsItsTypeAndTier() {
        #expect(!ConnectorModel.dimsChoices(ConnectorMappingKind()))
        #expect(!ConnectorModel.dimsChoices(ConnectorMappingKind(enabled: true, targetType: "user.bookmark")))
        #expect(ConnectorModel.dimsChoices(ConnectorMappingKind(enabled: false, targetType: "user.bookmark")))
    }

    @Test func theHostLineSaysWhetherItIsLinked() async throws {
        let marfa = HostMarfa()
        let scripted = try await ScriptedMarfa.start { marfa.answer($0) }
        defer { scripted.stop() }
        let connectors = try model(scripted)
        await connectors.reloadHosts()
        let studio = try #require(connectors.hosts.first { $0.id == F.studioID })
        let seen = try #require(studio.lastSeenAt)

        #expect(HostsPage.hostLine(studio, now: seen) == Words.hostLinkedSeen(Words.when(seen, now: seen)))
    }
}
