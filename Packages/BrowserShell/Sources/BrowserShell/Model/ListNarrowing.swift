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

    var field: SortField {
        switch self {
        case .created: .createdAt
        case .edited: .updatedAt
        case .date: .occurredAt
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
    public var sort: SortChoice
    public var ascending: Bool
    public var showArchived: Bool
    /// The filters beyond the types, the tier and the tags, from the filter editor.
    public var conditions: [FilterCondition] = []
    /// Whether an item needs to meet only one of ``conditions``, as opposed to all of them.
    public var matchesAny = false

    public init(
        types: [String] = [], tier: TierChoice? = nil, tags: [String] = [], sort: SortChoice = .created,
        ascending: Bool = false, showArchived: Bool = false
    ) {
        self.types = Array(types.prefix(Self.mostTypes))
        self.tier = tier
        self.tags = tags
        self.sort = sort
        self.ascending = ascending
        self.showArchived = showArchived
    }

    /// Adds the type to the narrowing, or takes it out when it is there.
    ///
    /// - Returns: `false` when the type was not added because Marfa takes no more than ``mostTypes``.
    @discardableResult
    public mutating func toggle(type: String) -> Bool {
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

    /// The same order and archive choice with nothing narrowing, which is what a place starts with.
    public var cleared: ListNarrowing {
        ListNarrowing(sort: sort, ascending: ascending, showArchived: showArchived)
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
public enum PlaceQuery {
    /// The query a place lists, or `nil` for a place that is not a plain list (Home, a search, Your Marfa).
    ///
    /// - Parameters:
    ///   - narrowing: What the person chose to narrow and order the list by.
    ///   - view: The query a saved view selects, for ``Place/view(_:)``.
    public static func query(for place: Place, narrowing: ListNarrowing, view: ItemQuery? = nil) -> ItemQuery? {
        switch place {
        case .home, .search, .yourMarfa:
            return nil
        case .view:
            // The view says which states it lists. Showing archived items adds them and takes nothing away.
            guard var query = view else { return nil }
            if narrowing.showArchived { query.filters.states = (query.filters.states ?? [.active]).union([.archived]) }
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
        if !types.isEmpty { filters.types = Set(types) }
        filters.tier = tier
        filters.tags = tags.reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
        if narrowing.showArchived { filters.states = [.active, .archived] }
        return ItemQuery(filters: filters, sort: sort(narrowing, in: place))
    }

    private static func sort(_ narrowing: ListNarrowing, in place: Place) -> Sort? {
        if place == .bin, narrowing.sort == .created, !narrowing.ascending { return nil }
        return Sort(field: narrowing.sort.field, direction: narrowing.ascending ? .ascending : .descending)
    }

    /// The query that selects the items with these IDs, or `nil` when none can be named.
    ///
    /// Marfa takes at most 50 IDs in one condition, and an ID with a character a condition cannot hold is left out.
    public static func items(withIDs ids: [String], states: Set<ItemState>? = nil) -> ItemQuery? {
        let usable = Array(ids.filter { FilterText.quoted($0) != nil }.prefix(50))
        guard let list = FilterText.list(usable) else { return nil }
        var filters = ListFilters(states: states, allStates: states == nil)
        filters.filter = "id in \(list)"
        return ItemQuery(filters: filters)
    }

    /// The query that selects one item in any state, or `nil` where the ID cannot be named.
    public static func item(withID id: String) -> ItemQuery? {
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
