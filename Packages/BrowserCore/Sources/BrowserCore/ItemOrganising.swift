import Foundation
import Marfa

/// A field a type requires that an item does not hold yet, which a change of type must be given.
public struct RequiredField: Hashable, Sendable, Identifiable {
    /// The field's name, such as `species`.
    public var name: String
    /// The name to show, such as Species.
    public var label: String
    /// Whether the field holds text the shell can ask for in a line: plain text, a web address or an email address.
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

/// What a change is made against: an item's type, title and version as they were read.
public struct ItemBasis: Hashable, Sendable {
    /// The identifier of the item's type, such as `core.note`.
    public var type: String
    public var title: String
    public var version: Int64

    public init(type: String, title: String, version: Int64) {
        self.type = type
        self.title = title
        self.version = version
    }
}

/// Makes and changes the saved views, collections, bookmarks and types of items that the small sheets ask about.
///
/// A write that fails throws, and its description is the reason to show. Every item write goes through the data layer's
/// keeper like the others; a view is written to the server's view door at once, because the package never queues one.
@MainActor
public protocol ItemOrganising: AnyObject, Sendable {
    /// Saves `query` as a view called `title`, and returns it.
    ///
    /// A retry under the same `idempotencyKey` answers the view the first try made, so a lost answer makes no second
    /// view.
    func saveView(titled title: String, as query: ItemQuery, idempotencyKey: String) async throws -> NamedItem
    /// Deletes a view for good. The items it listed stay.
    func deleteView(_ id: String) async throws

    /// Makes a collection called `title` with the item ID `id`, made on this Mac.
    ///
    /// A second call with the same `id` makes nothing more, so a name sent twice makes one collection.
    func createCollection(titled title: String, id: String) async throws
    /// The type, title and version of an item as the copy holds it now.
    func basis(of itemID: String) async throws -> ItemBasis
    /// Gives a collection a new name, if it is still at `version`.
    ///
    /// A collection changed since `version` is refused with the reason, and keeps the name it has.
    func renameCollection(_ id: String, to title: String, at version: Int64) async throws

    /// Saves a web address as a new bookmark called `title`, with the item ID `id`, made on this Mac.
    ///
    /// A second call with the same `id` makes nothing more, so an address sent twice makes one bookmark.
    func addWebAddress(_ address: URL, titled title: String, id: String) async throws
    /// A bookmark outside the Bin that holds the address in any of its spellings, by its name, or `nil`.
    func bookmark(holding address: WebAddress) async throws -> NamedItem?
    /// The title of the page at `address`, read from the web, or `nil` where it cannot be read.
    ///
    /// It can take seconds, so a caller that cannot wait sets its own limit.
    func pageTitle(of address: URL) async -> String?

    /// The fields `type` requires that the item does not hold, in the type's order.
    func fieldsNeeded(by type: String, for itemID: String) async throws -> [RequiredField]
    /// Moves the item to `type`, with the text of each field the type requires and the item lacks.
    ///
    /// Marfa holds the properties to the new type, so it refuses a change that leaves a required field empty, and the
    /// refusal is thrown.
    func changeType(of itemID: String, to type: String, supplying fields: [String: String]) async throws
}
