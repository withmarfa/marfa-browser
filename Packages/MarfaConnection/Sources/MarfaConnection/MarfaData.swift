import BrowserCore
import Foundation
import Marfa

/// What the data layer gives the rest of the app for one open Marfa: its listings, its documents and how the copy
/// stands with its Marfa.
///
/// The app makes one when a connection opens and passes the sources to the shell and the editor through
/// `BrowserServices`. This keeps no state about Marfa data beyond what the package's working copy holds.
@MainActor
public final class MarfaData: ItemListingSource {
    public let copy: WorkingCopy
    public let documents: MarfaDocuments
    /// The copy's connection, when it last caught up, and its unsent, waiting and refused writes.
    public let sync: SyncStatus
    /// What the status popover reads: the first fill, and the writes the Marfa has not taken.
    public let changes: MarfaChanges
    /// The names of the sources that write items.
    public let sources: SourceNames

    /// What keeps ``copy`` in step and sends every write the app makes, from the editor and from the browser window.
    let keeper: any CopyKeeping
    let details: RowDetails
    /// The Marfa the copy talks to, for what only it can answer, such as which items its Bin holds.
    let server: Server?

    /// - Parameters:
    ///   - keeper: What keeps `copy` in step: the connection's `CopyDriver` for it.
    ///   - server: The Marfa the copy talks to, for what the copy cannot answer, such as source names and which items
    ///     the Bin holds. `nil` shows a source by its code and refuses a purge.
    ///   - patience: How long a save waits for the Marfa before it reports the save as queued.
    public init(
        copy: WorkingCopy, keeper: any CopyKeeping, server: Server? = nil, patience: Duration = .seconds(5)
    ) {
        self.copy = copy
        self.keeper = keeper
        self.server = server
        documents = MarfaDocuments(copy: copy, keeper: keeper, patience: patience)
        sync = SyncStatus(copy: copy, keeper: keeper)
        changes = MarfaChanges(copy: copy, keeper: keeper, sync: sync)
        let load: SourceNames.Load? = server.map { server in
            { @Sendable () async throws -> [ItemSource] in try await server.sources() }
        }
        sources = SourceNames(load: load)
        details = RowDetails(copy: copy, sources: sources)
    }

    /// A listing of every item the query selects.
    public func listing(for query: ItemQuery) -> any ItemListing {
        listing(for: .allItems, narrowedBy: query)
    }

    /// A listing of what `place` is about, narrowed by what the person chose.
    ///
    /// A place fixes what it is about: the Library and the Feed keep their tier, a type keeps its type and a tag or a
    /// collection adds to the narrowing. A view lists in its own order and the bin is read from the Marfa.
    public func listing(for place: Place, narrowedBy query: ItemQuery = ItemQuery()) -> any ItemListing {
        do {
            switch try PlaceReading.reading(of: place, narrowedBy: query.filters) {
            case .items(let filters) where Self.needsServerFallback(filters.filter):
                return CopyOrServerListing(
                    first: LiveListing(copy: copy, place: place, query: query, details: details),
                    fallback: { [copy, details, server] query in
                        PagedListing(copy: copy, query: query, details: details, following: .marfaItems) {
                            query, cursor in
                            // The query read now, which a change of narrowing may have made since.
                            guard
                                case .items(let now) = try PlaceReading.reading(of: place, narrowedBy: query.filters)
                            else { return ItemPage(items: [], next: nil) }
                            return try await Self.page(of: now, sort: query.sort, from: cursor, on: server)
                        }
                    })
            case .items, .none:
                return LiveListing(copy: copy, place: place, query: query, details: details)
            case .view(let id):
                return paged(query, following: .items) { [copy] _, cursor in
                    try await Self.page(ofView: id, from: cursor, in: copy)
                }
            case .bin:
                return paged(query, following: .bin, counting: Self.binCounter(on: server), showing: Self.binError) {
                    [copy] query, cursor in
                    let page = try await copy.items.bin(type: query.filters.types?.first, after: cursor)
                    return ItemPage(items: page.items, next: page.nextCursor)
                }
            }
        } catch {
            // Only a collection's narrowing can fail, and a collection is read as items: the live listing says why, and
            // reads again when the narrowing changes.
            return LiveListing(copy: copy, place: place, query: query, details: details)
        }
    }

    /// How many items one page of a view reads.
    nonisolated static let pageSize = 100

    private func paged(
        _ query: ItemQuery, following: PagedListing.Following, counting: PagedListing.Counter? = nil,
        showing: @escaping @Sendable (any Error) -> any Error = { DataError.shown($0) },
        reader: @escaping PagedListing.Reader
    ) -> PagedListing {
        PagedListing(
            copy: copy, query: query, details: details, following: following, counting: counting, showing: showing,
            reader: reader)
    }

    /// What the Marfa counts to give the Bin's total in one request, or `nil` where there is no Marfa to ask.
    private nonisolated static func binCounter(on server: Server?) -> PagedListing.Counter? {
        server.map { server in
            { @Sendable query in
                let groups = try await server.itemStats(by: .type, filters: binStats(for: query))
                return groups.reduce(0) { $0 + Int(clamping: $1.count) }
            }
        }
    }

    /// The count that matches what the Bin lists: every trashed item, narrowed to the type the person chose.
    ///
    /// The Bin lists trashed items of hidden types too, such as an app's own, which a count leaves out unless it is
    /// told to include them.
    nonisolated static func binStats(for query: ItemQuery) -> ItemStatsFilters {
        ItemStatsFilters(types: query.filters.types?.first.map { [$0] }, states: [.trashed], includeHidden: true)
    }

    private nonisolated static func page(
        ofView id: String, from cursor: String?, in copy: WorkingCopy
    ) async throws -> ItemPage {
        let offset = cursor.flatMap(UInt32.init) ?? 0
        let rows = try await copy.items.list(inView: id, limit: UInt32(pageSize), offset: offset)
        let next = rows.rows.count >= pageSize ? String(offset + UInt32(pageSize)) : nil
        return ItemPage(items: rows.rows, next: next, completeness: rows.completeness)
    }

    /// Whether `filter` holds an edge into the item listed, a `backref` condition, which the copy answers only where it
    /// holds that edge type whole.
    nonisolated static func needsServerFallback(_ filter: String?) -> Bool {
        guard let filter, let expression = try? FilterExpression(decoding: filter) else { return false }
        func intoTheItem(_ node: FilterNode) -> Bool {
            switch node {
            case .condition(let condition):
                if case .edge(_, .backref) = condition.field { return true }
                return false
            case .group(let group): return group.conditions.contains(where: intoTheItem)
            }
        }
        return expression.conditions.contains(where: intoTheItem)
    }

    /// One page of what `filters` select, read from the Marfa itself.
    nonisolated static func page(
        of filters: ListFilters, sort: Sort?, from cursor: String?, on server: Server?
    ) async throws -> ItemPage {
        guard let server else { throw MarfaError.noServer(message: Words.shellNoServer.string) }
        var asked = filters
        asked.limit = UInt32(pageSize)
        let page = try await server.listItems(asked, sort: sort, after: cursor)
        return ItemPage(items: page.items, next: page.next)
    }

    /// The bin is kept on the Marfa: offline it cannot be read, and the words say so.
    nonisolated static func binError(_ error: any Error) -> any Error {
        guard let error = error as? MarfaError else { return error }
        if error.isOffline { return DataError.binNeedsMarfa }
        if case .noServer = error { return DataError.binNeedsMarfa }
        return DataError.shown(error)
    }
}
