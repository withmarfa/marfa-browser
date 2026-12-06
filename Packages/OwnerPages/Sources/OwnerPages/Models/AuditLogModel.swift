import Foundation
import Marfa
import MarfaAPI
import Observation

/// The audit log: who did what to the Marfa, newest first, a page at a time.
@MainActor @Observable
public final class AuditLogModel {
    public private(set) var load: OwnerLoad = .notLoaded
    public private(set) var entries: [AuditEntry] = []
    public private(set) var next: String?
    public private(set) var problem: OwnerFailure?
    /// What the owner asked to see.
    ///
    /// Changing it and calling ``reload()`` starts the list again.
    public var filter = AuditFilter()

    private let context: OwnerContext
    private var generation = 0
    private var loadingMore = false

    /// How many entries one page holds.
    public static let pageSize = 50

    public init(context: OwnerContext) {
        self.context = context
    }

    public var allowance: OwnerAllowance { context.allowance(of: .auditRead) }
    public var canRead: Bool { allowance.isAllowed }
    public var hasMore: Bool { next != nil }

    /// Reads the first page again for the current filter.
    public func reload() async {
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
        case .failure(let failure):
            guard mine == generation else { return }
            load = .failed(failure)
        }
    }

    /// Reads the page after the last one shown.
    ///
    /// Nothing is read twice: a call made while another is running does nothing.
    public func loadMore() async {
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
        case .failure(let failure): problem = failure
        }
    }
}
