import Foundation
import Marfa
import MarfaAPI
import Observation

/// The apps the owner approved: what each reaches, when it last worked, and the data it keeps.
@MainActor @Observable
final class AppsModel {
    private(set) var load: OwnerLoad = .notLoaded
    private(set) var grants: [AppGrant] = []
    private(set) var vendors: [AppVendor] = []
    /// Why the last change was not made.
    private(set) var problem: OwnerFailure?
    /// What the app the owner is looking at keeps, a page at a time: the counts by type, then the items read so far.
    private(set) var dataVendor: String?
    private(set) var dataTypes: [AppVendorDataType] = []
    private(set) var dataItems: [AppVendorDataItem] = []
    /// Where the next page starts, or `nil` when every item has been read.
    private(set) var dataNext: String?
    /// What the last removal of an app's data left, so the owner can finish it.
    private(set) var removal: AppDataRemoval?
    private(set) var vendorsStillInUse: [VendorStillInUse] = []

    private let context: OwnerContext
    private var dataGeneration = 0
    private var loadingMoreData = false

    init(context: OwnerContext) {
        self.context = context
    }

    var allowance: OwnerAllowance { context.allowance(of: .grantsManage) }
    var canManage: Bool { allowance.isAllowed }

    func reload() async {
        guard canManage else { return }
        if grants.isEmpty { load = .loading }
        switch await context.call({ server throws(MarfaError) in try await server.appGrants() }) {
        case .success(let read):
            grants = read.sorted { ($0.lastUsedAt ?? $0.grantedAt) > ($1.lastUsedAt ?? $1.grantedAt) }
            load = .loaded
        case .failure(let failure):
            load = .failed(failure)
            return
        }
        if case .success(let read) = await context.call({ server throws(MarfaError) in try await server.appVendors() })
        {
            vendors = read
        }
    }

    /// Lowers what an app reaches.
    ///
    /// The scopes the owner saw are sent too, so a change made elsewhere meanwhile is refused and shown, not overwritten:
    /// the page reads the apps again, and the owner's next try starts from what the app holds now.
    func narrow(_ grant: AppGrant, to scopes: [String]) async {
        guard canManage else { return }
        problem = nil
        let seen = grant.scopes
        switch await context.call({ server throws(MarfaError) in
            try await server.narrow(grant: grant.id, to: scopes, expecting: seen)
        }) {
        case .success: await reload()
        case .failure(let failure):
            problem = failure
            if failure.isConflict || failure == .refused(.changedDuringCall) || failure.isGone { await reload() }
        }
    }

    // MARK: What an app keeps

    /// The first page of what the app named `vendor` keeps.
    ///
    /// Later pages follow with ``loadMoreData(of:)``.
    func showData(of vendor: String) async {
        guard canManage else { return }
        problem = nil
        dataGeneration += 1
        loadingMoreData = false
        let mine = dataGeneration
        switch await context.call({ server throws(MarfaError) in try await server.appData(vendor: vendor, limit: 50) })
        {
        case .success(let page):
            guard mine == dataGeneration else { return }
            dataVendor = vendor
            dataTypes = page.types
            dataItems = page.items
            dataNext = page.next
        case .failure(let failure): problem = failure
        }
    }

    func loadMoreData(of vendor: String) async {
        guard canManage, !loadingMoreData, dataVendor == vendor, let cursor = dataNext else { return }
        loadingMoreData = true
        let mine = dataGeneration
        defer { if mine == dataGeneration { loadingMoreData = false } }
        switch await context.call({ server throws(MarfaError) in
            try await server.appData(vendor: vendor, after: cursor, limit: 50)
        }) {
        case .success(let page):
            guard mine == dataGeneration, dataVendor == vendor else { return }
            dataItems += page.items
            dataNext = page.next
        case .failure(let failure): problem = failure
        }
    }
}
