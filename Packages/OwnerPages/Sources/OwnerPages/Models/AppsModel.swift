import Foundation
import Marfa
import MarfaAPI
import Observation

/// The apps the owner approved: what each reaches, when it last worked, and the data it keeps.
@MainActor @Observable
final class AppsModel {
    private(set) var load: OwnerLoad = .notLoaded
    private(set) var grants: [AppGrant] = []
    /// Why the last change was not made.
    private(set) var problem: OwnerFailure?
    /// The app the last refusal was about, so the page says why under its row.
    private(set) var problemRow: String?
    /// What the app the owner is looking at keeps, a page at a time: the counts by type, then the items read so far.
    private(set) var dataVendor: String?
    private(set) var dataTypes: [AppVendorDataType] = []
    private(set) var dataItems: [AppVendorDataItem] = []
    /// Where the next page starts, or `nil` when every item has been read.
    private(set) var dataNext: String?
    /// What the last removal of an app's data deleted and left, over all its namespaces, so the owner can finish it.
    private(set) var removal: AppDataRemovalTotal?
    /// The app whose data ``removal`` deleted.
    private(set) var removalRow: String?
    private(set) var vendorsStillInUse: [VendorStillInUse] = []

    /// The key this app reaches the Marfa with, where it signs in with a key; `nil` for an app's sign-in, and while it
    /// cannot be read.
    private(set) var ownKey: APIKey?

    private let context: OwnerContext
    /// The sign-ins and keys, read again when a change to an app ends keys it made.
    private let account: AccountModel?
    private var dataGeneration = 0
    private var loadingMoreData = false

    init(context: OwnerContext, account: AccountModel? = nil) {
        self.context = context
        self.account = account
    }

    var allowance: OwnerAllowance { context.allowance(of: .grantsManage) }
    var canManage: Bool { allowance.isAllowed }

    /// Whether `grant` is the one this app reaches the Marfa with, which the app neither narrows nor disconnects.
    func isOwn(_ grant: AppGrant) -> Bool { grant.clientID == context.clientID }

    /// Whether `grant` is the app that made the key this app reaches the Marfa with, so narrowing it or revoking its keys
    /// would end that key.
    ///
    /// The key names its app in `oauthClientID`, as its sign-in names the app's grant in `mintedBy`. While the app signs
    /// in with a key it cannot read, every app counts.
    func madeOwnKey(_ grant: AppGrant) -> Bool {
        guard context.clientID == nil else { return false }
        guard let ownKey else { return true }
        return ownKey.oauthClientID == grant.clientID
    }

    /// Whether the owner may give `grant` less access from here.
    func canNarrow(_ grant: AppGrant) -> Bool { canManage && !isOwn(grant) && !madeOwnKey(grant) }

