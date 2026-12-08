import Foundation
import Marfa

/// A field a new item of a type can be given, as the type catalog names it.
public struct NewItemField: Hashable, Sendable, Identifiable {
    /// The field's name, such as `species`.
    public var name: String
    /// The name to show, such as Species.
    public var label: String
    /// The control that sets the field.
    public var kind: PropertyKind
    /// Whether an item of the type must hold a value for it.
    public var required: Bool
    public var id: String { name }

    public init(name: String, label: String, kind: PropertyKind, required: Bool = false) {
        self.name = name
        self.label = label
        self.kind = kind
        self.required = required
    }
}

/// What a type asks of a new item, read from the catalog.
public struct NewItemForm: Hashable, Sendable {
    /// The type's identifier, such as `core.note`.
    public var type: String
    /// The field the item's title goes in, or `nil` for a type with none.
    public var titleField: String?
    /// Whether the type requires a title.
    public var titleRequired: Bool
    /// The field the item's text goes in, or `nil` for a type with none.
    public var bodyField: String?
    /// Whether the type requires text.
    public var bodyRequired: Bool
    /// The type's other fields that the app can set, in the catalog's order.
    public var fields: [NewItemField]
    /// The labels of the required fields the app has no control for, such as a list or a file.
    ///
    /// An item of such a type cannot be made here.
    public var unsettable: [String]

    public init(
        type: String, titleField: String? = "title", titleRequired: Bool = false, bodyField: String? = nil,
        bodyRequired: Bool = false, fields: [NewItemField] = [], unsettable: [String] = []
    ) {
        self.type = type
        self.titleField = titleField
        self.titleRequired = titleRequired
        self.bodyField = bodyField
        self.bodyRequired = bodyRequired
        self.fields = fields
        self.unsettable = unsettable
    }

    /// The fields an item of the type must hold, besides its title and text.
    public var required: [NewItemField] { fields.filter(\.required) }

    /// Whether a title is all an item of the type needs: it has a title field and requires nothing else.
    public var needsOnlyTitle: Bool {
        titleField != nil && required.isEmpty && unsettable.isEmpty && !bodyRequired
    }

    /// The field named `name`, or `nil` where the type has none the app can set.
    public func field(_ name: String) -> NewItemField? {
        fields.first { $0.name == name }
    }
}

/// Why a new item cannot be made yet.
public enum NewItemProblem: Error, Hashable, Sendable {
    /// A title is needed: the type requires one, or Quick Add has nothing to name the item by.
    case needsTitle
    /// The type requires text.
    case needsText
    /// A required field has no value. The label is the field's name to show.
    case needs(label: String)
    /// A required field has no control here, so the item cannot be made in this app.
    case cannotSet(label: String)
    /// What was entered for a field is not a value of it.
    case invalid(label: String, PropertyEntryProblem)
    /// A value was given for a field the type does not have, such as after a change of type.
    case notAField(name: String)
    /// A title was typed for a type that has no title field.
    case noTitleField
}

/// A new item before it is made: everything a person has typed and chosen for it.
///
/// The title and the text are held byte for byte, exactly as typed, and sent so.
public struct NewItemDraft: Hashable, Sendable {
    /// The identifier of the type to make, such as `core.note`.
    public var type: String
    public var title: String
    /// The values of the type's other fields, by field name.
    public var properties: [String: PropertyEntry]
    /// The item's text, sent as the type's body field.
    public var body: String
    public var tags: [String]
    public var tier: Tier
    /// The IDs of the collections the item joins, by `in-collection` from the item to each.
    public var collections: [String]
    /// The ID of the item the new one goes beneath, by `parent-of` from it to the new item.
    public var parent: String?

    public init(
        type: String, title: String = "", properties: [String: PropertyEntry] = [:], body: String = "",
        tags: [String] = [], tier: Tier = .library, collections: [String] = [], parent: String? = nil
    ) {
        self.type = type
        self.title = title
        self.properties = properties
        self.body = body
        self.tags = tags
        self.tier = tier
        self.collections = collections
        self.parent = parent
    }

    /// Whether the person has typed or chosen anything that would be lost if the draft went.
    ///
    /// The type and the tier are where it lands, not what was typed.
    public var holdsSomething: Bool {
        !title.isEmpty || !body.isEmpty || !tags.isEmpty || !collections.isEmpty || parent != nil
            || properties.values.contains { if case .text(let text) = $0 { !text.isEmpty } else { true } }
    }

