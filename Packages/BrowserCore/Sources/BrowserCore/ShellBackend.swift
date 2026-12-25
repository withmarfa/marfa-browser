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
    /// Whether Marfa offers the type for people to make items of.
    public var creatable: Bool
    /// The labels of the fields the type requires that this app has no control for, such as a file or a list.
    public var unsettable: [String]
    /// The fields the panel lists for an item of the type, with those it inherits, in the catalog's order.
    public var properties: [TypeProperty]

    public init(
        id: String, label: String, plural: String, parent: String? = nil, icon: String? = nil, isFile: Bool = false,
        creatable: Bool = true, unsettable: [String] = [], properties: [TypeProperty] = []
    ) {
        self.properties = properties
        self.id = id
        self.label = label
        self.plural = plural
        self.parent = parent
        self.icon = icon
        self.isFile = isFile
        self.creatable = creatable
        self.unsettable = unsettable
    }

    /// Whether an item of the type can be made in this app: Marfa offers the type, and the app has a control for every
    /// field it requires.
    public var makeable: Bool { creatable && unsettable.isEmpty }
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

/// The saved views a read found, and whether the copy held them all when it was read.
public struct SavedViews: Hashable, Sendable {
    public var views: [NamedItem]
    /// Whether the copy held every view, so a view missing from ``views`` is not in the Marfa.
    ///
    /// A copy still filling, or one that fell behind, answers what it holds so far.
    public var isWhole: Bool

