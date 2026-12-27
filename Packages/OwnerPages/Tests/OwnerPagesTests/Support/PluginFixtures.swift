import CryptoKit
import Foundation
import Marfa
import MarfaAPI
import MarfaTesting
import Testing

/// Plugins, a published release and connector hosts in the Marfa's own shapes, for the scripted Marfa to answer with.
enum PluginFixtures {
    static let instance = "01a1011b-b5e5-7be6-8f3b-77492475b5a4"
    static let studioID = "0190a1b2-c3d4-7e5f-8a9b-0c1d2e3f4a5b"
    static let serverID = "0190a1b2-c3d4-7e5f-8a9b-0c1d2e3f4a5c"

    /// One installed plugin.
    static func plugin(
        _ name: String, title: String, version: String = "1.0.0", connector: Bool = false, host: String? = nil,
        types: [String] = [], edgeTypes: [String] = [], kinds: [String] = ["bookmark"]
    ) -> String {
        let quoted = { (list: [String]) in "[" + list.map { "\"\($0)\"" }.joined(separator: ",") + "]" }
        let connectorJSON =
            connector
            ? "{\"source\":\"\(name)\",\"source_name\":\"\(title)\",\"source_mark\":null,\"kinds\":["
                + kinds.map { "{\"name\":\"\($0)\",\"type\":\"user.\($0)\",\"direction\":\"in\"}" }
                .joined(separator: ",") + "],\"settings\":[]}"
            : "null"
        let hostJSON = host.map { "\"\($0)\"" } ?? "null"
        return
            "{\"name\":\"\(name)\",\"title\":\"\(title)\",\"description\":\"\(title) for Marfa.\",\"mark\":\"lucide:box\","
            + "\"maker\":\"WithMarfa\",\"marfa\":\"0.0.100\",\"version\":\"\(version)\",\"types\":\(quoted(types)),"
            + "\"edge_types\":\(quoted(edgeTypes)),\"connector\":\(connectorJSON),\"connector_host\":\(hostJSON),"
            + "\"fingerprint\":\"\(String(repeating: "ab", count: 32))\",\"installed_at\":\"2026-12-01T10:00:00Z\","
            + "\"installed_by\":null,\"updated_at\":\"2026-12-01T10:00:00Z\"}"
    }

    static func list(_ plugins: [String]) -> String { "{\"data\":[\(plugins.joined(separator: ","))]}" }

    /// What the Marfa answers an install with.
    static func installed(_ name: String, title: String, version: String, outcome: String = "installed") -> String {
        let body = plugin(name, title: title, version: version)
        return String(body.dropLast()) + ",\"outcome\":\"\(outcome)\"}"
    }

    static func overview(release: String) -> String {
        "{\"instance\":{\"name\":\"Mine\",\"version\":\"\(release)\"},"
            + "\"credential\":{\"kind\":\"owner\",\"permissions\":[\"instance.read\"]},\"total\":3}"
    }

    /// A plugin of a published release: its bundle's bytes and its entry in the index.
    struct Published {
        let name: String
        let title: String
        let version: String
        let marfa: String
        let hasConnector: Bool

        var bundle: String {
            "{\"name\":\"\(name)\",\"title\":\"\(title)\",\"description\":\"\(title) for Marfa.\","
                + "\"mark\":\"lucide:box\",\"maker\":\"WithMarfa\",\"marfa\":\"\(marfa)\",\"version\":\"\(version)\","
                + "\"types\":[{\"id\":\"common.\(name)\"}],\"edge_types\":[]}"
        }

        var entry: String {
            let digest = SHA256.hash(data: Data(bundle.utf8)).map { String(format: "%02x", $0) }.joined()
            return
                "{\"name\":\"\(name)\",\"title\":\"\(title)\",\"description\":\"\(title) for Marfa.\","
                + "\"mark\":\"lucide:box\",\"maker\":\"WithMarfa\",\"marfa\":\"\(marfa)\",\"version\":\"\(version)\","
                + "\"has_connector\":\(hasConnector),\"bundle\":\"\(name).plugin.json\",\"sha256\":\"\(digest)\"}"
        }
    }

    /// Where the scripted Marfa serves a published release, whose address names its version.
    static let release = "/release/v0.0.43"
    static let releaseProof = "\(release)/attestation.sigstore.json"

    /// What a release of `plugins` serves at `path`, or `nil` for a file it does not hold.
    static func released(_ plugins: [Published], at path: String) -> ScriptedMarfa.Reply? {
        guard path.hasPrefix("\(release)/") else { return nil }
        switch path.dropFirst(release.count + 1) {
        case "plugins.json":
            return .ok("{\"format\":1,\"plugins\":[\(plugins.map(\.entry).joined(separator: ","))]}")
        case "attestation.sigstore.json": return .ok("{}")
        case let file: return plugins.first { "\($0.name).plugin.json" == file }.map { .ok($0.bundle) }
        }
    }

    /// The release `scripted` serves, read without checking that its proof holds.
    static func catalog(of scripted: ScriptedMarfa) throws -> PluginRelease {
        try .acceptingAnyProof(at: scripted.url.absoluteString + release)
    }

