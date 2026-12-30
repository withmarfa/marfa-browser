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
final class LiveListing: ItemListing {
    private(set) var query: ItemQuery
    let place: Place

    private var list: LiveList?
    private var failure: DataError?
    private let copy: WorkingCopy
    private let details: RowDetails
    private let isFilling: @MainActor () -> Bool

    /// - Parameter isFilling: Whether the copy is filling from its Marfa, or waits to.
    init(
        copy: WorkingCopy, place: Place, query: ItemQuery, details: RowDetails,
        isFilling: @escaping @MainActor () -> Bool = { false }
    ) {
        self.copy = copy
        self.place = place
        self.query = query
        self.details = details
        self.isFilling = isFilling
        configure()
    }

    var count: Int { list?.count ?? 0 }
    var completeness: Completeness { list?.completeness ?? .partial }
    var isLoading: Bool { list?.isLoading ?? false }
    /// Why the list cannot be read, except that a copy that fills has nothing to say: it answers again when the fill
    /// ends, and the rows read before stay until then.
    var error: (any Error)? {
        if let failure { return failure }
        let error = list?.error.map(DataError.shown)
        return error as? DataError == .notHereYet && isFilling() ? nil : error
    }
    var connection: CopyConnection { list?.connection ?? .connecting }

    func id(at index: Int) -> String? {
        list?.id(at: index)
    }

    func row(at index: Int) -> ItemRow? {
        list?.item(at: index).map { details.row(for: $0) }
    }

    /// Every ID is known, so nothing is left to read.
    var hasMore: Bool { false }

    func version(at index: Int) -> Int64? {
        list?.item(at: index)?.version
    }

    func updated(at index: Int) -> Date? {
        list?.item(at: index)?.updatedDate
    }

    func prefetch(_ visible: Range<Int>) {
        list?.prefetch(visible)
    }

    func change(to query: ItemQuery) {
        guard query != self.query else { return }
        self.query = query
        configure()
    }

    func refresh() async {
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