    public init(_ views: [NamedItem], isWhole: Bool = true) {
        self.views = views
        self.isWhole = isWhole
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

/// The tags in use, and how far the copy's counts of them can be trusted.
public struct TagReading: Hashable, Sendable {
    public var tags: [TagUse]
    /// `.complete` when the copy holds every item and the counts are final; `.partial` while a first sync is still filling
    /// it; `.stale` when the copy's event log no longer reaches the Marfa, so the counts may be out of date.
    public var completeness: Completeness

    public init(tags: [TagUse], completeness: Completeness) {
        self.tags = tags
        self.completeness = completeness
    }
}

/// One result of a search.
public struct FoundItem: Hashable, Sendable, Identifiable {
    public var row: ItemRow
    /// The words around the match, marked where the search matched, or `nil` where Marfa gave none.
    public var excerpt: SearchExcerpt?
    public var id: String { row.id }

    public init(row: ItemRow, excerpt: SearchExcerpt? = nil) {
        self.row = row
        self.excerpt = excerpt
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
    case addTag(String)
    case removeTag(String)
}

/// What deleting items takes to the Bin with them, as the server read it.
///
/// A delete takes the items a cascading edge reaches, such as an item's children, and the item's parts, such as its
/// attached files and comments.
public struct DeletePreview: Hashable, Sendable {
    /// An item that goes to the Bin with a named one.
    public struct Taken: Hashable, Sendable, Identifiable {
        public var id: String
        /// The identifier of the item's type, such as `core.note`.
        public var type: String

        public init(id: String, type: String) {
            self.id = id
            self.type = type
        }
    }

    /// The items the person named, each once, in the order named.
    public var named: [String]
    /// The other items that go with them, each once, as far as the server listed them.
    public var taken: [Taken]
    /// Whether ``taken`` lists every other item that goes.
    ///
    /// The server lists at most 100 for each named item.
    public var takenIsWhole: Bool
    /// How many items go besides the named ones.
    public var othersCount: Int
    /// Whether ``othersCount`` counts each item once.
    ///
    /// When `false` it is the most there can be.
    public var countIsExact: Bool
    /// The server's previews, at most 20 named items each, which bind the delete to what the server read.
    ///
    /// The shell passes them back unchanged.
    public var plans: [DeletePlan]
    /// The items asked for that cannot be deleted, such as one deleted elsewhere since the list was read, each with why.
    ///
    /// ``named`` leaves them out.
    public var refused: [BatchResult.Failure]

    public init(
        named: [String], taken: [Taken] = [], takenIsWhole: Bool = true, othersCount: Int? = nil,
        countIsExact: Bool = true, plans: [DeletePlan] = [], refused: [BatchResult.Failure] = []
    ) {
        self.named = named
        self.taken = taken
        self.takenIsWhole = takenIsWhole
        self.othersCount = othersCount ?? taken.count
        self.countIsExact = countIsExact
        self.plans = plans
        self.refused = refused
    }

    /// Sums previews so that an item is listed once, and never a named item among what goes with the others.
    ///
    /// Where a preview was cut short, its count stands for what it does not list. Two cut previews can count one item
    /// twice, so their sum is the most there can be.
    public init(named: [String], plans: [DeletePlan], refused: [BatchResult.Failure] = []) {
        let isNamed = Set(named)
        var seen: Set<String> = []
        let taken = plans.flatMap(\.takes).filter { !isNamed.contains($0.id) && seen.insert($0.id).inserted }
        let whole = !plans.contains(where: \.isCut)
        let others = whole ? taken.count : plans.reduce(0) { $0 + max(0, $1.count - $1.entries.count) }
        self.init(
            named: named, taken: taken, takenIsWhole: whole, othersCount: others,
            countIsExact: whole || plans.count == 1, plans: plans, refused: refused)
    }

    /// Every item the person was shown going, where ``takenIsWhole``: the named items and what goes with them.
    public var shownIDs: Set<String> { Set(named).union(taken.map(\.id)) }
}

/// What trashing at most 20 named items takes, as the server read it in one preview.
public struct DeletePlan: Hashable, Sendable {
    /// What goes with one named item.
    public struct Entry: Hashable, Sendable {
        public var id: String
        /// What goes with the item, as far as the server listed it, never the item itself.
        public var takes: [DeletePreview.Taken]
        /// How many items go for this one, the item itself included.
        public var count: Int
        /// Whether the server cut ``takes`` short.
        public var isCut: Bool

        public init(id: String, takes: [DeletePreview.Taken] = [], count: Int? = nil, isCut: Bool = false) {
            self.id = id
            self.takes = takes
            self.count = count ?? takes.count + 1
            self.isCut = isCut
        }
    }

    /// Each named item once, in the order named.
    public var entries: [Entry]
    /// How many distinct items go, the named ones included.
    public var count: Int
    /// The package's preview this plan was read from, which a trash must name; `nil` for a plan made in a test.
    public var preview: TrashPreview?

    public init(entries: [Entry], count: Int? = nil, preview: TrashPreview? = nil) {
        self.entries = entries
        self.count = count ?? Set(entries.flatMap { [$0.id] + $0.takes.map(\.id) }).count
        self.preview = preview
    }

    public init(_ preview: TrashPreview) {
        self.init(
            entries: preview.items.map { entry in
                Entry(
                    id: entry.id, takes: entry.takes.map { .init(id: $0.id, type: $0.type) },
                    count: Int(clamping: entry.count), isCut: entry.truncated)
            },
            count: Int(clamping: preview.count), preview: preview)
    }

    public var named: [String] { entries.map(\.id) }
    public var takes: [DeletePreview.Taken] { entries.flatMap(\.takes) }
    public var isCut: Bool { entries.contains(where: \.isCut) }
}

/// The items in the Bin a delete for good names, each at the version the person was shown.
///
/// The server refuses to delete an item that changed since, so nothing goes that the person did not see.
public struct PurgePlan: Hashable, Sendable {
    public struct Item: Hashable, Sendable {
        public var id: String
        public var version: Int64

        public init(id: String, version: Int64) {
            self.id = id
            self.version = version
        }
    }

    /// Each item once, in the order asked.
    public var items: [Item]
    /// The items asked for that the Bin no longer holds, or holds at another version than the one shown, each with why.
    public var refused: [BatchResult.Failure]

    public init(items: [Item], refused: [BatchResult.Failure] = []) {
        self.items = items
        self.refused = refused
    }
}

/// What became of an action on several items.
///
/// An action on many items can succeed for some and fail for others, so the result names each failure. It also names
/// the items it found already as asked, so a caller counts and undoes only the items the action moved.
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
    /// The items the action found already as asked, such as one another device archived, and left as they were.
    ///
    /// They are not failures, and an undo or a redo of the action leaves them alone.
    public var unchanged: [String]

    public init(failures: [Failure] = [], unchanged: [String] = []) {
        self.failures = failures
        self.unchanged = unchanged
    }
}

/// What a saved view selects, and whether its order could be applied.
public struct SavedViewQuery: Hashable, Sendable {
    public var query: ItemQuery
    /// Whether the view order is applied in `query`.
    ///
    /// Where it is not, the view lists in the default order.
    public var orderApplied: Bool

    public init(query: ItemQuery, orderApplied: Bool = true) {
        self.query = query
        self.orderApplied = orderApplied
    }
}

/// Which parts of the catalog changed.
public struct CatalogChange: OptionSet, Sendable, Hashable {
    public let rawValue: Int

    public init(rawValue: Int) { self.rawValue = rawValue }

    public static let types = CatalogChange(rawValue: 1 << 0)
    public static let views = CatalogChange(rawValue: 1 << 1)
    public static let tags = CatalogChange(rawValue: 1 << 2)
    public static let all: CatalogChange = [.types, .views, .tags]
}

/// Reads what the shell offers to narrow by and to go to.
///
/// A read that fails throws. It never answers an empty list, which a caller cannot tell from a Marfa that holds none.
@MainActor
public protocol ItemCatalog: AnyObject, Sendable {
    /// The open Marfa's instance ID, which keys what the shell keeps on this Mac.
    var instanceID: String { get }

    /// The types the person can read, with every type beneath another listed as its own entry.
    func types() async throws -> [TypeEntry]
    /// The saved views.
    func views() async throws -> SavedViews
    /// The query a saved view selects and orders by, or `nil` where the copy cannot answer it.
    func query(forView id: String) async -> SavedViewQuery?
    /// The tags in use.
    func tags() async throws -> [TagUse]
    /// What in the catalog changed, as the copy hears of it. Each call gives a stream of its own, which starts with `.all`
    /// where the copy has told it nothing yet, since a copy's updates begin by reading everything.
    func catalogChanges() -> AsyncStream<CatalogChange>
    /// An item's address on the web, `<address>/i/<item id>` as the Marfa's `web_url` is made, or `nil` where it cannot be made.
    func webURL(of itemID: String) -> URL?
}

/// What a delete tells of itself as it goes.
public enum DeleteStep: Equatable, Sendable {
    /// How many of the named items it has dealt with.
    case dealtWith(Int)
    /// It waits for the copy to be whole, which it must be before the server takes a delete.
    case waitingForCopy
    /// The wait is over.
    case copyReady
}

/// Changes items.
///
/// Every call goes through the data layer, which queues the write and sends it as it sends the editor's.
@MainActor
public protocol ItemActions: AnyObject, Sendable {
    /// Applies `action` to each item. A failure on one item never stops the others.
    func apply(_ action: ItemAction, to ids: [String]) async -> BatchResult
    /// Reads what deleting `ids` would take to the Bin with them, and changes nothing.
    ///
    /// Only the server can answer, so it throws while the Marfa cannot be reached, and for a failure that is not about
    /// one of the items. An item that cannot be deleted is listed in ``DeletePreview/refused``. It tells `progress` how
    /// many of `ids` it has read after each request, and throws `CancellationError` when its task is cancelled.
    func deletePreview(of ids: [String], progress: (Int) -> Void) async throws -> DeletePreview
    /// Moves to the Bin what `preview` showed: the named items and what goes with them.
    ///
    /// It tells `progress` how many of the named items it has dealt with after each request, and when it waits for the
    /// copy to be whole, and when that wait is over. When its task is cancelled it sends no further request and ends a
    /// wait, and the items it did not reach are failures.
    func delete(_ preview: DeletePreview, progress: (DeleteStep) -> Void) async -> BatchResult
    /// Checks the items the person was shown in the Bin against the Bin as the server holds them now, to ask them about
    /// deleting them for good.
    ///
    /// An item the Bin no longer holds, or holds at a version other than the one shown, is refused with why.
    func purgePlan(of shown: [PurgePlan.Item]) async -> PurgePlan
    /// Deletes for good the items `plan` names, each only at its version, and nothing else. Only the server can do it,
    /// and nothing undoes it.
    func purge(_ plan: PurgePlan) async -> BatchResult
}

/// Finds items by the words they hold.
@MainActor
public protocol ItemSearch: AnyObject, Sendable {
    /// The best matches for `text`, best first, at most `limit`, in one tier or, with `nil`, in both.
    func search(_ text: String, in tier: Tier?, limit: Int) async throws -> [FoundItem]
    /// The best matches for `text` among the items of `types` and the types beneath them, best first, at most `limit`,
    /// such as the collections a new item's Collections menu finds.
    func search(_ text: String, types: Set<String>, limit: Int) async throws -> [FoundItem]
}

/// Gives a file to Quick Look, a drag and the Share menu.
@MainActor
public protocol ItemFileAccess: AnyObject, Sendable {
    /// A copy of an item's file at a temporary location, named after the item, or `nil` when the item holds no file.
    ///
    /// The caller may hand the copy to another app. It is never the kept file itself.
    func fileCopy(of itemID: String) async throws -> URL?
}

/// Counts what a list holds, by type.
@MainActor
public protocol ItemCounting: AnyObject, Sendable {
    /// How many items of each type `query` selects, by the type each item has, in one request to the Marfa.
    ///
    /// The query's own type narrowing is left out, so a row of type tabs counts what each tab would list. Only the
    /// Marfa can answer, so it throws while the Marfa cannot be reached, and a caller shows no count rather than an old
    /// one.
    func typeCounts(for query: ItemQuery) async throws -> [String: Int]

    /// Says each time the copy's edges change, or it reads everything again, which a list that leaves out items by an
    /// edge needs, since an edge alone moves an item into or out of it. Each call gives a stream of its own.
    func edgeChanges() -> AsyncStream<Void>
}

/// Everything the shell asks of the data layer beyond listings and documents.
///
/// The shell draws from it, the data layer implements it, and the app connects the two when it composes the window.
public typealias ShellBackend =
    ItemCatalog & ItemActions & ItemMaking & ItemOrganising & ItemSearch & ItemFileAccess & ItemReading & ItemPreviewing
    & ItemCounting & ItemPropertyEditing & BinSettings
