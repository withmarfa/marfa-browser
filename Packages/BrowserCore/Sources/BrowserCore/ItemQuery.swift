import Marfa

/// What a list shows and in what order: the narrowing a person chose and the sort.
public struct ItemQuery: Hashable, Sendable {
    public var filters: ListFilters
    public var sort: Sort?

    public init(filters: ListFilters = ListFilters(), sort: Sort? = nil) {
        self.filters = filters
        self.sort = sort
    }
}
