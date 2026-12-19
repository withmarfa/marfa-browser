import BrowserCore
import Foundation
import Marfa

/// How a list is ordered, by the words the Display menu uses.
public enum SortChoice: String, Hashable, Sendable, CaseIterable, Codable {
    /// When the item was made.
    case created
    /// When the item was last changed.
    case edited
    /// The item's own date, which is its creation time when it has none.
    case date
    /// When the item or one of its rows, such as a conversation's message, last changed.
    case lastActivity

    /// The choice that orders by `field`, or `nil` for a field the Display menu cannot name, such as a property.
    init?(_ field: SortField) {
        guard let choice = Self.allCases.first(where: { $0.field == field }) else { return nil }
        self = choice
    }

    var field: SortField {
        switch self {
        case .created: .createdAt
        case .edited: .updatedAt
        case .date: .occurredAt
        case .lastActivity: .lastActivityAt
        }
    }
}

/// Whether a list holds archived items, by the words of the Display menu's Archived Items submenu.
public enum ArchivedItems: String, Hashable, Sendable, CaseIterable, Codable {
    /// The list holds active items only, which is what Marfa lists by default.
    case hide
    /// The list holds active and archived items together.
    case show
    /// The list holds archived items only.
    case only

    /// The states a list asks Marfa for, or `nil` to leave Marfa's default of active items.
    var states: Set<ItemState>? {
        switch self {
        case .hide: nil
        case .show: [.active, .archived]
        case .only: [.archived]
        }
    }
}

/// What a person chose to narrow and order the list of a place.
public struct ListNarrowing: Hashable, Sendable, Codable {
    /// The most types a list is narrowed by at once, which Marfa allows.
    public static let mostTypes = 10

    /// The types chosen in the type row.
    ///
    /// Empty narrows nothing.
    public private(set) var types: [String]
    /// The tier chosen, or `nil` for both.
    public var tier: TierChoice?
    public var tags: [String]
    /// The order chosen, or `nil` for the place's own: a saved view's order, and otherwise newest made first.
    public var sort: SortChoice?
    public var ascending: Bool
    public var archived: ArchivedItems
    /// The filters beyond the types, the tier and the tags, from the filter editor.
    public var conditions: [FilterCondition] = []
    /// Whether an item needs to meet only one of ``conditions``, as opposed to all of them.
    public var matchesAny = false
    /// Whether a place that leaves attached items and comments out by default lists them too.
    public var showsParts = false

    public init(
        types: [String] = [], tier: TierChoice? = nil, tags: [String] = [], sort: SortChoice? = nil,
        ascending: Bool = false, archived: ArchivedItems = .hide
    ) {
        self.types = Array(types.prefix(Self.mostTypes))
        self.tier = tier
        self.tags = tags
        self.sort = sort
        self.ascending = ascending
        self.archived = archived
    }

    /// Adds the type to the narrowing, or takes it out when it is there.
    ///
    /// - Returns: `false` when the type was not added because Marfa takes no more than ``mostTypes``.
    @discardableResult
    mutating func toggle(type: String) -> Bool {
        if let index = types.firstIndex(of: type) {
            types.remove(at: index)
            return true
        }
        guard types.count < Self.mostTypes else { return false }
        types.append(type)
        return true
    }

    /// Narrows by this one type alone, or by none with `nil`.
    public mutating func choose(type: String?) {
        types = type.map { [$0] } ?? []
    }

    /// Whether anything but the order narrows the list.
    public var isNarrowed: Bool { !types.isEmpty || hasFilters }

    /// Whether the list is filtered by its tier, its tags or other conditions.
    public var hasFilters: Bool { tier != nil || !tags.isEmpty || !conditions.isEmpty }

    /// Whether the filter row holds a token: a filter, or attached items and comments shown.
    var hasTokens: Bool { hasFilters || showsParts }

    /// The same order, archive choice and attached items and comments with nothing narrowing.
    public var cleared: ListNarrowing {
        var cleared = ListNarrowing(sort: sort, ascending: ascending, archived: archived)
        cleared.showsParts = showsParts
        return cleared
    }
}

/// A tier a list can be narrowed to.
public enum TierChoice: String, Hashable, Sendable, Codable, CaseIterable {
    case library
    case feed

    var tier: Tier {
        switch self {
        case .library: .library
        case .feed: .feed
        }
    }
}

/// Makes the query a place lists.
enum PlaceQuery {
    /// The condition that leaves out parts: items that exist only for another, such as an attachment or a comment.
    static let partsLeftOut = "part eq false"

    /// Whether the place leaves parts out unless the person asks for them: the Feed, the Library and All Items.
    static func leavesPartsOut(_ place: Place) -> Bool {
        place == .feed || place == .library || place == .allItems
    }

    /// Whether a change of edges alone can change what the place lists.
    ///
    /// It can where the place leaves parts out and the narrowing does not show them. The editor's other fields are a
    /// tier, a tag and a type, which no edge decides.
    static func namesEdges(_ place: Place, narrowing: ListNarrowing) -> Bool {
        leavesPartsOut(place) && !narrowing.showsParts
    }

    /// Every item, parts included, narrowed by `narrowing`: what the Marfa holds, and what a new view starts from.
    static func everyItem(narrowing: ListNarrowing = ListNarrowing()) -> ItemQuery? {
        var narrowing = narrowing
        narrowing.showsParts = true
        return query(for: .allItems, narrowing: narrowing)
    }

