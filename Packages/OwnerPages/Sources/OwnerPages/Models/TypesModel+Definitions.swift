import Foundation
import Marfa
import MarfaTypes

/// The edits made on a definition as the Marfa wrote it, so what the app does not know of the definition goes back unchanged.
extension TypesModel {
    struct EditError: Error {}

    static func apply(
        _ edits: [TypeEdit], to definition: Components.Schemas.TypeDefinitionUpdate, revision: String?
    ) throws -> Components.Schemas.TypeDefinitionUpdate {
        let data = try JSONEncoder().encode(definition)
        guard var object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw EditError() }
        for edit in edits { try apply(edit, to: &object) }
        // The revision the page read, so a type another sign-in changed since is refused and never overwritten.
        if let revision { object["revision"] = revision } else { object.removeValue(forKey: "revision") }
        let edited = try JSONSerialization.data(withJSONObject: object)
        return try JSONDecoder().decode(Components.Schemas.TypeDefinitionUpdate.self, from: edited)
    }

    static func input(from update: Components.Schemas.TypeDefinitionUpdate) throws
        -> Components.Schemas.TypeDefinitionInput
    {
        let data = try JSONEncoder().encode(update)
        guard var object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw EditError() }
        for key in ["revision", "provenance", "ancestor_guidance", "creatable"] { object.removeValue(forKey: key) }
        return try JSONDecoder().decode(
            Components.Schemas.TypeDefinitionInput.self, from: JSONSerialization.data(withJSONObject: object))
    }

    static func definition(of new: NewType) throws -> Components.Schemas.TypeDefinitionInput {
        let name = new.name
        guard !name.isEmpty,
            name.allSatisfy({ $0.isASCII && ($0.isLowercase || $0.isNumber || $0 == "." || $0 == "_") }),
            !name.hasPrefix("."), !name.hasSuffix(".")
        else { throw EditError() }
        var object: [String: Any] = ["id": new.id, "label": new.label, "fields": [String: Any]()]
        if !new.plural.isEmpty { object["plural"] = new.plural }
        if let parent = new.parent { object["parent"] = parent }
        if let icon = new.icon { object["display_hints"] = ["icon": icon] }
        return try JSONDecoder().decode(
            Components.Schemas.TypeDefinitionInput.self, from: JSONSerialization.data(withJSONObject: object))
    }

    private static func apply(_ edit: TypeEdit, to object: inout [String: Any]) throws {
        switch edit {
        case .label(let text): set("label", text, in: &object)
        case .plural(let text): set("plural", text, in: &object)
        case .description(let text): set("description", text, in: &object)
        case .guidance(let text): set("guidance", text, in: &object)
        case .feedDays(let days):
            var policy = object["retention_policy"] as? [String: Any] ?? [:]
            if let days { policy["feed_days"] = days } else { policy.removeValue(forKey: "feed_days") }
            if policy.isEmpty {
                object.removeValue(forKey: "retention_policy")
            } else {
                object["retention_policy"] = policy
            }
        case .addField(let field):
            var fields = object["fields"] as? [String: Any] ?? [:]
            guard fields[field.name] == nil else { throw EditError() }
            var definition: [String: Any] = [
                "type": field.kind, "label": field.label, "searchable": field.isSearchable,
            ]
            if field.isRequired { definition["required"] = true }
            if field.kind == "enum" { definition["enum_values"] = field.choices }
            fields[field.name] = definition
            object["fields"] = fields
        case .removeField(let name):
            var fields = object["fields"] as? [String: Any] ?? [:]
            guard fields.removeValue(forKey: name) != nil else { throw EditError() }
            object["fields"] = fields
        case .changeField(let name, let change):
            var fields = object["fields"] as? [String: Any] ?? [:]
            guard var field = fields[name] as? [String: Any] else { throw EditError() }
            if let label = change.label { field["label"] = label }
            if let description = change.description { set("description", description, in: &field) }
            if let searchable = change.isSearchable { field["searchable"] = searchable }
            if let maxLength = change.maxLength { field["max_length"] = maxLength }
            fields[name] = field
            object["fields"] = fields
        case .statusWords(let name, let words):
            var fields = object["fields"] as? [String: Any] ?? [:]
            guard var field = fields[name] as? [String: Any] else { throw EditError() }
            field["status_values"] = words.map { word -> [String: Any] in
                var entry: [String: Any] = ["value": word.value, "group": word.group.wire]
                if let meaning = word.meaning, !meaning.isEmpty { entry["description"] = meaning }
                return entry
            }
            fields[name] = field
            object["fields"] = fields
        }
    }

    /// An empty text takes the member away.
    private static func set(_ key: String, _ text: String, in object: inout [String: Any]) {
        if text.isEmpty { object.removeValue(forKey: key) } else { object[key] = text }
    }
}

extension StatusGroup {
    fileprivate var wire: String {
        switch self {
        case .notStarted: "not_started"
        case .inProgress: "in_progress"
        case .completed: "completed"
        case .canceled: "canceled"
        }
    }
}
