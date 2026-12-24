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
            var fields = definition["fields"]?.object ?? JSONObject()
            fields[field.name] = .object(field.definition)
            definition["fields"] = .object(fields)
        }
    }

    /// An empty text takes the member away.
    private static func set(_ key: String, _ text: String, in definition: inout JSONObject) {
        definition[key] = text.isEmpty ? nil : .string(text)
    }

    static func definition(of new: NewType) throws -> Components.Schemas.TypeDefinitionInput {
        guard NewTypeDraft.isValidName(new.name) else { throw EditError() }
        var object: [String: Any] = ["id": new.id, "label": new.label, "fields": [String: Any]()]
        if !new.plural.isEmpty { object["plural"] = new.plural }
        if let parent = new.parent { object["parent"] = parent }
        if let icon = new.icon { object["display_hints"] = ["icon": icon] }
        return try JSONDecoder().decode(
            Components.Schemas.TypeDefinitionInput.self, from: JSONSerialization.data(withJSONObject: object))
    }

    /// The type the Marfa answered: `held` with the edits made to it.
    ///
    /// An answer to a change leaves out what the type takes from its parent, so the fields, feed days and icon come from the
    /// caller.
    static func type(
        _ held: ItemType, with edits: [TypeEdit] = [], icon: String?,
        answered answer: Components.Schemas.RegisteredType
    ) -> ItemType {
        let (type, id) = (answer.value1, held.id)
        var fields = held.fields
        var feedDays = held.feedDays
        for edit in edits {
            switch edit {
            case .feedDays(let days): feedDays = days
            case .addField(let field):
                fields.append(
                    TypeField(
                        name: field.name, label: field.label, type: field.kind, required: field.isRequired,
                        declaredBy: id, definition: field.definition))
            case .label, .plural, .description: break
            }
        }
        return ItemType(
            id: id, label: type.label, plural: answer.value2.plural, description: type.description, parent: type.parent,
            version: Int64(type.version), revision: answer.value2.revision, fields: fields.sorted { $0.name < $1.name },
            tables: held.tables, titleField: held.titleField, bodyField: held.bodyField,
            nameFromBody: held.nameFromBody, icon: icon, linkField: held.linkField, roles: held.roles,
            feedDays: feedDays, origin: held.origin, plugin: held.plugin, creatable: answer.value2.creatable)
    }

    /// Whether two answers for a type, each with what it takes from the types above it, are the same apart from the icon and the
    /// revision.
    static func differOnlyInIcon(
        _ one: Components.Schemas.RegisteredType, _ other: Components.Schemas.RegisteredType
    ) -> Bool {
        func rest(_ type: Components.Schemas.RegisteredType) -> Components.Schemas.RegisteredType {
            var type = type
            var hints = type.value1.displayHints ?? .init()
            hints.icon = nil
            type.value1.displayHints = hints
            type.value2.revision = ""
            return type
        }
        return rest(one) == rest(other)
    }
}

extension TypeEdit {
    /// Whether the type is as this edit leaves it.
    func isMade(on type: ItemType) -> Bool {
        switch self {
        case .label(let text): (type.label ?? "") == text
        // With no plural of its own, a type shows one made from its label.
        case .plural(let text): type.plural == ItemType(id: type.id, label: type.label, plural: text).plural
        case .description(let text): (type.description ?? "") == text
        case .feedDays(let days): type.feedDays == days
        case .addField(let field):
            type.fields.contains { held in
                held.name == field.name && held.required == field.isRequired
                    && field.definition.allSatisfy { held.definition[$0.key] == $0.value }
            }
        }
    }
}

extension NewTypeField {
    /// The field as a type's definition holds it.
    var definition: JSONObject {
        var definition: JSONObject = [
            "type": .string(kind), "label": .string(label), "searchable": .bool(isSearchable),
        ]
        if isRequired { definition["required"] = true }
        if kind == "enum" { definition["enum_values"] = .array(choices.map(JSONValue.string)) }
        return definition
    }
}