    /// The query a place lists, or `nil` for a place that is not a plain list (Home, Your Marfa).
    ///
    /// - Parameters:
    ///   - narrowing: What the person chose to narrow and order the list by.
    ///   - view: The query a saved view selects, for ``Place/view(_:)``.
    static func query(for place: Place, narrowing: ListNarrowing, view: ItemQuery? = nil) -> ItemQuery? {
        switch place {
        case .home, .views, .yourMarfa:
            return nil
        case .view:
            // The view says which states it lists. Showing archived items adds them and takes nothing away; only
            // archived items lists those alone. Its order holds until the person chooses one, and the saved view is
            // not changed either way.
            guard var query = view else { return nil }
            if narrowing.sort != nil { query.sort = sort(narrowing, in: place) }
            switch narrowing.archived {
            case .hide: break
            case .show: query.filters.states = (query.filters.states ?? [.active]).union([.archived])
            case .only: query.filters.states = [.archived]
            }
            return query
        case .bin:
            return ItemQuery(
                filters: ListFilters(states: [.trashed]), sort: sort(narrowing, in: place))
        default:
            break
        }

        var filters = ListFilters()
        var types = narrowing.types
        var tags = narrowing.tags
        var tier = narrowing.tier?.tier
        switch place {
        case .library: tier = .library
        case .feed: tier = .feed
        case .type(let id): types = [id]
        case .tag(let name): tags.insert(name, at: 0)
        case .collection(let id):
            guard let member = FilterText.condition("edge[in-collection]", "eq", id) else { return nil }
            filters.filter = member
        default: break
        }
        if let conditions = FilterCondition.joined(narrowing.conditions, any: narrowing.matchesAny) {
            filters.filter = filters.filter.map { "\($0) AND \(conditions)" } ?? conditions
        }
        if leavesPartsOut(place), !narrowing.showsParts {
            filters.filter = filters.filter.map { "\($0) AND \(partsLeftOut)" } ?? partsLeftOut
        }
        if !types.isEmpty { filters.types = Set(types) }
        filters.tier = tier
        filters.tags = tags.reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
        filters.states = narrowing.archived.states
        return ItemQuery(filters: filters, sort: sort(narrowing, in: place))
    }

    private static func sort(_ narrowing: ListNarrowing, in place: Place) -> Sort? {
        let choice = narrowing.sort ?? .created
        if place == .bin, choice == .created, !narrowing.ascending { return nil }
        return Sort(field: choice.field, direction: narrowing.ascending ? .ascending : .descending)
    }

    /// The order a list is in, as the Display menu names it, or `nil` for a saved view ordered by something it cannot
    /// name.
    ///
    /// - Parameters:
    ///   - narrowing: What the person chose to narrow and order the list by.
    ///   - view: The query a saved view selects, for ``Place/view(_:)``.
    static func order(for place: Place, narrowing: ListNarrowing, view: ItemQuery? = nil) -> SortChoice? {
        if let chosen = narrowing.sort { return chosen }
        // A view that names no order lists newest made first, as every other list does.
        if case .view = place, let field = view?.sort?.field { return SortChoice(field) }
        return .created
    }

    /// The query that selects one item only when it carries `tag`, in any state, or `nil` where the ID cannot be named.
    static func favourite(id: String, tag: String) -> ItemQuery? {
        guard var query = item(withID: id) else { return nil }
        query.filters.tags = [tag]
        return query
    }

    /// The query that selects one item in any state, or `nil` where the ID cannot be named.
    static func item(withID id: String) -> ItemQuery? {
        guard let condition = FilterText.condition("id", "eq", id) else { return nil }
        var filters = ListFilters(allStates: true)
        filters.filter = condition
        return ItemQuery(filters: filters)
    }
}

/// Spells a condition of Marfa's filter grammar.
enum FilterText {
    /// `text` as a string of the grammar, or `nil` where it holds a character the shell does not escape.
    static func quoted(_ text: String) -> String? {
        let refused = text.unicodeScalars.contains {
            $0 == "\"" || $0 == "\\" || $0.properties.generalCategory == .control
        }
        return refused ? nil : "\"\(text)\""
    }

    static func condition(_ field: String, _ op: String, _ value: String) -> String? {
        quoted(value).map { "\(field) \(op) \($0)" }
    }

    static func list(_ values: [String]) -> String? {
        let quoted = values.compactMap(Self.quoted)
        guard !quoted.isEmpty, quoted.count == values.count else { return nil }
        return "[" + quoted.joined(separator: ", ") + "]"
    }
}

extension PageModel {
    /// The order the list shown is in, which its date column, its day headings and the Display menu's tick follow.
    var listOrder: SortChoice? {
        var view: ItemQuery?
        if case .view(let id) = place { view = viewQueries[id]?.query }
        return PlaceQuery.order(for: place, narrowing: narrowing, view: view)
    }

    /// The entry the Sort By menu ticks: in a saved view the view's own order (`nil`) until the person chooses one of
    /// the four, and everywhere else the order the list is in.
    var sortSelection: SortChoice? {
        if case .view = place { return narrowing.sort }
        return listOrder
    }

    /// Chooses an entry of the Sort By menu. `nil` returns a saved view to its own order and direction; one of the four
    /// orders newest first, whatever direction the view saves, so choosing the ticked entry changes nothing.
    func chooseSort(_ choice: SortChoice?) {
        var changed = narrowing
        changed.sort = choice
        changed.ascending = false
        setNarrowing(changed)
    }
}
