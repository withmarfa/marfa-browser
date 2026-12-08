import BrowserCore
import Foundation
import Observation

import struct Marfa.ListFilters
import struct Marfa.Sort

/// The queries that read collections by the edges between them.
///
/// A collection nests in another by a `parent-of` edge from the one that holds it, so a collection's nested ones are the
/// collections with a `parent-of` edge into them from it, and a top-level collection is one with no such edge at all.
enum CollectionQueries {
    static let type = BarPlace.collectionType
    /// What selects the collections no other holds.
    static let topLevel = "backref[parent-of] not_exists"

    /// The collections nested in `parent`, or `nil` where its ID cannot be named in a filter.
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

/// A collection shown under the one that holds it.
struct NestedCollection: Identifiable {
    let row: ItemRow
    /// How many collections it is inside: 1 for one directly under a top-level collection.
    let level: Int
    /// Whether it holds collections of its own.
    let holdsOthers: Bool
    /// The collections from the top-level one down to this one, which tells two appearances of it apart.
    let path: [String]

    var id: [String] { path }
}

/// The collections nested in others, read for each collection as it shows, and which of them the person has closed.
///
/// What a collection holds shows by default. Each collection's nested ones are one read, kept while it shows. A
/// collection never shows inside itself, and nothing below ``deepest`` levels is read, so a cycle of `parent-of` edges
/// ends.
@MainActor
@Observable
final class CollectionTree {
    /// The most levels shown under a top-level collection.
    static let deepest = 6
    /// The most reads kept; past it, the oldest goes and is read again if it shows again.
    static let kept = 200

    private let source: any ItemListingSource
    private let sort: Sort?
    private var closed: Set<String> = []
    @ObservationIgnored private var reads: [String: any ItemListing] = [:]
    @ObservationIgnored private var readOrder: [String] = []

    init(source: any ItemListingSource, sort: Sort? = nil) {
        self.source = source
        self.sort = sort
    }

    func isExpanded(_ id: String) -> Bool { !closed.contains(id) }

    func setExpanded(_ id: String, _ isExpanded: Bool) {
        if isExpanded { closed.remove(id) } else { closed.insert(id) }
    }

    /// Whether the top-level collection `id` holds collections.
    func holdsOthers(_ id: String) -> Bool { holdsOthers(id, path: [id]) }

    /// The collections inside `id`, each followed by its own while it is open, as far as ``deepest`` levels.
    func nested(under id: String) -> [NestedCollection] {
        var shown: [NestedCollection] = []
        walk(id, path: [id], into: &shown)
        return shown
    }

    /// The listing of the collections nested in `id`, read once and kept.
    func children(of id: String) -> (any ItemListing)? {
        if let read = reads[id] { return read }
        guard let query = CollectionQueries.nested(in: id, sort: sort) else { return nil }
        let read = source.listing(for: query)
        reads[id] = read
        readOrder.append(id)
        if readOrder.count > Self.kept { reads[readOrder.removeFirst()] = nil }
        return read
    }

    private func holdsOthers(_ id: String, path: [String]) -> Bool {
        guard let listing = children(of: id) else { return false }
        return (0..<listing.count).contains { index in
            guard let row = listing.row(at: index) else { return true }
            return !path.contains(row.id)
        }
    }

    private func walk(_ id: String, path: [String], into shown: inout [NestedCollection]) {
        guard path.count <= Self.deepest, isExpanded(id), let listing = children(of: id) else { return }
        for index in 0..<listing.count {
            guard let row = listing.row(at: index), !path.contains(row.id) else { continue }
            let level = path.count
            let below = path + [row.id]
            let canGoDeeper = level < Self.deepest
            shown.append(
                NestedCollection(
                    row: row, level: level, holdsOthers: canGoDeeper && holdsOthers(row.id, path: below), path: below))
            if canGoDeeper { walk(row.id, path: below, into: &shown) }
        }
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
    /// The items opened most recently, as many as are kept, for the collections among them.
    var recentCollectionIDs: [String] {
        RecentItems(instanceID: instanceID, limit: RecentItems.mostLimit, defaults: defaults).ids
    }
}
