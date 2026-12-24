import Foundation
import Marfa
import MarfaTypes

extension TypesModel {
    struct EditError: Error {}

    /// Makes `edit` on a definition as the Marfa lists it, so everything the edit does not name goes back as it was, with
    /// what the app does not know of.
    static func apply(_ edit: TypeEdit, to definition: inout JSONObject) {
        switch edit {
        case .label(let text): set("label", text, in: &definition)
        case .plural(let text): set("plural", text, in: &definition)
        case .description(let text): set("description", text, in: &definition)
        case .feedDays(let days):
            var policy = definition["retention_policy"]?.object ?? JSONObject()
            // `null` keeps feed items; a type that names no days takes its parent's.
            policy["feed_days"] = days.map { .integer(Int64($0)) } ?? .null
            definition["retention_policy"] = .object(policy)
        case .addField(let field):
            var added: JSONObject = [
                "type": .string(field.kind), "label": .string(field.label), "searchable": .bool(field.isSearchable),
            ]
            if field.isRequired { added["required"] = true }
            if field.kind == "enum" { added["enum_values"] = .array(field.choices.map(JSONValue.string)) }
            var fields = definition["fields"]?.object ?? JSONObject()
            fields[field.name] = .object(added)
            definition["fields"] = .object(fields)
        }
    }

    /// An empty text takes the member away.
    private static func set(_ key: String, _ text: String, in definition: inout JSONObject) {
        definition[key] = text.isEmpty ? nil : .string(text)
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
}
