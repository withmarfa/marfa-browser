import AppKit
import BrowserCore
import BrowserDesign
import Foundation
import Marfa
import MarfaAPI
import MarfaTypes
import SwiftUI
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

    func registration(_ index: Int, lastRun: String) -> String {
        let id = "0190a1b2-c3d4-7e5f-8a9b-00000000000\(index)"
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
    + "\"multiline\":true,\"set\":false,\"value\":null,\"default\":null},"
    + "{\"name\":\"notes\",\"label\":\"Notes\",\"kind\":\"text\",\"required\":false,\"secret\":false,"
    + "\"multiline\":true,\"set\":true,\"value\":\"First line\\nSecond line\\nThird line\",\"default\":null},"
    + "{\"name\":\"read_only\",\"label\":\"Read only\",\"description\":\"Never change anything in Raindrop.io.\","
    + "\"kind\":\"boolean\",\"required\":false,\"secret\":false,\"set\":false,\"value\":false,\"default\":false}]}"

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
        return .ok(F.control(String(name), paused: name == "rss"))
    case ("GET", "/plugins/raindrop/connector/settings"): return .ok(raindropSettings)
    case ("GET", "/plugins/raindrop/connector/mapping"): return .ok(raindropMapping)
    case ("GET", "/release/plugins.json"): return .ok(F.index(published))
    case ("GET", let path) where path.hasPrefix("/release/"):
        let file = path.dropFirst("/release/".count)
        guard let entry = published.first(where: { "\($0.name).plugin.json" == file }) else { break }
        return .ok(entry.bundle)
    case ("POST", "/plugins"): return .refusal(409, "type_exists", "A type named common.notices is already here.")
    default: break
    }
    return .refusal(404, "not_found")
}

/// Draws the Plugins, Browse Plugins, a plugin's and the Hosts pages with a made-up Marfa to pictures, beside their
/// frames Y-Plugins, Y2b-Browse-Plugins, Y2c-Browse-Plugins-Search, K19-Plugin and Y-Hosts.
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
        if let notices = plugins.index.first(where: { $0.name == "notices" }) { await plugins.install(notices) }
        try draw(surface, "Y2b-Browse-Plugins", folder, name, colorScheme)
        surface.pluginSearch = "re"
        try draw(surface, "Y2c-Browse-Plugins-Search", folder, name, colorScheme)

        surface.pluginsPlace = .plugin("raindrop")
        await surface.models.types.reload()
        await hosts.model(forPlugin: "raindrop").reload()
        try draw(surface, "K19-Plugin", folder, name, colorScheme)

        try draw(surface.pane(for: .hosts), "Y3-Hosts", folder, name, colorScheme)
    }

    private func surface(_ scripted: ScriptedMarfa) throws -> OwnerSurface {
        OwnerSurface(
            server: try scripted.server(), held: Set(InstancePermission.allCases), scopes: nil,
            instanceID: F.instance, clientID: nil, instanceHost: "mine.test.marfa.so", unsaved: nil,
            navigation: NavigationHub(), sync: RenderSync(state: .connected), types: { renderTypes },
            typeCounts: { _ in [:] }, tags: { TagReading(tags: [], completeness: .complete) },
            plugins: try PluginRelease(address: scripted.url.absoluteString + "/release"), folders: NoFolders(),
            signOut: {},
            signInAgain: { _ in })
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
