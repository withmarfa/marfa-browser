import AppKit
import BrowserCore
import BrowserDesign
import Foundation
import Marfa
import MarfaAPI
import MarfaTypes
import SwiftUI
import Synchronization
import TestSupport
import Testing

@testable import OwnerPages

private typealias F = PluginFixtures

/// One installed connector as the render shows it: its kinds, and whether a host runs it.
private struct RenderConnector {
    let name: String
    let title: String
    let version: String
    let kinds: [(name: String, type: String)]
    let hosted: Bool

    var plugin: String {
        let kindsJSON = kinds.map { "{\"name\":\"\($0.name)\",\"type\":\"\($0.type)\",\"direction\":\"in\"}" }
        return
            "{\"name\":\"\(name)\",\"title\":\"\(title)\",\"description\":\"\(title) for Marfa.\",\"mark\":\"lucide:box\","
            + "\"maker\":\"WithMarfa\",\"marfa\":\"0.0.100\",\"version\":\"\(version)\",\"types\":[],\"edge_types\":[],"
            + "\"connector\":{\"source\":\"\(name)\",\"source_name\":\"\(title)\",\"source_mark\":null,"
            + "\"kinds\":[\(kindsJSON.joined(separator: ","))],\"settings\":[]},"
            + "\"connector_host\":\(hosted ? "\"\(F.studioID)\"" : "null"),"
            + "\"fingerprint\":\"\(String(repeating: "ab", count: 32))\",\"installed_at\":\"2026-12-01T10:00:00Z\","
            + "\"installed_by\":null,\"updated_at\":\"2026-12-01T10:00:00Z\"}"
    }

    static func registrationID(_ index: Int) -> String { "0190a1b2-c3d4-7e5f-8a9b-00000000000\(index)" }

    func registration(_ index: Int, lastRun: String) -> String {
        let id = Self.registrationID(index)
        return
            "{\"id\":\"\(id)\",\"key_id\":\"key-\(name)\",\"source\":\"\(name)\",\"name\":\"\(title)\",\"description\":null,"
            + "\"registered_at\":\"2026-12-01T10:00:00Z\",\"updated_at\":\"2026-12-01T10:00:00Z\","
            + "\"last_heartbeat_at\":\"2026-12-12T09:00:00Z\",\"read_only_types\":[],\"hold_expires_at\":null,"
            + "\"host_sandbox\":null,\"problems\":{},\"last_run\":{\"id\":\"run-\(name)\",\"connector_id\":\"\(id)\","
            + "\"outcome\":\"\(lastRun)\",\"started_at\":\"2026-12-12T08:59:00Z\",\"finished_at\":\"2026-12-12T09:00:00Z\","
            + "\"summary\":null,\"error\":null,\"reported_at\":\"2026-12-12T09:00:00Z\"}}"
    }
}

private let raindrop = RenderConnector(
    name: "raindrop", title: "Raindrop.io", version: "0.4.2",
    kinds: [
        ("bookmark", "user.bookmark"), ("collection", "raindrop.collection"), ("highlight", "raindrop.highlight"),
        ("permanent_copy", "raindrop.permanent-copy"), ("upload", "raindrop.upload"),
    ], hosted: true)

private let connectors = [
    raindrop,
    RenderConnector(name: "readwise", title: "Readwise", version: "0.3.1", kinds: [], hosted: true),
    RenderConnector(name: "google-calendar", title: "Google Calendar", version: "0.1.6", kinds: [], hosted: false),
    RenderConnector(name: "todoist", title: "Todoist", version: "0.2.0", kinds: [], hosted: true),
    RenderConnector(name: "rss", title: "RSS", version: "0.0.14", kinds: [], hosted: true),
]

private let tickets = F.plugin(
    "tickets", title: "Tickets", version: "0.0.14",
    types: ["tickets.ticket", "tickets.epic", "tickets.project", "tickets.decision", "tickets.note"])