    /// Whether the title holds more than spaces and line breaks.
    public var hasTitle: Bool { !Self.isBlank(title) }

    /// Every reason the draft cannot be made yet, in the form's order: the title, the fields, then the text.
    ///
    /// - Parameter needsTitle: Whether a title is needed whatever the type says, as in Quick Add.
    public func problems(in form: NewItemForm, needsTitle: Bool = false) -> [NewItemProblem] {
        var problems: [NewItemProblem] = []
        if form.titleField == nil {
            if hasTitle { problems.append(.noTitleField) }
        } else if (needsTitle || form.titleRequired) && !hasTitle {
            problems.append(.needsTitle)
        }
        for label in form.unsettable { problems.append(.cannotSet(label: label)) }
        for field in form.fields {
            var value: JSONValue?
            if let entry = properties[field.name] {
                do throws(PropertyEntryProblem) {
                    value = try field.kind.value(for: entry)
                } catch {
                    problems.append(.invalid(label: field.label, error))
                    continue
                }
            }
            if field.required, value == nil { problems.append(.needs(label: field.label)) }
        }
        for name in properties.keys.sorted() where form.field(name) == nil {
            problems.append(.notAField(name: name))
        }
        if form.bodyRequired, Self.isBlank(body) { problems.append(.needsText) }
        return problems
    }

    /// The properties to send: the title and the text in the type's own fields, as typed, and each other value as
    /// its field's kind stores it.
    ///
    /// Throws the first of ``problems(in:needsTitle:)``.
    public func properties(in form: NewItemForm, needsTitle: Bool = false) throws(NewItemProblem) -> JSONObject {
        if let first = problems(in: form, needsTitle: needsTitle).first { throw first }
        var result: JSONObject = [:]
        for field in form.fields {
            guard let entry = properties[field.name] else { continue }
            if let value = try? field.kind.value(for: entry) { result[field.name] = value }
        }
        if let titleField = form.titleField, !title.isEmpty { result[titleField] = .string(title) }
        if let bodyField = form.bodyField, !body.isEmpty { result[bodyField] = .string(body) }
        return result
    }

    private static func isBlank(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

/// An item just made, and what could not be done with it.
public struct MadeItem: Hashable, Sendable {
    public var id: String
    /// Why the item could not be put beneath its parent, in words to show, or `nil` where it was or had none.
    ///
    /// The item itself is made: only the link to its parent is missing.
    public var parentRefusal: String?

    public init(id: String, parentRefusal: String? = nil) {
        self.id = id
        self.parentRefusal = parentRefusal
    }
}

/// A file just added, and what could not be done with it.
public struct AddedFile: Hashable, Sendable {
    public var id: String
    /// Why the file's item could not join its collection, in words to show, or `nil` where it did or had none.
    public var collectionRefusal: String?

    public init(id: String, collectionRefusal: String? = nil) {
        self.id = id
        self.collectionRefusal = collectionRefusal
    }
}

/// Whether a Marfa already holds a file's bytes.
public enum FileCopies: Hashable, Sendable {
    /// Items hold the same bytes. `count` is how many, at most the first page the Marfa lists.
    case held(count: Int)
    case notHeld
    /// The file could not be read, or is not a regular file, so it was not checked.
    case unreadable
}

/// Makes new items and adds files.
///
/// Every make is one queued write through the data layer's keeper, with an ID made on this Mac, so it works offline
/// and the item can be opened and linked before the Marfa has it.
@MainActor
public protocol ItemMaking: AnyObject, Sendable {
    /// What `type` asks of a new item.
    func form(for type: String) async throws -> NewItemForm
    /// Makes the item the draft describes.
    ///
    /// Throws, and writes nothing, when the draft is missing something its type requires; a ``NewItemProblem`` is
    /// thrown as is, and anything else has its reason as its description.
    func make(_ draft: NewItemDraft) async throws -> MadeItem
    /// Adds a file as a new item, joining `collection` when one is given.
    func addFile(_ file: URL, to collection: String?) async throws -> AddedFile
    /// Whether the Marfa holds each file's bytes already, in the order of `files`.
    ///
    /// Only the Marfa can answer, so it throws while it cannot be reached.
    func copies(of files: [URL]) async throws -> [FileCopies]
}
