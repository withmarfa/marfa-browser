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

extension ItemQuery {
    /// What a collection's page lists as it opens: the items linked into the collection by `in-collection`, out of
    /// the Bin and the archive, newest made first; `nil` where the filter cannot be written.
    ///
    /// The collection's card shows the first of them on its front, so the card and the page agree.
    public static func collectionPage(_ id: String) -> ItemQuery? {
        let member = FilterCondition(
            field: .edge(type: "in-collection", direction: .outbound), operator: .eq, value: .text(id))
        guard let filter = try? FilterExpression(conditions: [.condition(member)]).encoded() else { return nil }
        return ItemQuery(filters: ListFilters(filter: filter), sort: Sort(field: .createdAt, direction: .descending))
    }
}