private let published = [
    F.Published(
        name: "apple-reminders", title: "Apple Reminders", version: "0.0.32", marfa: "0.0.100", hasConnector: true),
    F.Published(name: "github", title: "GitHub", version: "0.0.32", marfa: "0.0.100", hasConnector: true),
    F.Published(name: "readwise", title: "Readwise", version: "0.3.2", marfa: "0.0.100", hasConnector: true),
    F.Published(name: "raindrop", title: "Raindrop.io", version: "0.4.2", marfa: "0.0.100", hasConnector: true),
    F.Published(name: "notices", title: "Notices", version: "0.0.32", marfa: "0.0.92", hasConnector: false),
    F.Published(name: "tickets", title: "Tickets", version: "0.0.14", marfa: "0.0.92", hasConnector: false),
    F.Published(name: "calendar", title: "Calendar", version: "0.1.0", marfa: "0.0.200", hasConnector: false),
]

private let raindropSettings =
    "{\"plugin\":\"raindrop\",\"missing\":[],\"settings\":["
    + "{\"name\":\"token\",\"label\":\"Raindrop token\",\"kind\":\"text\",\"required\":true,\"secret\":true,"
    + "\"set\":true,\"value\":null,\"default\":null},"
    + "{\"name\":\"signing_key\",\"label\":\"Signing key\",\"kind\":\"text\",\"required\":false,\"secret\":true,"
    + "\"multiline\":true,\"set\":true,\"value\":null,\"default\":null},"
    + "{\"name\":\"old_token\",\"label\":\"Earlier token\",\"kind\":\"text\",\"required\":false,\"secret\":true,"
    + "\"set\":false,\"unreadable\":true,\"value\":null,\"default\":null},"
    + "{\"name\":\"notes\",\"label\":\"Notes\",\"kind\":\"text\",\"required\":false,\"secret\":false,"
    + "\"multiline\":true,\"set\":true,\"value\":\"First line\\nSecond line\\nThird line\",\"default\":null},"
    + "{\"name\":\"read_only\",\"label\":\"Read only\",\"description\":\"Never change anything in Raindrop.io.\","
    + "\"kind\":\"boolean\",\"required\":false,\"secret\":false,\"set\":false,\"value\":false,\"default\":false},"
    + "{\"name\":\"page_size\",\"label\":\"Records read at a time\",\"kind\":\"number\",\"required\":false,"
    + "\"secret\":false,\"set\":true,\"value\":20,\"default\":50},"
    + "{\"name\":\"collection\",\"label\":\"Collection\",\"kind\":\"text\",\"required\":false,"
    + "\"secret\":false,\"set\":false,\"value\":\"All bookmarks\",\"default\":\"All bookmarks\"},"
    + "{\"name\":\"order\",\"label\":\"Order\",\"kind\":\"choice\",\"choices\":[\"Newest first\",\"Oldest first\"],"
    + "\"required\":false,\"secret\":false,\"set\":true,\"value\":\"Oldest first\",\"default\":\"Newest first\"}]}"

private let raindropMapping =
    "{\"version\":1,\"rewrites\":[],\"kinds\":{"
    + "\"bookmark\":{\"enabled\":true,\"target_type\":\"user.bookmark\",\"tier\":\"feed\"},"
    + "\"collection\":{\"enabled\":true,\"target_type\":\"raindrop.collection\",\"tier\":\"feed\"},"
    + "\"highlight\":{\"enabled\":true,\"target_type\":\"raindrop.highlight\",\"tier\":\"feed\"},"
    + "\"permanent_copy\":{\"enabled\":true,\"target_type\":\"raindrop.permanent-copy\",\"tier\":\"feed\"},"
    + "\"upload\":{\"enabled\":false,\"target_type\":\"raindrop.upload\",\"tier\":\"feed\"}}}"

