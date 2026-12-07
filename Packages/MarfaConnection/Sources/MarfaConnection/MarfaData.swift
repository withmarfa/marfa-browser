import BrowserCore
import Foundation
import Marfa

/// What the data layer gives the rest of the app for one open Marfa: its listings, its documents and how the copy
/// stands with its Marfa.
///
/// The app makes one when a connection opens and passes the sources to the shell and the editor through
/// `BrowserServices`. Nothing outside this package reaches a working copy directly, and this keeps no state about
/// Marfa data beyond what the package's working copy holds.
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
    /// collection adds to the narrowing. A view lists in its own order, the bin is read from the Marfa and a search
    /// lists the best match first.
    public func listing(for place: Place, narrowedBy query: ItemQuery = ItemQuery()) -> any ItemListing {
        do {
            switch try PlaceReading.reading(of: place, narrowedBy: query.filters) {
            case .items, .none:
                return LiveListing(copy: copy, place: place, query: query, details: details)
            case .view(let id):
                return paged(query, rereadsOnChange: true) { [copy] _, cursor in
                    try await Self.page(ofView: id, from: cursor, in: copy)
                }
            case .bin:
                return paged(query, rereadsOnChange: false, showing: Self.binError) { [copy] query, cursor in
                    let page = try await copy.items.bin(type: query.filters.types?.first, after: cursor)
                    return ItemPage(items: page.items, next: page.nextCursor)
                }
            case .search(let text, let filters):
                return paged(query, rereadsOnChange: false) { [copy] _, _ in
                    let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !words.isEmpty else { return ItemPage(items: []) }
                    let hits = try await copy.search(text, filters: filters, limit: Self.searchLimit)
                    return ItemPage(items: hits.rows.map(\.item), next: nil, completeness: hits.completeness)
                }
            }
        } catch {
            // Only a collection's narrowing can fail, and a collection is read as items: the live listing says why, and
            // reads again when the narrowing changes.
            return LiveListing(copy: copy, place: place, query: query, details: details)
        }
    }

    /// How many hits one search reads.
    nonisolated static let searchLimit = 100
    /// How many items one page of a view reads.
    nonisolated static let pageSize = 100

    private func paged(
        _ query: ItemQuery, rereadsOnChange: Bool,
        showing: @escaping @Sendable (any Error) -> any Error = { DataError.shown($0) },
        reader: @escaping PagedListing.Reader
    ) -> PagedListing {
        PagedListing(
            copy: copy, query: query, details: details, rereadsOnChange: rereadsOnChange, showing: showing,
            reader: reader)
    }

    private nonisolated static func page(
        ofView id: String, from cursor: String?, in copy: WorkingCopy
    ) async throws -> ItemPage {
        let offset = cursor.flatMap(UInt32.init) ?? 0
        let rows = try await copy.items.list(inView: id, limit: UInt32(pageSize), offset: offset)
        let next = rows.rows.count >= pageSize ? String(offset + UInt32(pageSize)) : nil
        return ItemPage(items: rows.rows, next: next, completeness: rows.completeness)
    }

    /// The bin is kept on the Marfa: offline it cannot be read, and the words say so.
    nonisolated static func binError(_ error: any Error) -> any Error {
        guard let error = error as? MarfaError else { return error }
        if error.isOffline { return DataError.binNeedsMarfa }
        if case .noServer = error { return DataError.binNeedsMarfa }
        return DataError.shown(error)
    }
}
