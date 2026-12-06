import BrowserCore
import Foundation
import Marfa
import Observation

/// One page of items, and where the next begins.
struct ItemPage: Sendable {
    var items: [Item]
    /// Where the next page begins, or `nil` when this was the last.
    var next: String?
    var completeness: Completeness = .complete
}

/// An ``ItemListing`` over a source that answers a page at a time: the items of a saved view, the server's bin and the
/// results of a search.
///
/// It knows only the pages it has read, and reads the next one when a view gets near the end of them, so what it
/// costs follows how far the person has scrolled. ``count`` is the items read so far, and grows as pages arrive.
@MainActor
@Observable
final class PagedListing: ItemListing {
    typealias Reader = @Sendable (_ query: ItemQuery, _ cursor: String?) async throws -> ItemPage

    private(set) var query: ItemQuery
    private(set) var completeness = Completeness.partial
    private(set) var isLoading = true
    private(set) var error: (any Error)?
    private(set) var connection = CopyConnection.connecting

    var count: Int { items.count }

    private var items: [Item] = []
    private var next: String?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var paging = false
    @ObservationIgnored private var follow: Task<Void, Never>?
    @ObservationIgnored private var loading: Task<Void, Never>?
    private let reader: Reader
    private let details: RowDetails
    private let showing: @Sendable (any Error) -> any Error
    private let rereadsOnChange: Bool

    static let margin = 25

    /// - Parameters:
    ///   - rereadsOnChange: Whether a change in the copy reads the pages again, which a local source wants and a source
    ///     read online does not.
    ///   - showing: What a failed read is shown as.
    init(
        copy: WorkingCopy, query: ItemQuery, details: RowDetails, rereadsOnChange: Bool,
        showing: @escaping @Sendable (any Error) -> any Error = { DataError.shown($0) }, reader: @escaping Reader
    ) {
        self.query = query
        self.details = details
        self.reader = reader
        self.showing = showing
        self.rereadsOnChange = rereadsOnChange
        let updates = copy.updates()
        follow = Task { [weak self] in
            for await update in updates {
                guard let listing = self else { return }
                listing.heard(update)
            }
        }
        reread(keeping: 0)
    }

    isolated deinit {
        follow?.cancel()
        loading?.cancel()
    }

    func id(at index: Int) -> String? {
        items.indices.contains(index) ? items[index].id : nil
    }

    func row(at index: Int) -> ItemRow? {
        guard items.indices.contains(index) else { return nil }
        wantsMore(upTo: index + 1)
        return details.row(for: items[index])
    }

    func prefetch(_ visible: Range<Int>) {
        wantsMore(upTo: visible.upperBound)
    }

    func change(to query: ItemQuery) {
        guard query != self.query else { return }
        self.query = query
        reread(keeping: 0)
    }

    func refresh() async {
        reread(keeping: items.count)
        await loading?.value
    }

    private func heard(_ update: CopyUpdate) {
        if connection != update.connection { connection = update.connection }
        guard rereadsOnChange else { return }
        switch update.reread {
        case .everything:
            reread(keeping: items.count)
        case .parts(let parts):
            let rows = parts.rows
            if !rows.items.isEmpty || !rows.removedItems.isEmpty || !rows.edges.isEmpty || !rows.removedEdges.isEmpty
                || parts.views
            {
                reread(keeping: items.count)
            }
        }
    }

    private func wantsMore(upTo end: Int) {
        guard error == nil, !paging, next != nil, end + Self.margin >= items.count else { return }
        paging = true
        let number = generation
        Task { await self.more(number) }
    }

    private func more(_ number: Int) async {
        defer { paging = false }
        guard number == generation, let cursor = next else { return }
        isLoading = true
        let query = query
        do {
            var from: String? = cursor
            var added = false
            while let at = from, !added {
                let page = try await reader(query, at)
                guard number == generation else { return }
                items += page.items
                added = !page.items.isEmpty
                from = page.next
                next = page.next
                completeness = page.completeness
            }
        } catch {
            guard number == generation else { return }
            self.error = showing(error)
        }
        isLoading = false
    }

    /// Reads from the first page again until `kept` items are held or the pages end, then swaps them in whole, so
    /// the list never shows a half-read answer.
    private func reread(keeping kept: Int) {
        generation += 1
        let number = generation
        isLoading = true
        loading?.cancel()
        let query = query
        loading = Task { [reader, showing] in
            var read: [Item] = []
            var cursor: String?
            var completeness = Completeness.complete
            var failure: (any Error)?
            do {
                repeat {
                    let page = try await reader(query, cursor)
                    read += page.items
                    cursor = page.next
                    completeness = page.completeness
                } while cursor != nil && read.count < kept
            } catch is CancellationError {
                return
            } catch {
                failure = showing(error)
            }
            self.finish(number, items: read, next: cursor, completeness: completeness, failure: failure)
        }
    }

    private func finish(
        _ number: Int, items read: [Item], next cursor: String?, completeness: Completeness,
        failure: (any Error)?
    ) {
        guard number == generation else { return }
        paging = false
        isLoading = false
        if let failure {
            error = failure
            return
        }
        error = nil
        items = read
        next = cursor
        self.completeness = completeness
    }
}