private let renderTypes = [
    ItemType(id: "user.bookmark", label: "Bookmark", origin: .registered),
    ItemType(id: "raindrop.collection", label: "Raindrop Collection", origin: .plugin),
    ItemType(id: "raindrop.highlight", label: "Raindrop Highlight", origin: .plugin),
    ItemType(id: "raindrop.permanent-copy", label: "Raindrop Permanent Copy", origin: .plugin),
    ItemType(id: "raindrop.upload", label: "Raindrop Upload", origin: .plugin),
]

/// Answers as a Marfa with five connectors on one host and a type family, and as the published plugin list.
private func answer(_ request: ScriptedMarfa.Request) -> ScriptedMarfa.Reply {
    switch (request.method, request.path) {
    case ("GET", "/overview"): return .ok(F.overview(release: "0.0.141"))
    case ("GET", "/plugins"): return .ok(F.list(connectors.map(\.plugin) + [tickets]))
    case ("GET", "/connectors"):
        let registrations = connectors.enumerated().map { $1.registration($0, lastRun: "succeeded") }
        return .ok("{\"data\":[\(registrations.joined(separator: ","))]}")
    case ("GET", "/connector-hosts"):
        let hosted = connectors.filter(\.hosted).map { ($0.name, true) }
        return .ok(F.hosts([F.host(F.studioID, name: "Mac mini", connectors: hosted)]))
    case ("GET", let path) where path.hasPrefix("/plugins/") && path.hasSuffix("/connector"):
        let name = path.split(separator: "/")[1]
        let index = connectors.firstIndex { $0.name == name }
        return .ok(
            F.control(String(name), paused: name == "rss", registration: index.map(RenderConnector.registrationID)))
    case ("GET", let path) where path.hasPrefix("/connectors/"):
        let id = path.dropFirst("/connectors/".count)
        guard let index = connectors.indices.first(where: { RenderConnector.registrationID($0) == id }) else { break }
        return .ok(connectors[index].registration(index, lastRun: "succeeded"))
    case ("GET", "/plugins/raindrop/connector/settings"): return .ok(raindropSettings)
    case ("GET", let path) where path.hasSuffix("/connector/sign-in"):
        return .refusal(409, "connector_sign_in_not_declared")
    case ("GET", "/plugins/raindrop/connector/mapping"): return .ok(raindropMapping)
    case ("POST", "/plugins"): return .refusal(409, "type_exists", "A type named common.notices is already here.")
    default: break
    }
    return F.released(published, at: request.path) ?? .refusal(404, "not_found")
}

private let thisMacID = "0190a1b2-c3d4-7e5f-8a9b-0c1d2e3f4a5d"
private let rssRegistration = "0190a1b2-c3d4-7e5f-8a9b-0c1d2e3f4a60"
private let githubRegistration = "0190a1b2-c3d4-7e5f-8a9b-0c1d2e3f4a61"

/// A time `minutes` before now, as the Marfa writes one.
private func ago(_ minutes: Int) -> String {
    ISO8601DateFormatter().string(from: Date.now.addingTimeInterval(TimeInterval(-60 * minutes)))
}

/// A Marfa where RSS has just been installed, on a Mac whose connector host runs: where RSS runs, whether its feeds are
/// filled in, whether a run was asked for, and the runs it reported, as each step of the path leaves them.
private final class RSSPath: Sendable {
    struct Step {
        var host: String?
        var feedsSet = false
        var runAsked: String?
        var runs: [String] = []
    }

    let step = Mutex(Step())

    private let published = [
        F.Published(name: "rss", title: "RSS", version: "0.0.14", marfa: "0.0.100", hasConnector: true),
        F.Published(name: "github", title: "GitHub", version: "0.0.32", marfa: "0.0.100", hasConnector: true),
        F.Published(name: "readwise", title: "Readwise", version: "0.3.1", marfa: "0.0.100", hasConnector: true),
        F.Published(
            name: "apple-reminders", title: "Apple Reminders", version: "0.0.32", marfa: "0.0.100",
            hasConnector: true),
        F.Published(name: "tickets", title: "Tickets", version: "0.0.14", marfa: "0.0.92", hasConnector: false),
        F.Published(name: "notices", title: "Notices", version: "0.0.32", marfa: "0.0.92", hasConnector: false),
    ]

