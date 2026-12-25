import AppKit
import BrowserCore
import Foundation
import Marfa
import MarfaAPI
import SwiftUI
import Synchronization
import TestSupport
import Testing

@testable import OwnerPages

private typealias F = PluginFixtures

private let registrationID = "0190a1b2-c3d4-7e5f-8a9b-0c1d2e3f4a60"
private let thisMacID = "0190a1b2-c3d4-7e5f-8a9b-0c1d2e3f4a5d"

/// A scripted Marfa with two hosts, Studio Mac and Server, and RSS on none; it assigns as the owner asks.
private final class PathMarfa: Sendable {
    let hosts = Mutex<[(id: String, name: String, connectors: [String])]>([
        (F.studioID, "Studio Mac", []), (F.serverID, "Server", []),
    ])

    func add(_ id: String, _ name: String) { hosts.withLock { $0.append((id, name, [])) } }

    func put(_ plugin: String, on host: String?) {
        hosts.withLock { all in
            for index in all.indices { all[index].connectors.removeAll { $0 == plugin } }
            if let index = all.firstIndex(where: { $0.id == host }) { all[index].connectors.append(plugin) }
        }
    }

    func answer(_ request: ScriptedMarfa.Request) -> ScriptedMarfa.Reply {
        switch (request.method, request.path) {
        case ("GET", "/connector-hosts"):
            return .ok(
                F.hosts(
                    hosts.withLock { all in
                        all.map { F.host($0.id, name: $0.name, connectors: $0.connectors.map { ($0, false) }) }
                    }))
        case ("PUT", let path) where path.hasSuffix("/connector"):
            let plugin = String(path.split(separator: "/")[1])
            let host = request.json?["host"] as? String
            put(plugin, on: host)
            let shown = host.map { "\"\($0)\"" } ?? "null"
            return .ok("{\"plugin\":\"\(plugin)\",\"source\":\"\(plugin)\",\"host\":\(shown),\"key_minted\":false}")
        case ("GET", "/plugins"):
            let host = hosts.withLock { all in all.first { $0.connectors.contains("rss") }?.id }
            return .ok(F.list([F.plugin("rss", title: "RSS", connector: true, host: host)]))
        default:
            return .refusal(404, "not_found")
        }
    }
}

/// RSS's runs, newest first, a page at a time from a cursor that is the ID of the run before the page, as the Marfa's
/// is, or, where `byPlace`, the place of the page's first run, as a Marfa's may be.
///
/// The first page is at most `firstPage` long, since a Marfa may answer fewer than the limit.
private final class RunsMarfa: Sendable {
    let runs: Mutex<[String]>
    let byPlace: Bool
    let firstPage: Int
    /// Holds each read of a later page while `holding`.
    let held = BlockingGate()
    let holding = Mutex(false)

    init(runs: Int, byPlace: Bool = false, firstPage: Int = .max) {
        self.runs = Mutex((0..<runs).reversed().map { "run-\($0)" })
        self.byPlace = byPlace
        self.firstPage = firstPage
    }

    /// The connector reports a run.
    func report() { runs.withLock { $0.insert("run-\($0.count)", at: 0) } }

    func answer(_ request: ScriptedMarfa.Request) -> ScriptedMarfa.Reply {
        guard request.path == "/connectors/\(registrationID)/runs" else { return .refusal(404, "not_found") }
        let items = URLComponents(string: "?" + request.query)?.queryItems ?? []
        let cursor = items.first { $0.name == "cursor" }?.value
        let limit = items.first { $0.name == "limit" }?.value.flatMap { Int($0) } ?? 50
        if cursor != nil, holding.withLock({ $0 }) { held.hold() }
        let all = runs.withLock { $0 }
        let start = cursor.map { byPlace ? Int($0) ?? 0 : (all.firstIndex(of: $0) ?? all.count - 1) + 1 } ?? 0
        let end = min(all.count, start + (cursor == nil ? min(limit, firstPage) : limit))
        let next = end < all.count ? "\"\(byPlace ? "\(end)" : all[end - 1])\"" : "null"
        let page = all[start..<end].map { F.run($0, connector: registrationID) }
        return .ok("{\"data\":[\(page.joined(separator: ","))],\"next_cursor\":\(next)}")
    }
}

@Suite(.timeLimit(.minutes(1)))
@MainActor
struct PluginPathTests {
    private func connectors(_ scripted: ScriptedMarfa) throws -> ConnectorsModel {
        ConnectorsModel(
            context: OwnerContext(server: try scripted.server(), grants: FixedGrants.everything, instanceID: F.instance)
        )
    }

