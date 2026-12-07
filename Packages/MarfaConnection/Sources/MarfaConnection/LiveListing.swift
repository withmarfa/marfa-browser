import BrowserCore
import Foundation
import Marfa
import Observation

/// An ``ItemListing`` over a `LiveList` of one working copy.
///
/// The list holds every ID the query selects and reads a row only when a view asks for it, so a view that draws a
/// window of a long list costs what the window costs. Each row carries the item's name as Marfa gives it, its source's
/// name, whether it has a thumbnail and how many children it has, read for the rows asked for and no others.
///
/// The ``query`` is the narrowing the person chose. The ``place`` fixes what the list is about, and the two together
/// decide what the copy lists.
@MainActor
@Observable
public final class LiveListing: ItemListing {
    public private(set) var query: ItemQuery
    public let place: Place

    private var list: LiveList?
    private var failure: DataError?
    private let copy: WorkingCopy
    private let details: RowDetails

    /// A listing of every item the query selects.
    public convenience init(copy: WorkingCopy, query: ItemQuery) {
        self.init(
            copy: copy, place: .allItems, query: query,
            details: RowDetails(copy: copy, sources: SourceNames(load: nil)))
    }

    init(copy: WorkingCopy, place: Place, query: ItemQuery, details: RowDetails) {
        self.copy = copy
        self.place = place
        self.query = query
        self.details = details
        configure()
    }

    public var count: Int { list?.count ?? 0 }
    public var completeness: Completeness { list?.completeness ?? .partial }
    public var isLoading: Bool { list?.isLoading ?? false }
    public var error: (any Error)? { failure ?? list?.error.map(DataError.shown) }
    public var connection: CopyConnection { list?.connection ?? .connecting }

    public func id(at index: Int) -> String? {
        list?.id(at: index)
    }

    public func row(at index: Int) -> ItemRow? {
        list?.item(at: index).map(details.row(for:))
    }

    /// Every ID is known, so nothing is left to read.
    public var hasMore: Bool { false }

    public func version(at index: Int) -> Int64? {
        list?.item(at: index)?.version
    }

    public func prefetch(_ visible: Range<Int>) {
        list?.prefetch(visible)
    }

    public func change(to query: ItemQuery) {
        guard query != self.query else { return }
        self.query = query
        configure()
    }

    public func refresh() async {
        await list?.refresh()
    }

    private func configure() {
        do {
            guard case .items(let filters) = try PlaceReading.reading(of: place, narrowedBy: query.filters) else {
                failure = nil
                list = nil
                return
            }
            failure = nil
            if let list {
                if list.filters != filters { list.filters = filters }
                if list.sort != query.sort { list.sort = query.sort }
            } else {
                list = LiveList(copy, filters: filters, sort: query.sort)
            }
        } catch {
            failure = error
            list = nil
        }
    }
}