    func answer(_ request: ScriptedMarfa.Request) -> ScriptedMarfa.Reply {
        let now = step.withLock { $0 }
        switch (request.method, request.path) {
        case ("GET", "/overview"): return .ok(F.overview(release: "0.0.141"))
        case ("GET", "/plugins"):
            return .ok(
                F.list([
                    F.plugin("rss", title: "RSS", version: "0.0.14", connector: true, host: now.host),
                    F.plugin("github", title: "GitHub", version: "0.0.32", connector: true, host: thisMacID),
                    F.plugin("readwise", title: "Readwise", version: "0.3.1", connector: true, host: F.studioID),
                    F.plugin("tickets", title: "Tickets", version: "0.0.14", types: ["tickets.ticket"]),
                ]))
        case ("GET", "/connectors"):
            return .ok("{\"data\":[\(([github] + (rss(now).map { [$0] } ?? [])).joined(separator: ","))]}")
        case ("GET", "/connectors/\(githubRegistration)"): return .ok(github)
        case ("GET", "/connectors/\(rssRegistration)"):
            guard let rss = rss(now) else { break }
            return .ok(rss)
        case ("GET", "/connector-hosts"):
            let onThisMac = [("github", false)] + (now.host == thisMacID ? [("rss", false)] : [])
            return .ok(
                F.hosts([
                    F.host(thisMacID, name: "MacBook Pro", connectors: onThisMac),
                    F.host(F.studioID, name: "Mac mini", connectors: [("readwise", true)]),
                ]))
        case ("GET", "/plugins/rss/connector"):
            return .ok(
                F.control(
                    "rss", paused: false, host: now.host, runAsked: now.runAsked,
                    registration: now.runs.isEmpty ? nil : rssRegistration))
        case ("GET", "/plugins/github/connector"):
            return .ok(F.control("github", paused: false, host: thisMacID, registration: githubRegistration))
        case ("GET", let path) where path.hasPrefix("/plugins/") && path.hasSuffix("/connector"):
            return .ok(F.control(String(path.split(separator: "/")[1]), paused: false, host: F.studioID))
        case ("GET", "/plugins/rss/connector/settings"):
            return .ok(
                "{\"plugin\":\"rss\",\"missing\":\(now.feedsSet ? "[]" : "[\"feeds\"]"),\"settings\":["
                    + "{\"name\":\"feeds\",\"label\":\"Feeds\",\"kind\":\"text\",\"required\":true,"
                    + "\"secret\":true,\"multiline\":true,\"set\":\(now.feedsSet),\"value\":null,\"default\":null}]}")
        case ("GET", let path) where path.hasSuffix("/connector/sign-in"):
            return .refusal(409, "connector_sign_in_not_declared")
        case ("GET", "/plugins/rss/connector/mapping"):
            return .ok(
                "{\"version\":1,\"rewrites\":[],\"kinds\":{"
                    + "\"bookmark\":{\"enabled\":true,\"target_type\":\"user.bookmark\",\"tier\":\"feed\"}}}")
        case ("GET", "/connectors/\(rssRegistration)/runs"):
            let limit = URLComponents(string: "?" + request.query)?.queryItems?.first { $0.name == "limit" }?.value
            let shown = min(now.runs.count, limit.flatMap { Int($0) } ?? 50)
            let next = shown < now.runs.count ? "\"\(shown)\"" : "null"
            return .ok("{\"data\":[\(now.runs.prefix(shown).joined(separator: ","))],\"next_cursor\":\(next)}")
        default: break
        }
        return F.released(published, at: request.path) ?? .refusal(404, "not_found")
    }

    private let github = F.registration(
        githubRegistration, source: "github", lastRun: F.run("github-run", connector: "github", finished: ago(42)))

