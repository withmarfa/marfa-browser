import Foundation
import Marfa
import MarfaAPI
import Synchronization
import TestSupport
import Testing

@testable import OwnerPages

private typealias F = PluginFixtures

/// A scripted Marfa with two hosts: Raindrop.io runs on Studio Mac, which made it a key, and GitHub on Server,
/// which has not yet.
final class HostMarfa: Sendable {
    let hosts = Mutex<[(id: String, name: String, connectors: [(String, Bool)])]>([
        (F.studioID, "Studio Mac", [("raindrop", true)]),
        (F.serverID, "Server", [("github", false)]),
    ])
    let refuseMove: Bool
    /// Whether it asks for a recent sign-in before it makes a host's link.
    let challenges: Mutex<Bool>

    init(refuseMove: Bool = false, challenges: Bool = false) {
        self.refuseMove = refuseMove
        self.challenges = Mutex(challenges)
    }

    var names: [String] { hosts.withLock { $0.map(\.name) } }

    private func list() -> String {
        F.hosts(hosts.withLock { $0.map { F.host($0.id, name: $0.name, connectors: $0.connectors) } })
    }

    func answer(_ request: ScriptedMarfa.Request) -> ScriptedMarfa.Reply {
        switch (request.method, request.path) {
        case ("POST", let path) where path.hasPrefix("/connector-hosts") && challenges.withLock({ $0 }):
            return .recentSignInNeeded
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
    private func model(
        _ scripted: ScriptedMarfa, confirm: (@MainActor (UInt64) async throws(MarfaError) -> Void)? = nil
    ) throws -> ConnectorsModel {
        ConnectorsModel(
            context: OwnerContext(
                server: try scripted.server(), grants: FixedGrants.everything, instanceID: F.instance,
                confirm: confirm))
    }

    @Test func addHostSendsTheNameShowsTheLinkOnceAndClearsTheName() async throws {
        let marfa = HostMarfa()
        let scripted = try await ScriptedMarfa.start { marfa.answer($0) }
        defer { scripted.stop() }
        let connectors = try model(scripted)
        await connectors.reloadHosts()
        connectors.hostName = "  Laptop  "
        #expect(connectors.hasUnsavedDraft)

        #expect(await connectors.addHost(confirmingWith: nil))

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

        #expect(await connectors.newLink(for: studio, confirmingWith: nil))

        #expect(scripted.writes.map(\.path) == ["/connector-hosts/\(F.studioID)/link"])
        #expect(connectors.link?.host.name == "Studio Mac")
    }

    // MARK: Confirming it's the owner

    /// The two ways the page asks the Marfa for a host's one-time link, which it gives only after a recent sign-in.
    enum LinkAct: CaseIterable {
        case addHost, newLink

        var path: String {
            switch self {
            case .addHost: "/connector-hosts"
            case .newLink: "/connector-hosts/\(F.studioID)/link"
            }
        }

        @MainActor func act(on connectors: ConnectorsModel) async throws -> Bool {
            switch self {
            case .addHost:
                connectors.hostName = "Laptop "
                return await connectors.addHost(confirmingWith: nil)
            case .newLink:
                let studio = try #require(connectors.hosts.first { $0.id == F.studioID })
                return await connectors.newLink(for: studio, confirmingWith: nil)
            }
        }

        /// Why the page says it made no link: under the sheet's field, or under the host's row.
        @MainActor func reason(in connectors: ConnectorsModel) -> String? {
            switch self {
            case .addHost: connectors.problem?.message(keepingDraft: true)
            case .newLink: connectors.rowProblems[F.studioID]
            }
        }
    }

    @Test(arguments: LinkAct.allCases)
    func aLinkTheMarfaChallengesHasTheOwnerConfirmOnceAndIsAskedForAgain(_ link: LinkAct) async throws {
        let marfa = HostMarfa(challenges: true)
        let scripted = try await ScriptedMarfa.start { marfa.answer($0) }
        defer { scripted.stop() }
        var asked = 0
        let connectors = try model(scripted) { _ throws(MarfaError) in
            asked += 1
            marfa.challenges.withLock { $0 = false }
        }
        await connectors.reloadHosts()

        #expect(try await link.act(on: connectors))

        #expect(asked == 1)
        #expect(scripted.writes.map(\.path) == [link.path, link.path])
        #expect(scripted.writes.first?.body == scripted.writes.last?.body)
        #expect(scripted.writes.allSatisfy { $0.headers["x-marfa-instance-id"] == F.instance })
        #expect(connectors.link != nil)
        #expect(link.reason(in: connectors) == nil)
        #expect(connectors.hostName.isEmpty)
    }

    @Test(arguments: LinkAct.allCases)
    func anOwnerWhoDoesNotConfirmMakesNoLinkAndTryingAgainAsksAgain(_ link: LinkAct) async throws {
        let marfa = HostMarfa(challenges: true)
        let scripted = try await ScriptedMarfa.start { marfa.answer($0) }
        defer { scripted.stop() }
        var asked = 0
        let connectors = try model(scripted) { _ throws(MarfaError) in
            asked += 1
            throw asked == 1
                ? .canceled(message: "closed")
                : .forbidden(code: "access_denied", message: "the owner did not approve", server: nil)
        }
        await connectors.reloadHosts()

        for attempt in 1...2 {
            #expect(!(try await link.act(on: connectors)))

            #expect(asked == attempt)
            #expect(scripted.writes.count == attempt)
            #expect(connectors.link == nil)
            #expect(link.reason(in: connectors) == Words.failureNotConfirmed.string)
            #expect(connectors.hostName == (link == .addHost ? "Laptop " : ""))
        }
    }

    @Test(arguments: LinkAct.allCases)
    func aSecondChallengeAfterConfirmingIsAFailure(_ link: LinkAct) async throws {
        let marfa = HostMarfa(challenges: true)
        let scripted = try await ScriptedMarfa.start { marfa.answer($0) }
        defer { scripted.stop() }
        var asked = 0
        let connectors = try model(scripted) { _ throws(MarfaError) in asked += 1 }
        await connectors.reloadHosts()

        #expect(!(try await link.act(on: connectors)))

        #expect(asked == 1)
        #expect(scripted.writes.count == 2)
        #expect(
            link.reason(in: connectors)
                == OwnerFailure.confirmationNeeded.message(keepingDraft: link == .addHost))
    }

    @Test(arguments: LinkAct.allCases)
    func aKeyHasNoSignInToConfirmAndIsToldSo(_ link: LinkAct) async throws {
        let marfa = HostMarfa(challenges: true)
        let scripted = try await ScriptedMarfa.start { marfa.answer($0) }
        defer { scripted.stop() }
        let connectors = try model(scripted)
        await connectors.reloadHosts()

        #expect(!(try await link.act(on: connectors)))

        #expect(scripted.writes.count == 1)
        #expect(link.reason(in: connectors) == Words.failureAppSignInRequired.string)
    }

    @Test func cancelWhileTheOwnerConfirmsAddsNoHostAndLeavesNoFailure() async throws {
        let marfa = HostMarfa(challenges: true)
        let scripted = try await ScriptedMarfa.start { marfa.answer($0) }
        defer { scripted.stop() }
        let confirming = Gate()
        let connectors = try model(scripted) { _ throws(MarfaError) in await confirming.wait() }
        connectors.hostName = "Laptop"

        let adding = Task { await connectors.addHost(confirmingWith: nil) }
        #expect(await eventually { confirming.arrivals == 1 })
        adding.cancel()
        connectors.cancelAddHost()
        confirming.open()

        #expect(!(await adding.value))
        #expect(scripted.writes.count == 1)
        #expect(connectors.problem == nil)
        #expect(connectors.hostName.isEmpty)
    }

    /// The sheet is gone, so the host's one-time link shows nowhere, and **New Link** in its row makes another.
    @Test(arguments: [false, true], [false, true])
    func cancelWhileTheMarfaMakesTheHostListsItAndShowsNoLink(challenges: Bool, losesAnswer: Bool) async throws {
        let made = BlockingGate()
        let marfa = HostMarfa(challenges: challenges)
        let scripted = try await ScriptedMarfa.start { request in
            let reply = marfa.answer(request)
            guard request.method == "POST", marfa.names.contains("Laptop") else { return reply }
            made.hold()
            return losesAnswer ? .lost : reply
        }
        defer { scripted.stop() }
        defer { made.open() }
        let connectors = try model(scripted) { _ throws(MarfaError) in marfa.challenges.withLock { $0 = false } }
        await connectors.reloadHosts()
        connectors.hostName = "Laptop"

        let adding = Task { await connectors.addHost(confirmingWith: nil) }
        try await reach { made.arrivals == 1 }
        adding.cancel()
        connectors.cancelAddHost()
        // The owner has opened the sheet again and typed another name before the Marfa answers.
        connectors.hostName = "Desk"
        made.open()

        #expect(!(await adding.value))
        #expect(connectors.hosts.map(\.name).contains("Laptop"))
        #expect(connectors.link == nil)
        #expect(connectors.problem == nil)
        #expect(connectors.hostName == "Desk")
        #expect(scripted.writes.count == (challenges ? 2 : 1))
    }

    @Test func cancelBeforeTheMarfaAsksForASignInShowsNone() async throws {
        let asking = BlockingGate()
        let marfa = HostMarfa(challenges: true)
        let scripted = try await ScriptedMarfa.start { request in
            if request.method == "POST" { asking.hold() }
            return marfa.answer(request)
        }
        defer { scripted.stop() }
        defer { asking.open() }
        var asked = 0
        let connectors = try model(scripted) { _ throws(MarfaError) in asked += 1 }
        connectors.hostName = "Laptop"

        let adding = Task { await connectors.addHost(confirmingWith: nil) }
        try await reach { asking.arrivals == 1 }
        adding.cancel()
        asking.open()

        #expect(!(await adding.value))
        #expect(asked == 0)
        #expect(connectors.problem == nil)
        #expect(scripted.writes.count == 1)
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
