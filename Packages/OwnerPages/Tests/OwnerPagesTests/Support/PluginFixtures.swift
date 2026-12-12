import CryptoKit
import Foundation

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

    static func index(_ plugins: [Published]) -> String {
        "{\"format\":1,\"plugins\":[\(plugins.map(\.entry).joined(separator: ","))]}"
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

    static func control(_ plugin: String, paused: Bool) -> String {
        "{\"plugin\":\"\(plugin)\",\"source\":\"\(plugin)\",\"host\":null,\"registration\":null,\"paused\":\(paused),"
            + "\"mapping_version\":1,\"rewrites\":0,\"previews\":0,\"run_every_minutes\":15,"
            + "\"run_every_minutes_default\":15,\"run_every_minutes_set\":null}"
    }
}