    /// RSS's registration once it has reported a run.
    private func rss(_ now: Step) -> String? {
        now.runs.first.map { F.registration(rssRegistration, source: "rss", lastRun: $0) }
    }
}

/// A Marfa where Apple Reminders has just been installed: where it runs, whether it holds the bridge's key, whether a
/// run was asked for, and the runs it reported.
private final class RemindersPath: Sendable {
    struct Step {
        var host: String?
        var keySet = false
        var runAsked: String?
        var runs: [String] = []
    }

    static let registration = "0190a1b2-c3d4-7e5f-8a9b-0c1d2e3f4a62"
    let step = Mutex(Step())

    func answer(_ request: ScriptedMarfa.Request) -> ScriptedMarfa.Reply {
        let now = step.withLock { $0 }
        switch (request.method, request.path) {
        case ("GET", "/overview"): return .ok(F.overview(release: "0.0.141"))
        case ("GET", "/plugins"):
            return .ok(
                F.list([
                    F.plugin(
                        "apple-reminders", title: "Apple Reminders", version: "0.0.32", connector: true,
                        host: now.host, kinds: ["reminder", "list"])
                ]))
        case ("GET", "/connectors"):
            return .ok("{\"data\":[\(registration(now) ?? "")]}")
        case ("GET", "/connectors/\(Self.registration)"):
            guard let registration = registration(now) else { break }
            return .ok(registration)
        case ("GET", "/connector-hosts"):
            let runs = [("apple-reminders", now.keySet)]
            return .ok(
                F.hosts([
                    F.host(thisMacID, name: "MacBook Pro", connectors: now.host == thisMacID ? runs : []),
                    F.host(F.studioID, name: "Mac mini", connectors: now.host == F.studioID ? runs : []),
                ]))
        case ("GET", "/plugins/apple-reminders/connector"):
            return .ok(
                F.control(
                    "apple-reminders", paused: false, host: now.host, runAsked: now.runAsked,
                    registration: now.runs.isEmpty ? nil : Self.registration))
        case ("GET", "/plugins/apple-reminders/connector/settings"):
            return .ok(
                """
                {"plugin":"apple-reminders","missing":\(now.keySet ? "[]" : "[\"apple_bridge_key\"]"),"settings":[
                 {"name":"apple_bridge_key","label":"Apple bridge key","kind":"text","required":true,"secret":true,\
                "set":\(now.keySet),"value":null,"default":null},
                 {"name":"apple_bridge_port","label":"Apple bridge port","kind":"number","required":false,\
                "secret":false,"set":false,"value":null,"default":47219},
                 {"name":"apple_reminders_read_only","label":"Keep Reminders read only","kind":"boolean",\
                "required":false,"secret":false,"set":false,"value":null,"default":false},
                 {"name":"apple_reminders_new_list","label":"List for new reminders, by id or exact name",\
                "kind":"text","required":false,"secret":false,"set":false,"value":null,"default":null}]}
                """)
        case ("GET", "/plugins/apple-reminders/connector/sign-in"):
            return .refusal(409, "connector_sign_in_not_declared")
        case ("GET", "/plugins/apple-reminders/connector/mapping"):
            return .ok(
                "{\"version\":1,\"rewrites\":[],\"kinds\":{"
                    + "\"reminder\":{\"enabled\":true,\"target_type\":\"user.reminder\",\"tier\":\"feed\"},"
                    + "\"list\":{\"enabled\":true,\"target_type\":\"user.list\",\"tier\":\"feed\"}}}")
        case ("GET", "/connectors/\(Self.registration)/runs"):
            return .ok("{\"data\":[\(now.runs.joined(separator: ","))],\"next_cursor\":null}")
        default: break
        }
        return .refusal(404, "not_found")
    }

    /// Apple Reminders' registration once it has reported a run.
    private func registration(_ now: Step) -> String? {
        now.runs.first.map { F.registration(Self.registration, source: "apple-reminders", lastRun: $0) }
    }
}

