import Foundation
import Marfa

/// A field a type requires that an item does not hold yet, which a change of type must be given.
public struct RequiredField: Hashable, Sendable, Identifiable {
    /// The field's name, such as `species`.
    public var name: String
    /// The name to show, such as Species.
    public var label: String
    /// Whether the field holds plain text, which the shell can ask for in a line.
    ///
    /// A field of another kind, such as a date or a file, cannot be asked for in a line, so a change that needs one is
    /// refused with the reason.
    public var isText: Bool
    public var id: String { name }

    public init(name: String, label: String, isText: Bool = true) {
        self.name = name
        self.label = label
        self.isText = isText
    }
}

/// What a collection holds.
///
/// A delete takes the nested collections, as `parent-of` cascades, and leaves the items, as `in-collection` orphans.
public struct CollectionContents: Hashable, Sendable {
    /// How many items are in the collection.
    public var items: Int
    /// How many collections are nested in it.
    public var collections: Int

    public init(items: Int, collections: Int) {
        self.items = items
        self.collections = collections
    }
}

/// Makes and changes the saved views, collections, bookmarks and types of items that the small sheets ask about.
///
/// A write that fails throws, and its description is the reason to show. Every item write goes through the data layer's
/// keeper like the others; a view is written to the server's view door at once, because the package never queues one.
@MainActor
public protocol ItemOrganising: AnyObject, Sendable {
    /// Saves `query` as a view called `title`, and returns it.
    func saveView(titled title: String, as query: ItemQuery) async throws -> NamedItem
    /// Deletes a view for good. The items it listed stay.
    func deleteView(_ id: String) async throws

    /// Makes a collection called `title` and returns its ID.
    func createCollection(titled title: String) async throws -> String
    /// Gives a collection a new name.
    func renameCollection(_ id: String, to title: String) async throws
    /// What a collection holds now.
    ///
    /// Deleting a collection moves it and the collections nested in it, at every depth, to the Bin. Its items stay.
    ///
    /// Returns `nil` where the copy cannot say, so the shell does not claim a count it does not have.
    func contents(ofCollection id: String) async -> CollectionContents?

    /// Saves a web address as a new bookmark and returns its ID.
    func addWebAddress(_ address: URL) async throws -> String

    /// The fields `type` requires that the item does not hold, in the type's order.
    func fieldsNeeded(by type: String, for itemID: String) async throws -> [RequiredField]
    /// Moves the item to `type`, with the text of each field the type requires and the item lacks.
    ///
    /// Marfa holds the properties to the new type, so it refuses a change that leaves a required field empty, and the
    /// refusal is thrown.
    func changeType(of itemID: String, to type: String, supplying fields: [String: String]) async throws
}
