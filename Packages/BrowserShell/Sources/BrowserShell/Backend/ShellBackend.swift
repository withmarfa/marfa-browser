import BrowserCore
import Foundation
import Marfa

/// A type the shell can narrow a list by or name an item with.
public struct TypeEntry: Hashable, Sendable, Identifiable {
    /// The type's identifier, such as `core.note`.
    public var id: String
    /// The type's name in the singular, such as Note.
    public var label: String
    /// The type's name in the plural, such as Notes.
    public var plural: String
    /// The identifier of the type this one sits beneath, or `nil` for a root type.
    public var parent: String?
    /// An Iconify identifier such as `lucide:book-open`, or `nil` when the type names none.
    public var icon: String?
    /// Whether items of this type hold a file, so Quick Look, drag out and Share apply.
    public var isFile: Bool
    /// Whether the person may make an item of this type.
    public var creatable: Bool

    public init(
        id: String, label: String, plural: String, parent: String? = nil, icon: String? = nil, isFile: Bool = false,
        creatable: Bool = true
    ) {
        self.id = id
        self.label = label
        self.plural = plural
        self.parent = parent
        self.icon = icon
        self.isFile = isFile
        self.creatable = creatable
    }
}

/// A saved view or a collection, by name.
public struct NamedItem: Hashable, Sendable, Identifiable {
    public var id: String
    public var title: String

    public init(id: String, title: String) {
        self.id = id
        self.title = title
    }
}

/// A tag and how many items carry it.
public struct TagUse: Hashable, Sendable, Identifiable {
    public var name: String
    /// How many items carry the tag, or `nil` where the count is not known.
    public var count: Int?
    public var id: String { name }

    public init(name: String, count: Int? = nil) {
        self.name = name
        self.count = count
    }
}

/// One result of a search.
public struct FoundItem: Hashable, Sendable, Identifiable {
    public var row: ItemRow
    /// The words around the match, as plain text.
    public var snippet: String?
    public var id: String { row.id }

    public init(row: ItemRow, snippet: String? = nil) {
        self.row = row
        self.snippet = snippet
    }
}

/// What the shell asks the data layer to do to items.
public enum ItemAction: Hashable, Sendable {
    /// Moves items to the Library or the Feed.
    case setTier(Tier)
    case archive
    case unarchive
    /// Deletes: the items go to the bin, with what a delete takes with them.
    case moveToBin
    /// Takes items out of the bin.
    case restore
    /// Deletes for good. Only the server can do it, and nothing undoes it.
    case purge
    case addTag(String)
    case removeTag(String)
}

/// What became of an action on several items.
///
/// An action on many items can succeed for some and fail for others, so the result names each failure.
public struct BatchResult: Hashable, Sendable {
    public struct Failure: Hashable, Sendable {
        public var id: String
        /// Why, in words to show the person.
        public var reason: String

        public init(id: String, reason: String) {
            self.id = id
            self.reason = reason
        }
    }

    public var failures: [Failure]

    public init(failures: [Failure] = []) {
        self.failures = failures
    }

    public var isComplete: Bool { failures.isEmpty }
}

/// Reads what the shell offers to narrow by and to go to.
@MainActor
public protocol ItemCatalog: AnyObject, Sendable {
    /// The open Marfa's instance ID, which keys what the shell keeps on this Mac.
    var instanceID: String { get }

    /// The types the person can read, with every type beneath another listed as its own entry.
    func types() async -> [TypeEntry]
    /// The saved views.
    func views() async -> [NamedItem]
    /// The query a saved view selects and orders by, or `nil` where the copy cannot answer it.
    func query(forView id: String) async -> ItemQuery?
    /// The tags in use.
    func tags() async -> [TagUse]
    /// An item's address on the web, `<address>/i/<item id>` as the Marfa's `web_url` is made, or `nil` where it cannot be made.
    func webURL(of itemID: String) -> URL?
}

/// Changes items.
///
/// Every call goes through the data layer, which queues the write.
@MainActor
public protocol ItemActions: AnyObject, Sendable {
    /// Applies `action` to each item. A failure on one item never stops the others.
    func apply(_ action: ItemAction, to ids: [String]) async -> BatchResult
    /// Deletes every item in the bin for good.
    func emptyBin() async -> BatchResult
    /// Makes a new item of `type` and returns its ID.
    func createItem(type: String, tier: Tier) async throws -> String
    /// Adds a file as a new item and returns its ID.
    func addFile(_ file: URL) async throws -> String
}

/// Finds items by the words they hold.
@MainActor
public protocol ItemSearch: AnyObject, Sendable {
    /// The best matches, best first, at most `limit`.
    func search(_ text: String, limit: Int) async throws -> [FoundItem]
}

/// Gives a file to Quick Look, a drag and the Share menu.
@MainActor
public protocol ItemFileAccess: AnyObject, Sendable {
    /// A copy of an item's file at a temporary location, named after the item, or `nil` when the item holds no file.
    ///
    /// The caller may hand the copy to another app. It is never the kept file itself.
    func fileCopy(of itemID: String) async throws -> URL?
}

/// Everything the shell asks of the data layer beyond listings and documents.
///
/// `BrowserCore` holds no such protocol, so the shell defines it and the app provides it when it composes the window.
public typealias ShellBackend = ItemCatalog & ItemActions & ItemSearch & ItemFileAccess