/// Draws the Plugins, Browse Plugins, a plugin's and the Hosts pages with a made-up Marfa to pictures, beside their
/// frames Y-Plugins, Y2b-Browse-Plugins, Y2c-Browse-Plugins-Search, K19-Plugin and Y-Hosts, and the paths of RSS and
/// Apple Reminders from install to running.
///
/// It runs only when `OWNER_PAGES_RENDER_DIR` names a folder to write to.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["OWNER_PAGES_RENDER_DIR"] != nil))
@MainActor struct PluginPagesRenderTests {
    private static let size = NSSize(width: 1000, height: 1100)

    @Test(arguments: [ColorScheme.light, .dark])
    func drawsThePluginAndHostPages(colorScheme: ColorScheme) async throws {
        let folder = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["OWNER_PAGES_RENDER_DIR"]))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = colorScheme == .dark ? "dark" : "light"
        let scripted = try await ScriptedMarfa.start(handler: answer)
        defer { scripted.stop() }
        let surface = try surface(scripted)
        let plugins = surface.models.plugins
        let hosts = surface.models.connectors

        await plugins.reload()
        await hosts.reload()
        await hosts.reloadControls(for: connectors.map(\.name))
        try draw(surface, "Y2-Plugins", folder, name, colorScheme)

        surface.pluginsPlace = .browse
        if let notices = plugins.index.first(where: { $0.name == "notices" }) {
            await plugins.install(notices, confirmingWith: nil)
        }
        try draw(surface, "Y2b-Browse-Plugins", folder, name, colorScheme)
        surface.pluginSearch = "re"
        try draw(surface, "Y2c-Browse-Plugins-Search", folder, name, colorScheme)
        for (status, page) in [(404, "Y2d-Browse-Plugins-Unproven"), (403, "Y2e-Browse-Plugins-Proof-Unavailable")] {
            let scripted = try await ScriptedMarfa.start {
                $0.path == F.releaseProof ? .status(status, "") : answer($0)
            }
            defer { scripted.stop() }
            let surface = try self.surface(scripted)
            await surface.models.plugins.reload()
            surface.pluginsPlace = .browse
            try draw(surface, page, folder, name, colorScheme)
        }

        surface.pluginsPlace = .plugin("raindrop")
        await surface.models.types.reload()
        await hosts.model(forPlugin: "raindrop").reload()
        try draw(surface, "K19-Plugin", folder, name, colorScheme)

        try draw(surface.pane(for: .hosts), "Y3-Hosts", folder, name, colorScheme)
    }

    /// RSS from Browse to its first runs, on a Mac whose connector host is linked to this Marfa, with the host's install
    /// under way and failed in place of the step that runs it here.
    @Test(arguments: [ColorScheme.light, .dark])
    func drawsThePathFromInstallToRunning(colorScheme: ColorScheme) async throws {
        let folder = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["OWNER_PAGES_RENDER_DIR"]))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = colorScheme == .dark ? "dark" : "light"
        let path = RSSPath()
        let scripted = try await ScriptedMarfa.start(handler: path.answer)
        defer { scripted.stop() }
        let host = FakeThisMacHost(.linked(thisMacID))
        let surface = try surface(scripted, host: host)
        let connectors = surface.models.connectors
        // A page lets its connector's model go when it disappears, so each read takes the one the next page shows.
        let readAll = {
            await surface.models.plugins.reload()
            await surface.readPluginStandings()
            await connectors.reloadHosts()
            await connectors.model(forPlugin: "rss").reload()
        }

        await readAll()
        try draw(surface, "P1-Plugins-Needs-You", folder, name, colorScheme)
        surface.pluginsPlace = .browse
        try draw(surface, "P2-Browse-Set-Up", folder, name, colorScheme)
        try draw(surface.pane(for: .hosts), "P3-Hosts-This-Mac", folder, name, colorScheme)

        surface.pluginsPlace = .plugin("rss")
        try draw(surface, "P4-RSS-Start", folder, name, colorScheme)
        host.state = .installing
        try draw(surface, "P5-RSS-Installing-Host", folder, name, colorScheme)
        host.state = .installFailed
        host.needs[nil] = ThisMacNeed(
            .whereItRuns, words: "The connector host couldn’t be installed. The log says why.")
        try draw(surface, "P6-RSS-Host-Failed", folder, name, colorScheme)
        host.state = .failed(ThisMacHostFailure(hasLog: true, canTryAgain: false))
        host.needs[nil] = ThisMacNeed(
            .whereItRuns,
            words: "The connector host wasn’t installed, because the check of who made this release failed. If "
                + "there’s an update to Marfa Browser, installing it and then trying again may help.")
        try draw(surface, "P6b-RSS-Host-Proof-Failed", folder, name, colorScheme)
        host.state = .installFailed
        host.needs[nil] = ThisMacNeed(
            .whereItRuns,
            words: "The connector host wasn’t installed, because your Marfa still lists the one from the last install. "
                + "The Marfa isn’t answering.")
        try draw(surface, "P6c-RSS-Host-Still-Listed", folder, name, colorScheme)

        host.state = .linked(thisMacID)
        host.needs = [:]
        path.step.withLock { $0.host = thisMacID }
        await readAll()
        try draw(surface, "P7-RSS-On-This-Mac", folder, name, colorScheme)

        path.step.withLock {
            $0.feedsSet = true
            $0.runAsked = ago(0)
        }
        await readAll()
        try draw(surface, "P8-RSS-Waiting", folder, name, colorScheme)

        path.step.withLock {
            $0.runAsked = nil
            $0.runs = (0..<8).map { index in
                F.run(
                    "rss-\(index)", connector: rssRegistration, outcome: index == 2 ? "failed" : "succeeded",
                    finished: ago(15 * index + 1), summary: index == 2 ? nil : "\(12 - index) new entries.",
                    error: index == 2 ? "Feed at example.com answered 503." : nil)
            }
        }
        await readAll()
        try draw(surface, "P9-RSS-Runs", folder, name, colorScheme)
        path.step.withLock { $0.runAsked = ago(0) }
        await readAll()
        try draw(surface, "P10-RSS-Asked-To-Run", folder, name, colorScheme)

        surface.pluginsPlace = .list
        try draw(surface, "P11-Plugins-Running", folder, name, colorScheme)
    }

    /// Apple Reminders from its page to its first runs, on a Mac with no connector host and the Apple bridge off.
    ///
    /// It follows design section 3, with the bridge's faults and a host on another Mac. Setup's `BridgeRenderTests`
    /// draws the walk-through's own steps.
    @Test(arguments: [ColorScheme.light, .dark])
    func drawsTheAppleRemindersPath(colorScheme: ColorScheme) async throws {
        let folder = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["OWNER_PAGES_RENDER_DIR"]))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = colorScheme == .dark ? "dark" : "light"
        let path = RemindersPath()
        let scripted = try await ScriptedMarfa.start(handler: path.answer)
        defer { scripted.stop() }
        let host = FakeThisMacHost()
        let offGrants: [ThisMacBridgeGrant: ThisMacGrantState] = [.fullDiskAccess: .unknown, .appAccess: .unknown]
        let bridge = FakeBridge(.off, standings: ["apple-reminders": .reminders(grants: offGrants, answer: nil)])
        let surface = try surface(scripted, host: host, bridge: bridge)
        let connectors = surface.models.connectors
        let readAll = {
            await surface.models.plugins.reload()
            await surface.readPluginStandings()
            await connectors.reloadHosts()
            await connectors.model(forPlugin: "apple-reminders").reload()
        }
        let frame = { (page: String) in try self.draw(surface, page, folder, name, colorScheme) }

        await readAll()
        surface.pluginsPlace = .plugin("apple-reminders")
        try frame("A1-Reminders-No-Host")
        host.state = .linkedToAnother("mira.marfa.so")
        try frame("A1b-Reminders-Host-Linked-Elsewhere")

        host.state = .linked(thisMacID)
        path.step.withLock { $0.host = thisMacID }
        await readAll()
        try frame("A2-Reminders-Bridge-Off")
        bridge.state = .portInUse(port: 47219, byBridge: false)
        try frame("A3-Reminders-Port-In-Use")
        bridge.state = .portInUse(port: 47219, byBridge: true)
        try frame("A3b-Reminders-Port-Held-By-Bridge")

        bridge.state = .running(port: 47219)
        bridge.standings["apple-reminders"] = .reminders(
            grants: [.fullDiskAccess: .off, .appAccess: .notSetUp],
            answer: .unavailable(.fullDiskAccess, message: "full_disk_access"))
        try frame("A4-Reminders-No-Disk-Access")
        bridge.standings["apple-reminders"] = .reminders(
            grants: [.fullDiskAccess: .on, .appAccess: .notSetUp], answer: .available(changesWait: true))
        try frame("A5-Reminders-Changes-Wait")
        bridge.standings["apple-reminders"] = .reminders()
        try frame("A6-Reminders-Not-Approved")
        path.step.withLock {
            $0.runs = [
                F.run(
                    "reminders-early", connector: RemindersPath.registration, outcome: "failed", finished: ago(1),
                    error: "the connector cannot run with its settings: a required setting is not set: Apple bridge "
                        + "key (apple_bridge_key). Set it with `marfa plugins secret apple-reminders apple_bridge_key`")
            ]
        }
        await readAll()
        try frame("A6b-Reminders-Failed-Before-Approval")

        bridge.standings["apple-reminders"] = .reminders(approval: .approved(.now))
        path.step.withLock {
            $0.keySet = true
            $0.runAsked = ago(0)
            $0.runs = []
        }
        await readAll()
        try frame("A7-Reminders-Waiting")

        path.step.withLock {
            $0.runAsked = nil
            $0.runs = (0..<3).map { index in
                F.run(
                    "reminders-\(index)", connector: RemindersPath.registration, finished: ago(15 * index + 1),
                    summary: "\(4 - index) reminders changed.")
            }
        }
        await readAll()
        try frame("A8-Reminders-Active")
        bridge.standings["apple-reminders"] = .reminders(
            approval: .approved(.now), answer: .unavailable(.noData, message: "store_missing"))
        try frame("A9-Reminders-No-Data")

        path.step.withLock { $0.host = F.studioID }
        await readAll()
        try frame("A10-Reminders-Runs-Elsewhere")
    }

    private func surface(
        _ scripted: ScriptedMarfa, host: FakeThisMacHost = FakeThisMacHost(), bridge: FakeBridge = FakeBridge()
    ) throws -> OwnerSurface {
        OwnerSurface(
            server: try scripted.server(), held: Set(InstancePermission.allCases), scopes: nil,
            instanceID: F.instance, clientID: nil, instanceHost: "mine.test.marfa.so", unsaved: nil,
            navigation: NavigationHub(), sync: RenderSync(state: .connected), types: { renderTypes }, heldTypes: { [] },
            typeCounts: { _ in [:] }, tags: { TagReading(tags: [], completeness: .complete) },
            plugins: try F.catalog(of: scripted), folders: NoFolders(),
            thisMacHost: host, bridge: bridge, signOut: {}, signInAgain: { _ in })
    }

    private func draw(_ surface: OwnerSurface, _ page: String, _ folder: URL, _ name: String, _ scheme: ColorScheme)
        throws
    {
        try draw(surface.pane(for: .plugins), page, folder, name, scheme)
    }

    private func draw(_ view: AnyView, _ page: String, _ folder: URL, _ name: String, _ scheme: ColorScheme) throws {
        try OffscreenRender.writeAtEachTextSize(
            to: folder.appending(path: "\(page)-\(name).png"), in: scheme, size: Self.size
        ) { view.interfaceTextSize($0).background(DesignColor.sheet) }
    }
}
