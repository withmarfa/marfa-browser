import Foundation
import Marfa
import MarfaAPI
import Observation

/// The apps the owner approved: what each reaches, when it last worked, and the data it keeps.
@MainActor @Observable
public final class AppsModel {
    public private(set) var load: OwnerLoad = .notLoaded
    public private(set) var grants: [AppGrant] = []
    public private(set) var vendors: [AppVendor] = []
    /// Why the last change was not made.
    public private(set) var problem: OwnerFailure?
    /// What the app the owner is looking at keeps, a page at a time: the counts by type, then the items read so far.
    public private(set) var dataVendor: String?
    public private(set) var dataTypes: [AppVendorDataType] = []
    public private(set) var dataItems: [AppVendorDataItem] = []
    /// Where the next page starts, or `nil` when every item has been read.
    public private(set) var dataNext: String?
    /// What the last removal of an app's data left, so the owner can finish it.
    public private(set) var removal: AppDataRemoval?
    public private(set) var vendorsStillInUse: [VendorStillInUse] = []

    private let context: OwnerContext
    private var dataGeneration = 0
    private var loadingMoreData = false

    public init(context: OwnerContext) {
        self.context = context
    }

    public var allowance: OwnerAllowance { context.allowance(of: .grantsManage) }
    public var canManage: Bool { allowance.isAllowed }
    /// Deleting an app's data for good needs the permission that empties the bin as well.
    public var canDeleteData: Bool { canManage && context.allowance(of: .itemsPurge).isAllowed }

    public func reload() async {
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

    /// What an app reaches, as the words the owner reads.
    public func access(of grant: AppGrant) -> AccessSummary {
        AccessSummary(scopes: grant.scopes)
    }

    /// Lowers what an app reaches.
    ///
    /// The scopes the owner saw are sent too, so a change made elsewhere meanwhile is refused and shown, not overwritten:
    /// the page reads the apps again, and the owner's next try starts from what the app holds now.
    public func narrow(_ grant: AppGrant, to scopes: [String]) async {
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

    /// Ends an app's access.
    ///
    /// Its keys and data are kept unless the owner chose to remove them.
    public func disconnect(_ grant: AppGrant, revokingKeys: Bool = false, removingData: Bool = false) async {
        guard canManage, !removingData || canDeleteData else { return }
        problem = nil
        let data: AppDataOnDisconnect = removingData ? .remove(.ownerConfirmed) : .keep
        switch await context.call({ server throws(MarfaError) in
            try await server.disconnect(grant: grant.id, revokingKeys: revokingKeys, data: data)
        }) {
        case .success(let ending):
            grants.removeAll { $0.id == grant.id }
            vendorsStillInUse = ending.vendorsStillInUse
        case .failure(let failure):
            problem = failure
        }
    }

    // MARK: What an app keeps

    /// The first page of what the app named `vendor` keeps.
    ///
    /// Later pages follow with ``loadMoreData(of:)``.
    public func showData(of vendor: String) async {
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

    public func loadMoreData(of vendor: String) async {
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

    /// Deletes everything the app keeps, for good.
    ///
    /// A stop part way is kept in ``removal`` with what was left.
    public func deleteData(of vendor: String) async {
        guard canDeleteData else { return }
        problem = nil
        let instance = context.instanceID
        switch await context.call({ server throws(MarfaError) in
            try await server.removeAppData(vendor: vendor, .ownerConfirmed, expecting: instance)
        }) {
        case .success(let result):
            removal = result
            if result.isComplete {
                dataGeneration += 1
                loadingMoreData = false
                dataItems = []
                dataTypes = []
                dataNext = nil
            }
        case .failure(let failure):
            problem = failure
        }
    }

    /// Gives what the app keeps to another app.
    public func give(vendor: String, to clientID: String) async {
        guard canManage else { return }
        problem = nil
        let instance = context.instanceID
        switch await context.call({ server throws(MarfaError) in
            try await server.give(vendor: vendor, to: clientID, expecting: instance)
        }) {
        case .success(let moved):
            if let index = vendors.firstIndex(where: { $0.vendor == vendor }) { vendors[index] = moved }
        case .failure(let failure):
            problem = failure
        }
    }
}

/// What a list of access scopes reaches, in the owner's terms: the owner permissions among them, and what each pattern may
/// do.
public struct AccessSummary: Hashable, Sendable {
    public struct Entry: Hashable, Sendable, Identifiable {
        public let pattern: String
        public var level: AccessLevel
        public var id: String { pattern }
    }

    public let entries: [Entry]
    public let permissions: [InstancePermission]

    public init(scopes: [String]) {
        var order: [String] = []
        var levels: [String: AccessLevel] = [:]
        var held: [InstancePermission] = []
        for scope in scopes {
            if let permission = InstancePermission(rawValue: scope) {
                held.append(permission)
                continue
            }
            guard let colon = scope.lastIndex(of: ":") else { continue }
            let pattern = String(scope[..<colon])
            let level: AccessLevel
            switch scope[scope.index(after: colon)...] {
            case "read": level = .read
            case "write": level = .write
            default: continue
            }
            if levels[pattern] == nil { order.append(pattern) }
            levels[pattern] = (levels[pattern] == .write || level == .write) ? .write : .read
        }
        entries = order.map { Entry(pattern: $0, level: levels[$0] ?? .none) }
        permissions = held
    }

    /// The scopes that hold what `pattern` may do lowered to `level`, and nothing widened.
    ///
    /// What was a write becomes a read where no read stands beside it, so "read only" never sends nothing for the
    /// pattern.
    public static func narrowed(_ scopes: [String], pattern: String, to level: AccessLevel) -> [String] {
        let read = pattern + ":read"
        let write = pattern + ":write"
        let held: AccessLevel = scopes.contains(write) ? .write : scopes.contains(read) ? .read : .none
        switch (held, level) {
        case (.write, .read), (.write, .none), (.read, .none): break
        default: return scopes
        }
        var narrowed: [String] = []
        for scope in scopes {
            switch scope {
            case write: if level == .read, !scopes.contains(read) { narrowed.append(read) }
            case read: if level != .none { narrowed.append(scope) }
            default: narrowed.append(scope)
            }
        }
        return narrowed
    }

    /// `scopes` without one owner permission.
    public static func removing(_ permission: InstancePermission, from scopes: [String]) -> [String] {
        scopes.filter { $0 != permission.rawValue }
    }
}