    /// Whether disconnecting `grant` may also revoke the keys it made.
    func canRevokeKeys(of grant: AppGrant) -> Bool { !madeOwnKey(grant) }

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
        await readOwnKey()
        await readItemCounts()
    }

    private func readOwnKey() async {
        guard context.clientID == nil else {
            ownKey = nil
            return
        }
        if case .success(let key) = await context.call({ server throws(MarfaError) in try await server.currentKey() }) {
            ownKey = key
        }
    }

    private func readItemCounts() async {
        var counts: [String: Int] = [:]
        for name in Set(grants.flatMap(\.vendors)) {
            // One item is the smallest page; its counts by type cover every item the app keeps.
            if case .success(let page) = await context.call({ server throws(MarfaError) in
                try await server.appData(vendor: name, limit: 1)
            }) {
                counts[name] = page.types.reduce(0) { $0 + $1.active + $1.archived + $1.trashed }
            }
        }
        itemCounts = counts
    }

    /// How many items each app keeps for itself, by its `app.<vendor>` namespace, where it could be read.
    private(set) var itemCounts: [String: Int] = [:]

    /// How many items the app of `grant` keeps for itself, or `nil` where it could not be read.
    func itemCount(of grant: AppGrant) -> Int? {
        let names = grant.vendors
        guard !names.isEmpty else { return 0 }
        let read = names.compactMap { itemCounts[$0] }
        return read.count == names.count ? read.reduce(0, +) : nil
    }

    /// Lowers what an app reaches.
    ///
    /// The scopes the owner saw are sent too, so a change made elsewhere meanwhile is refused and shown, not overwritten:
    /// the page reads the apps again, and the owner's next try starts from what the app holds now. The Marfa ends the keys
    /// the app made beyond its new access, so the sign-ins and keys are read again too.
    func narrow(_ grant: AppGrant, to scopes: [String]) async {
        guard canNarrow(grant) else { return }
        problem = nil
        problemRow = nil
        let seen = grant.scopes
        let instance = context.instanceID
        switch await context.call({ server throws(MarfaError) in
            try await server.narrow(grant: grant.id, to: scopes, from: seen, expecting: instance)
        }) {
        case .success:
            await reload()
            await account?.keysWereRevoked()
        case .failure(let failure):
            problem = failure
            problemRow = grant.id
            if failure.isConflict || failure == .refused(.changedDuringCall) || failure.isGone { await reload() }
        }
    }

    // MARK: Disconnecting

    /// The app's name, or its client ID where it gave none.
    func appName(of grant: AppGrant) -> String { grant.clientName ?? grant.clientID }

    /// The most items the Marfa deletes with a disconnect: above it, the app's data is deleted first, on its own.
    static let disconnectDataCap = 1_000

    /// Whether the owner may delete an app's own data: it purges items and types, so it needs all three.
    var removeDataAllowance: OwnerAllowance {
        for permission in Self.removeDataNeeds where !context.allowance(of: permission).isAllowed {
            return context.allowance(of: permission)
        }
        return .allowed
    }

    static let removeDataNeeds: [InstancePermission] = [.grantsManage, .itemsPurge, .schemaWrite]

    /// Disconnects an app: its sign-in and consent end at once.
    ///
    /// The keys it made stay unless `revokingKeys`, and its own data stays unless `removingData`. Anything it added
    /// outside its own data always stays. Revoked keys leave the sign-ins and keys, which are read again.
    @discardableResult
    func disconnect(_ grant: AppGrant, revokingKeys: Bool, removingData: Bool) async -> Bool {
        guard canManage, !isOwn(grant), !revokingKeys || canRevokeKeys(of: grant),
            !removingData || removeDataAllowance.isAllowed
        else { return false }
        problem = nil
        problemRow = nil
        let data: AppDataOnDisconnect = removingData ? .remove(.ownerConfirmed) : .keep
        let instance = context.instanceID
        switch await context.call({ server throws(MarfaError) in
            try await server.disconnect(grant: grant.id, revokingKeys: revokingKeys, data: data, expecting: instance)
        }) {
        case .success(let ending):
            grants.removeAll { $0.id == grant.id }
            vendorsStillInUse = ending.vendorsStillInUse
            if revokingKeys { await account?.keysWereRevoked() }
            return true
        case .failure(let failure):
            if failure.isGone { grants.removeAll { $0.id == grant.id } }
            await refuse(failure, about: grant.id)
            return false
        }
    }

    /// Deletes for good every item and type the app keeps for itself, in each of its namespaces.
    ///
    /// Items it added outside its own data stay. A deletion that stopped part way is kept in ``removal`` so the page says
    /// what is left, and the deletion goes no further.
    func removeData(of grant: AppGrant) async {
        guard removeDataAllowance.isAllowed else { return }
        problem = nil
        problemRow = nil
        removal = nil
        removalRow = grant.id
        let instance = context.instanceID
        var total = AppDataRemovalTotal()
        defer { removal = total }
        for (index, vendor) in grant.vendors.enumerated() {
            // A namespace not reached because an earlier one stopped is counted as left, where its count is known.
            let untried = grant.vendors.dropFirst(index + 1).compactMap { itemCounts[$0] }.reduce(0, +)
            switch await context.call({ server throws(MarfaError) in
                try await server.removeAppData(vendor: vendor, .ownerConfirmed, expecting: instance)
            }) {
            case .success(let removed):
                total.removedItems += removed.removedItems
                total.remainingItems += removed.remainingItems
                if dataVendor == vendor { await showData(of: vendor) }
                if let stopped = removed.stoppedBy {
                    total.remainingItems += untried
                    problem = OwnerFailure(stopped)
                    problemRow = grant.id
                    await readItemCounts()
                    return
                }
            case .failure(let failure):
                total.remainingItems += (itemCounts[vendor] ?? 0) + untried
                await refuse(failure, about: grant.id)
                await readItemCounts()
                return
            }
        }
        await readItemCounts()
    }

    /// The other apps that could take the data of `grant`: each approved app but this one, once.
    func otherApps(than grant: AppGrant) -> [AppGrant] {
        var seen: Set<String> = [grant.clientID]
        return grants.filter { seen.insert($0.clientID).inserted }
    }

    /// Gives the data `vendor` to another app, such as the same app under a new identity.
    ///
    /// The Marfa may refuse it for the app; the page then says why under the app's row.
    func give(vendor: String, of grant: AppGrant, to clientID: String) async {
        guard canManage else { return }
        problem = nil
        problemRow = nil
        let instance = context.instanceID
        switch await context.call({ server throws(MarfaError) in
            try await server.give(vendor: vendor, to: clientID, expecting: instance)
        }) {
        case .success:
            // Each grant names the namespaces it holds, so the apps are read again to show where the data went.
            await reload()
        case .failure(let failure):
            await refuse(failure, about: grant.id)
        }
    }

    private func refuse(_ failure: OwnerFailure, about row: String) async {
        problem = failure
        problemRow = row
        await context.askForMore(failure)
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

/// What deleting an app's own data deleted and left, added up over each of its namespaces.
struct AppDataRemovalTotal: Hashable, Sendable {
    var removedItems = 0
    var remainingItems = 0
}

extension AppGrant {
    /// The most the app may do to the owner's items, from its scopes.
    ///
    /// An item scope is `<type>:read` or `<type>:write` for a type, a pattern of types, `content` or `*`; links,
    /// metadata and the profile have scopes of their own.
    var itemAccess: AccessLevel {
        let levels = scopes.compactMap { scope -> Substring? in
            guard let colon = scope.lastIndex(of: ":") else { return nil }
            let target = scope[..<colon]
            let ownFamilies = ["edge.", "metadata", "profile"]
            guard !ownFamilies.contains(where: { target.hasPrefix($0) }) else { return nil }
            return scope[scope.index(after: colon)...]
        }
        if levels.contains("write") { return .write }
        return levels.contains("read") ? .read : .none
    }

    /// Whether the app may change the Marfa's settings.
    var changesSettings: Bool { scopes.contains(InstancePermission.configManage.rawValue) }
}
