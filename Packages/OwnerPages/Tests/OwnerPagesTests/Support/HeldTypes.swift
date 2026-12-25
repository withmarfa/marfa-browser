import Foundation
import Marfa
import Synchronization

@testable import OwnerPages

/// The types a Marfa holds, and a copy of them on this Mac that is behind: it keeps the types it started with.
final class HeldTypes: OwnerTypeSource {
    private let marfa: Mutex<[ItemType]>
    private let copy: [ItemType]
    private let isAway = Mutex(false)

    init(_ types: [ItemType]) {
        marfa = Mutex(types)
        copy = types
    }

    /// Changes what the Marfa holds, as another sign-in does.
    func replace(_ types: [ItemType]) { marfa.withLock { $0 = types } }

    /// Makes a read of the types fail as it does when the Marfa can't be reached, or answer again.
    func setAway(_ away: Bool) { isAway.withLock { $0 = away } }

    func itemTypes() async throws -> [ItemType] {
        if isAway.withLock({ $0 }) { throw MarfaError.network(message: "down") }
        return marfa.withLock { $0 }
    }

    func heldItemTypes() async throws -> [ItemType] { copy }

    /// What the Marfa answers `GET /types` with.
    var listing: ScriptedMarfa.Reply {
        .ok(Self.text(["data": marfa.withLock { $0 }.map(Self.json)]))
    }

    /// Answers a call about types as the Marfa does: a change at a revision the type is no longer at is refused, one that
    /// is made gives the type its next revision, and an ID that is taken is not made again.
    func answer(_ request: ScriptedMarfa.Request) -> ScriptedMarfa.Reply {
        let sent = request.json ?? [:]
        let parts = request.path.split(separator: "/")
        return marfa.withLock { held in
            func put(_ type: ItemType, status: Int = 200) -> ScriptedMarfa.Reply {
                held = held.filter { $0.id != type.id } + [type]
                return .status(status, Self.text(Self.json(type)))
            }
            switch (request.method, parts.count) {
            case ("GET", 1): return .ok(Self.text(["data": held.map(Self.json)]))
            case ("POST", 2):
                let type = sent.merging(["version": 1]) { $1 }
                return .ok(Self.text(["type": type, "registered_type": NSNull(), "resolved_type": NSNull()]))
            case ("POST", 1):
                let type = Self.type(from: sent, revision: "made")
                if held.contains(where: { $0.id == type.id }) { return .refusal(409, "type_exists") }
                return put(type, status: 201)
            default:
                guard parts.count > 1, let type = held.first(where: { $0.id == parts[1] }) else {
                    return .refusal(404, "type_not_found")
                }
                let revision = type.revision ?? ""
                if request.method == "GET" { return .ok(Self.text(Self.json(type))) }
                if parts.count == 3 {
                    var json = Self.json(type)
                    json["display_hints"] = sent["icon"].map { ["icon": $0] }
                    return put(Self.type(from: json, revision: revision + "+"))
                }
                if request.method == "DELETE" {
                    held.removeAll { $0.id == type.id }
                    return .ok(#"{"ok":true}"#)
                }
                guard request.method == "PUT", sent["revision"] as? String == revision else {
                    return .refusal(409, "version_conflict", details: #"{"revision":"\#(revision)"}"#)
                }
                return put(Self.type(from: sent, icon: type.icon, revision: revision + "+"))
            }
        }
    }

    private static func type(from json: [String: Any], icon: String? = nil, revision: String) -> ItemType {
        let id = json["id"] as? String ?? ""
        let fields = json["fields"] as? [String: [String: Any]] ?? [:]
        let hints = json["display_hints"] as? [String: Any]
        return ItemType(
            id: id, label: json["label"] as? String, plural: json["plural"] as? String,
            description: json["description"] as? String, revision: revision,
            fields: fields.sorted { $0.key < $1.key }.map { name, field in
                TypeField(
                    name: name, label: field["label"] as? String, type: field["type"] as? String ?? "",
                    declaredBy: id, definition: (try? JSONObject(json: text(field))) ?? [:])
            },
            icon: icon ?? hints?["icon"] as? String,
            feedDays: (json["retention_policy"] as? [String: Any])?["feed_days"] as? Int, origin: .registered)
    }

    private static func json(_ type: ItemType) -> [String: Any] {
        var json: [String: Any] = [
            "id": type.id, "plural": type.plural, "own_roles": [String](), "version": 1, "creatable": true,
            "revision": type.revision ?? "", "provenance": ["origin": "registered"],
            "fields": Dictionary(
                type.fields.map { ($0.name, ["type": $0.type, "label": $0.label, "searchable": false]) },
                uniquingKeysWith: { $1 }),
        ]
        json["label"] = type.label
        json["description"] = type.description
        if let icon = type.icon { json["display_hints"] = ["icon": icon] }
        if let days = type.feedDays { json["retention_policy"] = ["feed_days": days] }
        return json
    }

    private static func text(_ json: [String: Any]) -> String {
        String(decoding: (try? JSONSerialization.data(withJSONObject: json)) ?? Data(), as: UTF8.self)
    }
}
