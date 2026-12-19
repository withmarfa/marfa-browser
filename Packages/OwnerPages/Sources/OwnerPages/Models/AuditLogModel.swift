import Foundation
import Marfa
import MarfaAPI
import Observation

/// The audit log: who did what to the Marfa, newest first, a page at a time.
@MainActor @Observable
final class AuditLogModel {
    private(set) var load: OwnerLoad = .notLoaded
    private(set) var entries: [AuditEntry] = []
    private(set) var next: String?
    private(set) var problem: OwnerFailure?
    /// What the owner asked to see.
    ///
    /// Changing it and calling ``reload()`` starts the list again.
    var filter = AuditFilter()
    /// The titles of the items the entries read so far name, by ID.
    private(set) var itemTitles: [String: String] = [:]
    /// The items the entries name that the copy does not hold, such as one deleted for good.
    private(set) var goneItems: Set<String> = []

    private let context: OwnerContext
    private let titles: (any OwnerTitleSource)?
    private var generation = 0
    private var loadingMore = false

    /// How many entries one page holds.
    static let pageSize = 50

    init(context: OwnerContext, titles: (any OwnerTitleSource)? = nil) {
        self.context = context
        self.titles = titles
    }

    var allowance: OwnerAllowance { context.allowance(of: .auditRead) }
    var canRead: Bool { allowance.isAllowed }

    /// Reads the first page again for the current filter.
    func reload() async {
        guard canRead else { return }
        generation += 1
        loadingMore = false
        let mine = generation
        let filter = filter
        if entries.isEmpty { load = .loading }
        switch await context.call({ server throws(MarfaError) in
            try await server.auditLog(filter, limit: Self.pageSize)
        }) {
        case .success(let page):
            guard mine == generation else { return }
            entries = page.entries
            next = page.next
            load = .loaded
            await readTitles(for: page.entries)
        case .failure(let failure):
            guard mine == generation else { return }
            load = .failed(failure)
        }
    }

    /// Reads the page after the last one shown.
    ///
    /// Nothing is read twice: a call made while another is running does nothing.
    func loadMore() async {
        guard canRead, !loadingMore, let cursor = next else { return }
        loadingMore = true
        let mine = generation
        defer { if mine == generation { loadingMore = false } }
        let filter = filter
        switch await context.call({ server throws(MarfaError) in
            try await server.auditLog(filter, after: cursor, limit: Self.pageSize)
        }) {
        case .success(let page):
            guard mine == generation else { return }
            entries += page.entries
            next = page.next
            await readTitles(for: page.entries)
        case .failure(let failure): problem = failure
        }
    }

    /// Reads the titles of the items one page of entries names, in one batch, leaving those already read.
    ///
    /// A failed read leaves them without a title, and the page names each only as an item.
    private func readTitles(for page: [AuditEntry]) async {
        guard let titles else { return }
        let ids = Array(
            Set(page.compactMap { $0.resourceType == "item" ? $0.resourceID : nil })
                .subtracting(itemTitles.keys).subtracting(goneItems)
        ).sorted()
        guard !ids.isEmpty, let found = try? await titles.titles(of: ids) else { return }
        itemTitles.merge(found) { _, new in new }
        goneItems.formUnion(ids.filter { found[$0] == nil })
    }
}
