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

/// An ``ItemListing`` over a source that answers a page at a time: the items of a saved view, the server's bin and a
/// list the copy cannot answer, which the Marfa does.
///
/// It knows only the pages it has read, and reads the next one when a view gets near the end of them, so what it
/// costs follows how far the person has scrolled. ``count`` is the items read so far, and grows as pages arrive. The
/// Marfa's page answer carries no total, so ``total`` is the count once the last page is read and `nil` before, unless
/// the listing is given a way to count (the Bin), which it asks again each time it reads from the first page.
///
/// While the pages are read from a copy that is still filling, there is no total, as the copy's own list gives none.
@MainActor
@Observable
final class PagedListing: ItemListing {
    typealias Reader = @Sendable (_ query: ItemQuery, _ cursor: String?) async throws -> ItemPage
    /// How many items `query` selects in all, asked of the Marfa in one request.
    typealias Counter = @Sendable (_ query: ItemQuery) async throws -> Int

    /// Which changes in the copy read the pages again.
    enum Following: Sendable {
        /// The items, their links and the saved views, which a saved view lists from.
        case items
        /// What can change the Bin: a row it shows, an item that went to the Bin or left the copy, and a trash, delete
        /// or restore waiting in the queue or just sent. An edit to an item out of the Bin reads nothing.
        case bin
        /// What ``items`` follows, read again only once no change has come for ``PagedListing/settle``, because each
        /// read asks the Marfa itself.
        case marfaItems
    }

    private(set) var query: ItemQuery
    private(set) var completeness = Completeness.partial
    private(set) var isLoading = true
    private(set) var error: (any Error)?
    private(set) var connection = CopyConnection.connecting

    var count: Int { items.count }
    var hasMore: Bool { next != nil }
    /// The items the listing holds once it has read its last page, else what the Marfa counted when the pages were
    /// last read from the first, else `nil`: a failed count gives no number, never the rows read so far.
    var total: Int? {
        guard hasRead, completeness != .partial else { return nil }
        return next == nil ? items.count : counted
    }

    private var items: [Item] = []
    /// What the Marfa counted when the pages were last read from the first, or `nil` where it could not.
    private var counted: Int?
    private var next: String?
    /// Whether a read from the first page has landed, so an empty list that has not been read has no total.
    private var hasRead = false
    @ObservationIgnored private var generation = 0
    /// The generation a read of the next page was started for, while it waits, so only that read clears it.
    @ObservationIgnored private var paging: Int?
    /// The end of the rows the last page read was wanted for, so a read a reread drops, or holds back, is started after.
    @ObservationIgnored private var wanted = 0
    /// The generation of the read from the first page that has not landed yet.
    ///
    /// A page appended meanwhile would be dropped when it lands, so the rows asked for meanwhile wait for it.
    @ObservationIgnored private var rereading: Int?
    @ObservationIgnored private var follow: Task<Void, Never>?
    @ObservationIgnored private var loading: Task<Void, Never>?
    /// The count asked of the Marfa for the read in progress, which a reread or a change of query stops asking for.
    @ObservationIgnored private var counting: Task<Int?, Never>?
    /// The read from the first page whose count may still be set: a count that answers late for an older read is dropped.
    @ObservationIgnored private var countable = 0
    @ObservationIgnored private var settling: Task<Void, Never>?
    /// Whether the queue held a trash, delete or restore when last looked at, so the change that sends it reads again.
    @ObservationIgnored private var binWritesWaiting = false
    private let copy: WorkingCopy
    private let reader: Reader
    private let counter: Counter?
    private let details: RowDetails
    private let showing: @Sendable (any Error) -> any Error
    private let following: Following
    private let settleFor: Duration

    static let margin = 25
    /// How long a list that settles waits for more changes before it reads again, so a run of them costs one read.
    static let settle = Duration.milliseconds(300)
    private static let binWrites: Set<WriteKind> = [.deleteItem, .trashNamedItem, .restoreItem]

    /// - Parameters:
    ///   - following: Which changes in the copy read the pages again.
    ///   - settle: How long it waits for more changes before it reads again.
    ///   - counting: How to count what the query selects in all, or `nil` where only reading the last page can say.
    ///   - showing: What a failed read is shown as.
    init(
        copy: WorkingCopy, query: ItemQuery, details: RowDetails, following: Following,
        settle: Duration = PagedListing.settle, counting counter: Counter? = nil,
        showing: @escaping @Sendable (any Error) -> any Error = { DataError.shown($0) }, reader: @escaping Reader
    ) {
        settleFor = settle
        self.counter = counter
        self.query = query
        self.copy = copy
        self.details = details
        self.reader = reader
        self.showing = showing
        self.following = following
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
        counting?.cancel()
        settling?.cancel()
    }

    func id(at index: Int) -> String? {
        items.indices.contains(index) ? items[index].id : nil
    }

