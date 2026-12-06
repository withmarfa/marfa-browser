import BrowserCore
import Foundation
import Marfa
import Observation

/// An ``ItemListing`` over a `LiveList` of one working copy.
///
/// The list holds every ID the query selects and reads a row only when a view asks for it, so a view that draws a
/// window of a long list costs what the window costs.
@MainActor
@Observable
public final class LiveListing: ItemListing {
    public private(set) var query: ItemQuery

    private let list: LiveList

    public init(copy: WorkingCopy, query: ItemQuery) {
        self.query = query
        list = LiveList(copy, filters: query.filters, sort: query.sort)
    }

    public var count: Int { list.count }
    public var completeness: Completeness { list.completeness }
    public var isLoading: Bool { list.isLoading }
    public var error: (any Error)? { list.error }
    public var connection: CopyConnection { list.connection }

    public func id(at index: Int) -> String? {
        list.id(at: index)
    }

    public func row(at index: Int) -> ItemRow? {
        list.item(at: index).map(Self.row)
    }

    public func prefetch(_ visible: Range<Int>) {
        list.prefetch(visible)
    }

    public func change(to query: ItemQuery) {
        guard query != self.query else { return }
        self.query = query
        list.filters = query.filters
        list.sort = query.sort
    }

    public func refresh() async {
        await list.refresh()
    }

    /// The row a list draws for `item`.
    static func row(_ item: Item) -> ItemRow {
        let created = item.createdDate ?? .distantPast
        return ItemRow(
            id: item.id, title: item.title, type: item.type, tier: item.tier, state: item.state,
            sourceName: item.source, created: created, updated: item.updatedDate ?? created,
            occurred: item.occurredDate ?? created)
    }
}
