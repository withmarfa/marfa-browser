import BrowserCore
import Foundation
import Observation

import struct Marfa.ListFilters
import struct Marfa.Sort

/// The queries that read collections other than as a list of every one.
enum CollectionQueries {
    static let type = BarPlace.collectionType

    /// The collections nested in `parent`, those with a `parent-of` edge into them from it, or `nil` where its ID
    /// cannot be named in a filter.
    static func nested(in parent: String, sort: Sort?) -> ItemQuery? {
        guard let filter = FilterText.condition("backref[parent-of]", "eq", parent) else { return nil }
        return ItemQuery(filters: ListFilters(types: [type], filter: filter), sort: sort)
    }

    /// The collections among `ids` that are still here and out of the Bin, in one read, or `nil` for no ID.
    static func recent(ids: [String]) -> ItemQuery? {
        let named = Array(ids.filter { FilterText.quoted($0) != nil }.prefix(RecentItems.mostLimit))
        guard let list = FilterText.list(named) else { return nil }
        return ItemQuery(filters: ListFilters(types: [type], states: [.active, .archived], filter: "id in \(list)"))
    }
}

/// The collections nested in the one a page shows, read a row at a time as they show.
///
/// It is one listing, made when the page is opened. The rows report as they appear and disappear, so what it reads
/// follows the screen, as a list's does.
@MainActor
@Observable
final class NestedCollections {
    let listing: (any ItemListing)?
    let parent: String
    let sort: Sort?
    @ObservationIgnored private var viewport = ListViewport()
    @ObservationIgnored private var lastPrefetch: Range<Int>?

    init(source: any ItemListingSource, parent: String, sort: Sort?) {
        self.parent = parent
        self.sort = sort
        listing = CollectionQueries.nested(in: parent, sort: sort).map(source.listing(for:))
    }

    func rowAppeared(_ index: Int) {
        viewport.appeared(index)
        guard let listing, let window = viewport.window(count: listing.count), window != lastPrefetch else { return }
        lastPrefetch = window
        listing.prefetch(window)
    }

    func rowDisappeared(_ index: Int) {
        viewport.disappeared(index)
    }

    /// Reads the nested collections again, after a read that failed.
    func tryAgain() async {
        lastPrefetch = nil
        await listing?.refresh()
    }
}

/// The collections the person opened most recently, newest first, read in one go.
///
/// It reads the collections among the IDs that are here and out of the Bin, so one deleted or binned since is left out.
@MainActor
final class RecentCollections {
    /// The most cards the strip shows.
    static let shown = 5

    let listing: (any ItemListing)?
    private let ids: [String]
    private let source: any ItemListingSource
    private var members: [String: any ItemListing] = [:]

    init(source: any ItemListingSource, ids: [String]) {
        self.ids = ids
        self.source = source
        listing = CollectionQueries.recent(ids: ids).map(source.listing(for:))
    }

    /// The items of the collection `id`, for its card's mosaic, read once and kept while the strip shows.
    ///
    /// The card reads only its first few rows.
    func members(of id: String) -> (any ItemListing)? {
        if let read = members[id] { return read }
        guard let query = PlaceQuery.query(for: .collection(id), narrowing: ListNarrowing()) else { return nil }
        let read = source.listing(for: query)
        members[id] = read
        return read
    }

    /// The collections to show, newest opened first, at most ``shown``.
    ///
    /// The read names at most ``RecentItems/mostLimit`` IDs, so reading each of its rows is a page.
    var rows: [ItemRow] {
        guard let listing else { return [] }
        var read: [String: ItemRow] = [:]
        for index in 0..<listing.count {
            if let row = listing.row(at: index) { read[row.id] = row }
        }
        return Array(ids.compactMap { read[$0] }.prefix(Self.shown))
    }
}

extension ShellModel {
    /// Whether the page is the list of every collection.
    var listsCollections: Bool { place == .type(BarPlace.collectionType) }

    /// The items opened most recently, as many as are kept, for the collections among them.
    var recentCollectionIDs: [String] { recentlyOpened.ids }
}