    func row(at index: Int) -> ItemRow? {
        guard items.indices.contains(index) else { return nil }
        wantsMore(upTo: index + 1)
        return details.row(for: items[index])
    }

    func version(at index: Int) -> Int64? {
        items.indices.contains(index) ? items[index].version : nil
    }

    func prefetch(_ visible: Range<Int>) {
        wantsMore(upTo: visible.upperBound)
    }

    func change(to query: ItemQuery) {
        guard query != self.query else { return }
        self.query = query
        counted = nil
        reread(keeping: 0)
    }

    func refresh() async {
        reread(keeping: items.count)
        await loading?.value
    }

    private func heard(_ update: CopyUpdate) {
        if connection != update.connection { connection = update.connection }
        switch update.reread {
        case .everything:
            reread(keeping: items.count)
        case .parts(let parts):
            let rows = parts.rows
            switch following {
            case .items, .marfaItems:
                let changed =
                    !rows.items.isEmpty || !rows.removedItems.isEmpty || !rows.edges.isEmpty
                    || !rows.removedEdges.isEmpty || parts.views
                guard changed else { return }
                if following == .marfaItems { settle() } else { reread(keeping: items.count) }
            case .bin:
                let shown = !rows.removedItems.isEmpty || rows.items.contains(where: shows)
                if shown { settle() }
                guard !rows.items.isEmpty || parts.queue else { return }
                // The queue is looked at even when a shown row changed, so the change that sends the write reads again.
                Task { if await binMayHaveChanged(shown ? [] : rows.items, queue: parts.queue) { settle() } }
            }
        }
    }

    private func shows(_ id: String) -> Bool {
        items.contains { $0.id == id }
    }

    /// Whether a changed item is now in the Bin, which the copy reads as nil, or the queue holds or just sent a trash,
    /// delete or restore.
    private func binMayHaveChanged(_ changed: [String], queue: Bool) async -> Bool {
        for id in changed {
            // A read that fails says nothing about the Bin.
            guard let held = try? await copy.items.get(id) as Item?? else { continue }
            if held == nil { return true }
        }
        guard queue, let writes = try? await copy.queue.all() else { return false }
        let waiting = writes.contains { Self.binWrites.contains($0.kind) }
        defer { binWritesWaiting = waiting }
        return waiting || binWritesWaiting
    }

    /// Reads again once no change has come for ``settle``.
    private func settle() {
        settling?.cancel()
        let wait = settleFor
        settling = Task { [weak self] in
            try? await Task.sleep(for: wait)
            guard !Task.isCancelled, let self else { return }
            reread(keeping: items.count)
        }
    }

    private func wantsMore(upTo end: Int) {
        guard error == nil, paging != generation, next != nil, end + Self.margin >= items.count else { return }
        let number = generation
        paging = number
        wanted = end
        guard rereading == nil else { return }
        Task { await self.more(number) }
    }

    private func more(_ number: Int) async {
        // A read a reread overtook leaves the page held, so the reread reads it again once it lands.
        defer { if paging == number, number == generation { paging = nil } }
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

    /// Reads from the first page again until `kept` items, and at least one, are held or the pages end.
    ///
    /// It swaps them in whole, so the list never shows a half-read answer. A page may come back empty with more to
    /// follow.
    private func reread(keeping kept: Int) {
        // A page held while the list reads again is read with it, so a run of changes cannot stall the list's end.
        let kept = paging == nil ? kept : max(kept, wanted + Self.margin)
        generation += 1
        let number = generation
        rereading = number
        isLoading = true
        loading?.cancel()
        counting?.cancel()
        let query = query
        // The count is asked beside the pages, and the rows never wait for it.
        let count = Task { [counter] in try? await counter?(query) }
        counting = count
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
                } while cursor != nil && (read.count < kept || read.isEmpty)
            } catch is CancellationError {
                count.cancel()
                return
            } catch {
                failure = showing(error)
            }
            self.finish(number, items: read, next: cursor, completeness: completeness, failure: failure)
            // The title's number follows the rows, once the count lands, if no newer read has been made since.
            let counted = await count.value
            if failure == nil, !Task.isCancelled { self.setCount(counted, forRead: number) }
        }
    }

    private func setCount(_ counted: Int?, forRead number: Int) {
        guard number == countable else { return }
        self.counted = counted
    }

    private func finish(
        _ number: Int, items read: [Item], next cursor: String?, completeness: Completeness, failure: (any Error)?
    ) {
        guard number == generation else { return }
        rereading = nil
        // A page read started before the swap reads from the old list's cursor, so it must not append.
        generation += 1
        let dropped = paging != nil
        paging = nil
        isLoading = false
        if let failure {
            error = failure
            return
        }
        error = nil
        hasRead = true
        countable = number
        items = read
        next = cursor
        self.completeness = completeness
        if dropped { wantsMore(upTo: wanted) }
    }
}