    /// One connector host, with the connectors on it as (plugin, key minted).
    static func host(
        _ id: String, name: String, linked: Bool = true, connectors: [(String, Bool)] = []
    ) -> String {
        let on = connectors.map { "{\"plugin\":\"\($0.0)\",\"version\":\"1.0.0\",\"key_minted\":\($0.1)}" }
        return
            "{\"id\":\"\(id)\",\"name\":\"\(name)\",\"created_at\":\"2026-12-01T10:00:00Z\","
            + "\"updated_at\":\"2026-12-01T10:00:00Z\",\"last_seen_at\":\"2026-12-12T09:16:00Z\","
            + "\"linked\":\(linked),\"link_expires_at\":null,\"connectors\":[\(on.joined(separator: ","))]}"
    }

    static func hosts(_ hosts: [String]) -> String { "{\"data\":[\(hosts.joined(separator: ","))]}" }

    /// A connector's controls; `runAsked` is when the owner asked it to run, until that run is reported, and
    /// `registration` the one its current key made.
    static func control(
        _ plugin: String, paused: Bool, host: String? = nil, runAsked: String? = nil, registration: String? = nil
    ) -> String {
        let quoted = { (text: String?) in text.map { "\"\($0)\"" } ?? "null" }
        return
            "{\"plugin\":\"\(plugin)\",\"source\":\"\(plugin)\",\"host\":\(quoted(host)),"
            + "\"registration\":\(quoted(registration)),"
            + "\"paused\":\(paused),\"run_requested_at\":\(quoted(runAsked)),\"mapping_version\":1,\"rewrites\":0,"
            + "\"previews\":0,\"run_every_minutes\":15,\"run_every_minutes_default\":15,\"run_every_minutes_set\":null}"
    }

    /// One run a connector reported, finished at `finished`.
    static func run(
        _ id: String, connector: String, outcome: String = "succeeded", finished: String = "2026-12-12T09:00:00Z",
        summary: String? = nil, error: String? = nil
    ) -> String {
        let quoted = { (text: String?) in text.map { "\"\($0)\"" } ?? "null" }
        return
            "{\"id\":\"\(id)\",\"connector_id\":\"\(connector)\",\"outcome\":\"\(outcome)\","
            + "\"started_at\":\"2026-12-12T08:59:00Z\",\"finished_at\":\"\(finished)\",\"summary\":\(quoted(summary)),"
            + "\"error\":\(quoted(error)),\"reported_at\":\"\(finished)\"}"
    }

    /// The registration a connector's host made for `source`, with its last run and the problems it reports.
    static func registration(
        _ id: String, source: String, lastRun: String? = nil, problems: [String: String] = [:]
    ) -> String {
        let reported = problems.map { "\"\($0.key)\":\"\($0.value)\"" }.joined(separator: ",")
        return
            "{\"id\":\"\(id)\",\"key_id\":\"key-\(source)\",\"source\":\"\(source)\",\"name\":\"\(source)\","
            + "\"description\":null,\"registered_at\":\"2026-12-01T10:00:00Z\",\"updated_at\":\"2026-12-01T10:00:00Z\","
            + "\"last_heartbeat_at\":\"2026-12-12T09:00:00Z\",\"read_only_types\":[],\"hold_expires_at\":null,"
            + "\"host_sandbox\":null,\"problems\":{\(reported)},\"last_run\":\(lastRun ?? "null")}"
    }

    /// What `read` makes of `json` as the Marfa's answer, through marfa-swift's own decoding.
    static func decoded<Value: Sendable>(
        _ json: String, _ read: @Sendable (Server) async throws -> Value
    ) async throws -> Value {
        let scripted = try await ScriptedMarfa.start { _ in .ok(json) }
        defer { scripted.stop() }
        return try await read(try scripted.server())
    }

    /// One installed plugin as marfa-swift reads it.
    static func decodedPlugin(_ json: String) async throws -> Plugin {
        try #require(try await decoded(list([json])) { try await $0.plugins() }.first)
    }

    /// Apple Reminders' settings as the Marfa answers them, with its key set or not, and with the port setting only
    /// an older release declares when `port` holds one.
    static func remindersSettings(keySet: Bool, port: Int? = nil) -> String {
        """
        {"plugin":"apple-reminders","missing":\(keySet ? "[]" : "[\"apple_bridge_key\"]"),"settings":[
         {"name":"apple_bridge_key","label":"Bridge key","kind":"text","required":true,"secret":true,"set":\(keySet),"value":null,"default":null},
         \(port.map { #"{"name":"apple_bridge_port","label":"Bridge port","kind":"number","required":false,"secret":false,"set":true,"value":\#($0),"default":47219},"# } ?? "")
         {"name":"apple_reminders_read_only","label":"Read only","kind":"boolean","required":false,"secret":false,"set":false,"value":null,"default":false}]}
        """
    }

    /// Apple Reminders' settings as marfa-swift reads them.
    static func decodedRemindersSettings(keySet: Bool) async throws -> ConnectorSettings {
        try await decoded(remindersSettings(keySet: keySet)) {
            try await $0.connectorSettings(ofPlugin: "apple-reminders")
        }
    }
}