    private func surface(_ scripted: ScriptedMarfa, host: FakeThisMacHost, bridge: FakeBridge = FakeBridge()) throws
        -> OwnerSurface
    {
        OwnerSurface(
            server: try scripted.server(), held: Set(InstancePermission.allCases), scopes: nil, instanceID: F.instance,
            clientID: nil, instanceHost: "mine.test.marfa.so", unsaved: nil, navigation: NavigationHub(),
            sync: RenderSync(state: .connected), types: { [] }, heldTypes: { [] }, typeCounts: { _ in [:] },
            tags: { TagReading(tags: [], completeness: .complete) }, plugins: try F.catalog(of: scripted),
            folders: NoFolders(), thisMacHost: host, bridge: bridge, signOut: {}, signInAgain: { _ in })
    }

    /// RSS's page.
    private func rss(_ scripted: ScriptedMarfa) throws -> ConnectorModel {
        ConnectorModel(
            context: OwnerContext(
                server: try scripted.server(), grants: FixedGrants.everything, instanceID: F.instance),
            plugin: "rss")
    }

    private func assignments(_ scripted: ScriptedMarfa) -> [String?] {
        scripted.writes.filter { $0.method == "PUT" }.map { $0.json?["host"] as? String }
    }

    // MARK: The next step

    @Test func whereItRunsComesFirst() async throws {
        let rss = try await F.decodedPlugin(F.plugin("rss", title: "RSS", connector: true))
        let everything = ConnectorGaps(missing: ["Feeds"], needsSignIn: true)

        #expect(
            PluginNeeds.next(for: rss, onThisMac: [], gaps: everything, problem: "Refused.")
                == Words.nextChooseHost.string)
        let failed = ThisMacNeed(.whereItRuns, words: "The connector host couldn’t be installed.")
        let notRunning = ThisMacNeed(.onThisMac, words: "The connector host on this Mac isn’t running.")
        #expect(
            PluginNeeds.next(for: rss, onThisMac: [notRunning, failed], gaps: everything, problem: nil)
                == failed.words)
    }

    @Test func thenThisMacThenTheSettingsThenTheSignInThenAProblem() async throws {
        let rss = try await F.decodedPlugin(F.plugin("rss", title: "RSS", connector: true, host: F.studioID))
        let notRunning = ThisMacNeed(.onThisMac, words: "The connector host on this Mac isn’t running.")
        let one = ConnectorGaps(missing: ["Feeds"], needsSignIn: true)

        #expect(PluginNeeds.next(for: rss, onThisMac: [notRunning], gaps: one, problem: "Refused.") == notRunning.words)
        #expect(PluginNeeds.next(for: rss, onThisMac: [], gaps: one, problem: "Refused.") == Words.nextFillIn("Feeds"))
        #expect(
            PluginNeeds.next(
                for: rss, onThisMac: [], gaps: ConnectorGaps(missing: ["Feeds", "Token"], needsSignIn: false),
                problem: nil) == Words.nextFillInRequired.string)
        #expect(
            PluginNeeds.next(
                for: rss, onThisMac: [], gaps: ConnectorGaps(missing: [], needsSignIn: true), problem: "Refused.")
                == Words.nextSignIn("RSS"))
        #expect(PluginNeeds.next(for: rss, onThisMac: [], gaps: .none, problem: "Refused.") == "Refused.")
        #expect(PluginNeeds.next(for: rss, onThisMac: [], gaps: .none, problem: nil) == nil)
    }

    @Test func aTypeFamilyNeedsNothing() async throws {
        let tickets = try await F.decodedPlugin(F.plugin("tickets", title: "Tickets", types: ["a"]))

        #expect(PluginNeeds.next(for: tickets, onThisMac: [], gaps: .none, problem: nil) == nil)
    }

    @Test func theGapsNameTheEmptySettingsByLabelAndASignInNotMade() async throws {
        let settings = try await F.decoded(
            "{\"plugin\":\"rss\",\"missing\":[\"feeds\"],\"settings\":[{\"name\":\"feeds\",\"label\":\"Feeds\","
                + "\"kind\":\"text\",\"required\":true,\"secret\":true,\"set\":false,\"value\":null,\"default\":null}]}"
        ) { try await $0.connectorSettings(ofPlugin: "rss") }
        let signIn = { (state: String) in
            try await F.decoded("{\"plugin\":\"rss\",\"status\":\"\(state)\"}") {
                try await $0.connectorSignIn(ofPlugin: "rss")
            }
        }

        #expect(
            ConnectorGaps.of(settings: settings, signIn: nil) == ConnectorGaps(missing: ["Feeds"], needsSignIn: false))
        #expect(ConnectorGaps.of(settings: nil, signIn: try await signIn("none")).needsSignIn)
        #expect(!ConnectorGaps.of(settings: nil, signIn: try await signIn("signed_in")).needsSignIn)
    }

    @Test func aReadThatFailsKeepsWhatTheConnectorNeedsAndOnlyAServiceWithNoSignInNeedsNone() async throws {
        let settings = Mutex<ScriptedMarfa.Reply>(
            .ok(
                "{\"plugin\":\"rss\",\"missing\":[\"feeds\"],\"settings\":[{\"name\":\"feeds\",\"label\":\"Feeds\","
                    + "\"kind\":\"text\",\"required\":true,\"secret\":false,\"set\":false,\"value\":null,"
                    + "\"default\":null}]}"))
        let signIn = Mutex<ScriptedMarfa.Reply>(.ok("{\"plugin\":\"rss\",\"status\":\"none\"}"))
        let scripted = try await ScriptedMarfa.start { request in
            switch request.path {
            case "/plugins/rss/connector": .ok(F.control("rss", paused: false, host: F.studioID))
            case "/plugins/rss/connector/settings": settings.withLock { $0 }
            case "/plugins/rss/connector/sign-in": signIn.withLock { $0 }
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let connectors = try connectors(scripted)
        let both = ConnectorGaps(missing: ["Feeds"], needsSignIn: true)
        await connectors.reloadControls(for: ["rss"])
        #expect(connectors.reads["rss"]?.gaps() == both)

        let read = settings.withLock { $0 }
        settings.withLock { $0 = .refusal(500, "internal") }
        signIn.withLock { $0 = .refusal(500, "internal") }
        await connectors.reloadControls(for: ["rss"])
        #expect(connectors.reads["rss"]?.gaps() == both)

        settings.withLock { $0 = read }
        signIn.withLock { $0 = .refusal(404, "not_found") }
        await connectors.reloadControls(for: ["rss"])
        #expect(connectors.reads["rss"]?.gaps() == both)

        signIn.withLock { $0 = .refusal(409, "connector_sign_in_not_declared") }
        await connectors.reloadControls(for: ["rss"])
        #expect(connectors.reads["rss"]?.gaps() == ConnectorGaps(missing: ["Feeds"], needsSignIn: false))
    }

    // MARK: The status

    @Test func aConnectorThatNeverRanSaysSoAndOnItsPageWaitsForItsFirstRun() async throws {
        let rss = try await F.decodedPlugin(F.plugin("rss", title: "RSS", connector: true, host: F.studioID))
        let control = try await F.decoded(F.control("rss", paused: false, host: F.studioID)) {
            try await $0.connectorControl(ofPlugin: "rss")
        }
        let asked = try await F.decoded(
            F.control("rss", paused: false, host: F.studioID, runAsked: "2026-12-12T09:00:00Z")
        ) { try await $0.connectorControl(ofPlugin: "rss") }
        let ran = { (outcome: String) in
            let run = F.run("r", connector: registrationID, outcome: outcome)
            return try await F.decoded("{\"data\":[\(F.registration(registrationID, source: "rss", lastRun: run))]}") {
                try #require(try await $0.connectors().first)
            }
        }

        #expect(
            PluginStatus.of(rss, registration: nil, control: control, needsOwner: false, hasUpdate: false) == .notRunYet
        )
        #expect(
            PluginStatus.of(rss, registration: nil, control: control, needsOwner: false, hasUpdate: false, onPage: true)
                == .waiting)
        #expect(
            PluginStatus.of(rss, registration: nil, control: asked, needsOwner: false, hasUpdate: false, onPage: true)
                == .waiting)
        #expect(
            PluginStatus.of(
                rss, registration: try await ran("succeeded"), control: asked, needsOwner: false, hasUpdate: false,
                onPage: true) == .askedToRun)
        #expect(
            PluginStatus.of(rss, registration: nil, control: asked, needsOwner: false, hasUpdate: false) == .notRunYet)
        #expect(
            PluginStatus.of(rss, registration: nil, control: control, needsOwner: true, hasUpdate: false) == .needsYou)
        #expect(
            PluginStatus.of(
                rss, registration: try await ran("succeeded"), control: control, needsOwner: false, hasUpdate: false)
                == .active)
        #expect(
            PluginStatus.of(
                rss, registration: try await ran("failed"), control: control, needsOwner: true, hasUpdate: false)
                == .failed)
        #expect(PluginStatus.waiting.words == Words.pluginWaiting.string)
        #expect(PluginStatus.notRunYet.words == Words.pluginNotRunYet.string)
    }

    @Test func whatAConnectorReportsIsASentence() {
        #expect(
            Words.reported("the connector cannot reach https://example.com: timed out")
                == "The connector cannot reach https://example.com: timed out.")
        #expect(Words.reported("created 2, updated 0, skipped 1") == "Created 2, updated 0, skipped 1.")
        #expect(Words.reported("iCloud refused the sign-in") == "iCloud refused the sign-in.")
        #expect(Words.reported("https://example.com answered 503") == "https://example.com answered 503.")
        #expect(Words.reported("Rate limited, try again later.\n") == "Rate limited, try again later.")
        #expect(Words.reported("Is the feed public?") == "Is the feed public?")
    }

    @Test func theAdviceToSetASettingThePageFillsIsLeftOutAndAnyOtherIsKept() {
        let filled: Set = ["apple_bridge_key", "apple_bridge_port"]
        let key = "`marfa plugins secret apple-reminders apple_bridge_key`"
        let port = "`marfa plugins settings apple-reminders --set apple_bridge_port=<value>`"
        let lists = "`marfa plugins settings apple-reminders --set lists=<value>`"
        let cannotRun = "the connector cannot run with its settings: "

        #expect(
            Words.reported(
                cannotRun + "a required setting is not set: Apple bridge key (apple_bridge_key). Set it with \(key)",
                filled: filled)
                == "The connector cannot run with its settings: a required setting is not set: Apple bridge key "
                + "(apple_bridge_key).")
        #expect(
            Words.reported(
                cannotRun + "required settings are not set: Apple bridge key (apple_bridge_key), Apple bridge port "
                    + "(apple_bridge_port). Set them with \(key), \(port); a setting holds a value the connector "
                    + "cannot use: Lists (lists) is not text",
                filled: filled)
                == "The connector cannot run with its settings: required settings are not set: Apple bridge key "
                + "(apple_bridge_key), Apple bridge port (apple_bridge_port); a setting holds a value the connector "
                + "cannot use: Lists (lists) is not text.")
        #expect(
            Words.reported(
                "Marfa holds a value it cannot open for Apple bridge key (apple_bridge_key), as after a restore onto "
                    + "another machine. Set it again with \(key)", filled: filled)
                == "Marfa holds a value it cannot open for Apple bridge key (apple_bridge_key), as after a restore "
                + "onto another machine.")

        let mixed =
            cannotRun + "required settings are not set: Apple bridge key (apple_bridge_key), Lists (lists). Set them "
            + "with \(key), \(lists)"
        #expect(Words.reported(mixed, filled: filled) == "T" + mixed.dropFirst() + ".")
        let unfilled =
            cannotRun + "a required setting is not set: Apple bridge key (apple_bridge_key). Set it with \(key)"
        #expect(Words.reported(unfilled) == "T" + unfilled.dropFirst() + ".")
    }

    @Test func aFailedRunSaysWhenThenWhyAsItsOwnSentence() async throws {
        let error =
            "the connector cannot run with its settings: a required setting is not set: Apple bridge key "
            + "(apple_bridge_key). Set it with `marfa plugins secret apple-reminders apple_bridge_key`"
        let failed = F.run("r", connector: registrationID, outcome: "failed", error: error)
        let registration = try await F.decoded(
            "{\"data\":[\(F.registration(registrationID, source: "apple-reminders", lastRun: failed))]}"
        ) { try #require(try await $0.connectors().first) }
        let run = try #require(registration.lastRun)
        let reason =
            "The connector cannot run with its settings: a required setting is not set: Apple bridge key "
            + "(apple_bridge_key)."

        #expect(
            PluginPage.lastRun(run, filled: ["apple_bridge_key"])
                == Words.lastRunFailed(Words.when(run.finishedAt)) + " " + reason)
        #expect(PluginRunsSection.line(run, filled: ["apple_bridge_key"]) == reason)
        #expect(PluginRunsSection.line(run, filled: []) == "T" + error.dropFirst() + ".")
    }

    @Test func meetingTheLastNeedAsksANewConnectorToRunOnce() async throws {
        let control = try await F.decoded(F.control("rss", paused: false, host: F.studioID)) {
            try await $0.connectorControl(ofPlugin: "rss")
        }
        let paused = try await F.decoded(F.control("rss", paused: true, host: F.studioID)) {
            try await $0.connectorControl(ofPlugin: "rss")
        }
        let asked = try await F.decoded(
            F.control("rss", paused: false, host: F.studioID, runAsked: "2026-12-12T09:00:00Z")
        ) { try await $0.connectorControl(ofPlugin: "rss") }

        #expect(PluginNeeds.asksFirstRun(needed: "Fill in Feeds.", needs: nil, control: control, hasRun: false))
        #expect(!PluginNeeds.asksFirstRun(needed: nil, needs: nil, control: control, hasRun: false))
        #expect(
            !PluginNeeds.asksFirstRun(
                needed: "Fill in Feeds.", needs: "Sign in to RSS.", control: control, hasRun: false))
        #expect(!PluginNeeds.asksFirstRun(needed: "Fill in Feeds.", needs: nil, control: control, hasRun: true))
        #expect(!PluginNeeds.asksFirstRun(needed: "Fill in Feeds.", needs: nil, control: paused, hasRun: false))
        #expect(!PluginNeeds.asksFirstRun(needed: "Fill in Feeds.", needs: nil, control: asked, hasRun: false))
        #expect(!PluginNeeds.asksFirstRun(needed: "Fill in Feeds.", needs: nil, control: nil, hasRun: false))
    }

    // MARK: Run on This Mac

    @Test func runOnThisMacAssignsTheConnectorToThisMacsLinkedHost() async throws {
        let marfa = PathMarfa()
        let scripted = try await ScriptedMarfa.start { marfa.answer($0) }
        defer { scripted.stop() }
        let connectors = try connectors(scripted)
        await connectors.reloadHosts()
        let host = FakeThisMacHost(.linked(F.studioID))

        #expect(await connectors.runOnThisMac(plugin: "rss", host: host, confirmingWith: nil))

        #expect(host.installs == 0)
        #expect(assignments(scripted) == [F.studioID])
        #expect(connectors.host(ofPlugin: "rss")?.id == F.studioID)
        #expect(!connectors.isRunningOnThisMac("rss"))
    }

    @Test func removingAPluginThisMacsBridgeApprovedRevokesItThere() async throws {
        let installed = Mutex(true)
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/plugins"):
                let reminders = F.plugin("apple-reminders", title: "Apple Reminders", connector: true)
                return .ok(F.list(installed.withLock { $0 } ? [reminders] : []))
            case ("DELETE", "/plugins/apple-reminders"):
                installed.withLock { $0 = false }
                return .ok(
                    "{\"removed\":{\"name\":\"apple-reminders\",\"version\":\"1.0.0\",\"connector\":null},"
                        + "\"kept\":{\"types\":[],\"edge_types\":[],\"connector\":null}}")
            default:
                return .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let bridge = FakeBridge(
            .running(port: 47219), standings: ["apple-reminders": .reminders(approval: .approved(.now))])
        let held = try await F.decodedRemindersSettings(keySet: true)
        let elsewhere = try surface(scripted, host: FakeThisMacHost(.linkedToAnother("a.marfa.so")), bridge: bridge)
        let surface = try surface(scripted, host: FakeThisMacHost(), bridge: bridge)
        await surface.models.plugins.reload()
        let plugin = try #require(surface.models.plugins.installed.first)
        #expect(surface.removalRevokes(plugin, settings: held))
        #expect(!surface.removalRevokes(plugin, settings: try await F.decodedRemindersSettings(keySet: false)))
        #expect(!elsewhere.removalRevokes(plugin, settings: held))

        #expect(await surface.removePlugin(plugin, settings: held))

        #expect(bridge.revoked == ["apple-reminders"])
        #expect(scripted.writes.map(\.method) == ["DELETE"])
    }

    @Test func removingAPluginWhoseKeyIsAnotherMarfasLeavesThisMacsBridgeAlone() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/plugins"):
                .ok(F.list([F.plugin("apple-reminders", title: "Apple Reminders", connector: true)]))
            case ("DELETE", "/plugins/apple-reminders"):
                .ok(
                    "{\"removed\":{\"name\":\"apple-reminders\",\"version\":\"1.0.0\",\"connector\":null},"
                        + "\"kept\":{\"types\":[],\"edge_types\":[],\"connector\":null}}")
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let bridge = FakeBridge(
            .running(port: 47219), standings: ["apple-reminders": .reminders(approval: .approved(.now))])
        let surface = try surface(scripted, host: FakeThisMacHost(.linkedToAnother("a.marfa.so")), bridge: bridge)
        await surface.models.plugins.reload()
        let plugin = try #require(surface.models.plugins.installed.first)

        #expect(await surface.removePlugin(plugin, settings: try await F.decodedRemindersSettings(keySet: true)))

        #expect(bridge.revoked.isEmpty)
    }

    // MARK: Moving a plugin the Apple bridge serves

    @Test func movingAPluginTheBridgeServesSaysItMustBeApprovedOnTheMacItMovesTo() async throws {
        let marfa = PathMarfa()
        let scripted = try await ScriptedMarfa.start { marfa.answer($0) }
        defer { scripted.stop() }
        let bridge = FakeBridge(.running(port: 47219), standings: ["rss": .reminders()])
        let surface = try surface(scripted, host: FakeThisMacHost(.linked(F.studioID)), bridge: bridge)
        await surface.models.plugins.reload()
        await surface.models.connectors.reloadHosts()
        let plugin = try #require(surface.models.plugins.installed.first)

        // Approving before choosing a host, then choosing another Mac's.
        #expect(surface.moveQuestion(of: plugin, to: .host(F.serverID), settings: nil) == Words.moveBridgeTo("Server"))
        #expect(surface.moveQuestion(of: plugin, to: .noHost, settings: nil) == nil)
        // Onto this Mac with no key to revoke, the page itself leads to approving it here.
        #expect(surface.moveQuestion(of: plugin, to: .thisMac, settings: nil) == nil)
        #expect(surface.moveQuestion(of: plugin, to: .host(F.studioID), settings: nil) == nil)

        bridge.standings = [:]
        #expect(surface.moveQuestion(of: plugin, to: .host(F.serverID), settings: nil) == nil)
    }

    @Test func aMoveThatRevokesAKeySaysTheBridgeHereMustApproveItUnlessItHas() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/connector-hosts"):
                .ok(
                    F.hosts([
                        F.host(F.studioID, name: "Studio Mac"),
                        F.host(F.serverID, name: "Server", connectors: [("rss", true)]),
                    ]))
            case ("GET", "/plugins"): .ok(F.list([F.plugin("rss", title: "RSS", connector: true, host: F.serverID)]))
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let bridge = FakeBridge(.running(port: 47219), standings: ["rss": .reminders()])
        let surface = try surface(scripted, host: FakeThisMacHost(.linked(F.studioID)), bridge: bridge)
        await surface.models.plugins.reload()
        await surface.models.connectors.reloadHosts()
        let plugin = try #require(surface.models.plugins.installed.first)
        let held = try await F.decodedRemindersSettings(keySet: true)

        let here = Words.moveRevokes("Server") + " " + Words.moveBridgeHere.string
        #expect(surface.moveQuestion(of: plugin, to: .thisMac, settings: held) == here)
        #expect(surface.moveQuestion(of: plugin, to: .host(F.studioID), settings: held) == here)
        #expect(surface.moveQuestion(of: plugin, to: .noHost, settings: held) == Words.moveRevokesToNoHost("Server"))

        bridge.standings = ["rss": .reminders(approval: .approved(.now))]
        #expect(surface.moveQuestion(of: plugin, to: .thisMac, settings: held) == Words.moveRevokes("Server"))
    }

    @Test func approvingOnTheBridgeRunsTheConnectorWhenAHostRunsIt() async throws {
        let host = Mutex<String?>(F.studioID)
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/plugins"):
                .ok(
                    F.list([
                        F.plugin(
                            "apple-reminders", title: "Apple Reminders", connector: true, host: host.withLock { $0 })
                    ]))
            case ("GET", "/plugins/apple-reminders/connector"): .ok(F.control("apple-reminders", paused: false))
            case ("POST", "/plugins/apple-reminders/connector/run"):
                .ok(F.control("apple-reminders", paused: false, runAsked: "2026-12-20T10:00:00Z"))
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let bridge = FakeBridge(.running(port: 47219), standings: ["apple-reminders": .reminders()])
        let surface = try surface(scripted, host: FakeThisMacHost(.linked(F.studioID)), bridge: bridge)
        let runs = { scripted.requests.filter { $0.method == "POST" }.count }
        await surface.models.plugins.reload()
        let connector = surface.models.connectors.model(forPlugin: "apple-reminders")
        await connector.reload()

        await surface.approveOnBridge(
            try #require(surface.models.plugins.installed.first), connector: connector,
            storingWith: { _, _ in "refused" })
        #expect(runs() == 0)

        await surface.approveOnBridge(
            try #require(surface.models.plugins.installed.first), connector: connector, storingWith: { _, _ in nil })
        #expect(runs() == 1)

        host.withLock { $0 = nil }
        await surface.models.plugins.reload()
        bridge.standings = ["apple-reminders": .reminders()]
        await connector.reload()
        await surface.approveOnBridge(
            try #require(surface.models.plugins.installed.first), connector: connector, storingWith: { _, _ in nil })
        #expect(runs() == 1)
    }

    @Test func runOnThisMacInstallsAndLinksAHostFirstWhenThisMacHasNone() async throws {
        let marfa = PathMarfa()
        let scripted = try await ScriptedMarfa.start { marfa.answer($0) }
        defer { scripted.stop() }
        let connectors = try connectors(scripted)
        await connectors.reloadHosts()
        let host = FakeThisMacHost(.installFailed)
        host.install = {
            marfa.add(thisMacID, "MacBook Pro")
            return thisMacID
        }
        host.installing.open()

        #expect(await connectors.runOnThisMac(plugin: "rss", host: host, confirmingWith: nil))

        #expect(host.installs == 1)
        #expect(assignments(scripted) == [thisMacID])
        #expect(connectors.host(ofPlugin: "rss")?.name == "MacBook Pro")
    }

    @Test func aHostThatIsNotLinkedAssignsNothing() async throws {
        let marfa = PathMarfa()
        let scripted = try await ScriptedMarfa.start { marfa.answer($0) }
        defer { scripted.stop() }
        let connectors = try connectors(scripted)
        let failing = FakeThisMacHost(.canInstall)
        failing.installing.open()
        let elsewhere = FakeThisMacHost(.linkedToAnother("other.marfa.so"))

        #expect(!(await connectors.runOnThisMac(plugin: "rss", host: failing, confirmingWith: nil)))
        #expect(!(await connectors.runOnThisMac(plugin: "rss", host: elsewhere, confirmingWith: nil)))

        #expect(failing.state == .installFailed)
        #expect(assignments(scripted).isEmpty)
    }

    @Test func aConnectorPutOnAnotherHostDuringTheInstallStaysThereAndThePageSaysSo() async throws {
        let marfa = PathMarfa()
        let scripted = try await ScriptedMarfa.start { marfa.answer($0) }
        defer { scripted.stop() }
        let host = FakeThisMacHost(.canInstall)
        host.install = {
            marfa.add(thisMacID, "MacBook Pro")
            marfa.put("rss", on: F.serverID)
            return thisMacID
        }
        host.installing.open()
        let surface = try surface(scripted, host: host)
        let connectors = surface.models.connectors
        await surface.models.plugins.refreshInstalled()
        await connectors.reloadHosts()

        await surface.runOnThisMac(plugin: "rss", confirmingWith: nil)

        #expect(assignments(scripted).isEmpty)
        #expect(connectors.host(ofPlugin: "rss")?.id == F.serverID)
        #expect(surface.models.plugins.installed.first?.connectorHost == F.serverID)
        #expect(connectors.movedWhileInstalling["rss"] == F.serverID)
    }

    @Test func thePageSaysWhereTheConnectorWasPutOnlyUntilItOpensAgainEvenWhileTheMarfaIsNotAnswering() async throws {
        let marfa = PathMarfa()
        let scripted = try await ScriptedMarfa.start { marfa.answer($0) }
        defer { scripted.stop() }
        let host = FakeThisMacHost(.canInstall)
        host.install = {
            marfa.add(thisMacID, "MacBook Pro")
            marfa.put("rss", on: F.serverID)
            return thisMacID
        }
        host.installing.open()
        let surface = try surface(scripted, host: host)
        let connectors = surface.models.connectors
        await surface.models.plugins.refreshInstalled()
        await connectors.reloadHosts()
        await surface.runOnThisMac(plugin: "rss", confirmingWith: nil)
        #expect(connectors.movedWhileInstalling["rss"] == F.serverID)

        try #require(surface.sync as? RenderSync).state = .notAnswering(lastAnswered: nil)
        surface.pluginsPlace = .plugin("rss")
        let page = OffscreenHost(surface.pane(for: .plugins), in: .light, size: NSSize(width: 800, height: 900))

        try await settle(try #require(page.view.window)) { connectors.movedWhileInstalling["rss"] == nil }
    }

    @Test func runOnThisMacRunsOnceAtATimeForAPlugin() async throws {
        let marfa = PathMarfa()
        let scripted = try await ScriptedMarfa.start { marfa.answer($0) }
        defer { scripted.stop() }
        let connectors = try connectors(scripted)
        let host = FakeThisMacHost(.canInstall)
        host.install = {
            marfa.add(thisMacID, "MacBook Pro")
            return thisMacID
        }

        let first = Task { await connectors.runOnThisMac(plugin: "rss", host: host, confirmingWith: nil) }
        #expect(await eventually { host.installing.arrivals == 1 })
        #expect(connectors.isRunningOnThisMac("rss"))
        #expect(!(await connectors.runOnThisMac(plugin: "rss", host: host, confirmingWith: nil)))
        host.installing.open()

        #expect(await first.value)
        #expect(host.installs == 1)
        #expect(assignments(scripted) == [thisMacID])
        #expect(!connectors.isRunningOnThisMac("rss"))
    }

    // MARK: Runs

    @Test func thePageReadsTheRegistrationItsConnectorsKeyMadeByItsIDAndNeverTheList() async throws {
        let current = Mutex<String?>(registrationID)
        let failing = Mutex(false)
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/plugins/rss/connector"):
                return .ok(F.control("rss", paused: false, host: F.studioID, registration: current.withLock { $0 }))
            case ("GET", "/connectors/\(registrationID)"):
                return failing.withLock { $0 }
                    ? .refusal(500, "internal") : .ok(F.registration(registrationID, source: "rss"))
            case ("GET", "/connectors/\(registrationID)/runs"):
                return .ok("{\"data\":[\(F.run("run-0", connector: registrationID))],\"next_cursor\":null}")
            case ("GET", "/connectors"):
                return .ok("{\"data\":[\(F.registration(registrationID, source: "rss"))]}")
            default:
                return .refusal(404, "connector_not_found")
            }
        }
        defer { scripted.stop() }
        let connector = try rss(scripted)

        await connector.reload()
        #expect(connector.connector?.id == registrationID)
        #expect(connector.runs.map(\.id) == ["run-0"])

        failing.withLock { $0 = true }
        await connector.reload()
        #expect(connector.connector?.id == registrationID)
        #expect(connector.runs.map(\.id) == ["run-0"])

        current.withLock { $0 = "0190a1b2-c3d4-7e5f-8a9b-0c1d2e3f4a61" }
        await connector.reload()
        #expect(connector.connector == nil)
        #expect(connector.runs.isEmpty)

        failing.withLock { $0 = false }
        current.withLock { $0 = registrationID }
        await connector.reload()
        current.withLock { $0 = nil }
        await connector.reload()
        #expect(connector.connector == nil)
        #expect(connector.runs.isEmpty)
        #expect(scripted.requests(to: "/connectors").isEmpty)
    }

    @Test func showMoreLeavesOutAnAnswerThatComesAfterTheRunsWereReadAgain() async throws {
        let marfa = RunsMarfa(runs: 7)
        let scripted = try await ScriptedMarfa.start { marfa.answer($0) }
        defer { scripted.stop() }
        let connector = try rss(scripted)
        await connector.reloadRuns(of: registrationID)
        marfa.holding.withLock { $0 = true }

        let more = Task { await connector.showMoreRuns(of: registrationID) }
        let again = Task { await connector.showMoreRuns(of: registrationID) }
        try await reach { marfa.held.arrivals == 2 }
        marfa.report()
        await connector.reloadRuns(of: registrationID)
        marfa.held.open()
        await more.value
        await again.value
        #expect(connector.runs.map(\.id) == (3...7).reversed().map { "run-\($0)" })
        #expect(connector.canShowMoreRuns)

        await connector.showMoreRuns(of: registrationID)
        #expect(connector.runs.map(\.id) == (0...7).reversed().map { "run-\($0)" })
    }

    @Test func aRunShownAlreadyIsNeverListedTwice() async throws {
        let marfa = RunsMarfa(runs: 7, byPlace: true)
        let scripted = try await ScriptedMarfa.start { marfa.answer($0) }
        defer { scripted.stop() }
        let connector = try rss(scripted)
        await connector.reloadRuns(of: registrationID)

        marfa.report()
        await connector.showMoreRuns(of: registrationID)
        #expect(connector.runs.map(\.id) == (0...6).reversed().map { "run-\($0)" })
    }

    @Test func theRunsAreTheNewestFiveThenTwentyMoreAtATime() async throws {
        let marfa = RunsMarfa(runs: 27, firstPage: 3)
        let scripted = try await ScriptedMarfa.start { marfa.answer($0) }
        defer { scripted.stop() }
        let connector = try rss(scripted)

        await connector.reloadRuns(of: registrationID)
        #expect(connector.runs.map(\.id) == (22...26).reversed().map { "run-\($0)" })
        #expect(connector.canShowMoreRuns)

        await connector.showMoreRuns(of: registrationID)
        #expect(connector.runs.count == 25)
        #expect(connector.canShowMoreRuns)

        await connector.showMoreRuns(of: registrationID)
        #expect(connector.runs.map(\.id) == (0...26).reversed().map { "run-\($0)" })
        #expect(!connector.canShowMoreRuns)
    }
}
