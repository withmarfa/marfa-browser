import Foundation
import Marfa
import MarfaAPI
import Observation

/// Where the owner's dismissals of what needs attention are kept, on this Mac.
@MainActor
protocol AttentionDismissals: AnyObject {
    /// The identifiers of the items the owner dismissed.
    func dismissed() -> Set<String>
    /// Keeps `ids` as the dismissed items.
    func keep(_ ids: Set<String>)
}

/// Dismissals kept for the length of the run.
@MainActor
final class MemoryDismissals: AttentionDismissals {
    private var ids: Set<String>

    init(_ ids: Set<String> = []) {
        self.ids = ids
    }

    func dismissed() -> Set<String> { ids }
    func keep(_ ids: Set<String>) { self.ids = ids }
}

/// The part of the Overview that one read answers.
enum OverviewRead: Hashable, Sendable, CaseIterable {
    case overview, attention, update, usage
}

/// The Overview of the owner's Marfa: its name and address, the release it runs, whether an update is waiting, how much it
/// holds and what needs the owner's attention.
@MainActor @Observable
final class OverviewModel {
    private(set) var load: OwnerLoad = .notLoaded
    private(set) var overview: InstanceOverview?
    private(set) var update: UpdateStatus?
    private(set) var usage: StorageUsage?
    private(set) var attention: [AttentionItem] = []
    /// Why one part of the page could not be read, so the rest of the page still shows.
    private(set) var failures: [OverviewRead: OwnerFailure] = [:]
    /// One line about how this Mac follows the Marfa, which the app sets from the data layer.
    var syncLine: String?

    private let context: OwnerContext
    private let dismissals: any AttentionDismissals
    private var dismissedIDs: Set<String>

    /// How many items of attention the Home page lists.
    static let homeLimit = 3

    init(context: OwnerContext, dismissals: any AttentionDismissals = MemoryDismissals()) {
        self.context = context
        self.dismissals = dismissals
        dismissedIDs = dismissals.dismissed()
    }

    /// What the owner may do about the parts that need `instance.read`.
    var healthAllowance: OwnerAllowance { context.allowance(of: .instanceRead) }

    var name: String? { overview?.name }

    /// Everything that needs attention, apart from what the owner dismissed.
    var needsAttention: [AttentionItem] { attention.filter { !dismissedIDs.contains($0.id) } }

    /// What Home lists: at most three.
    var onHome: [AttentionItem] { Array(needsAttention.prefix(Self.homeLimit)) }

    func reload() async {
        if overview == nil { load = .loading }
        failures = [:]
        switch await context.call({ server throws(MarfaError) in try await server.overview() }) {
        case .success(let read):
            overview = read
            load = .loaded
        case .failure(let failure):
            failures[.overview] = failure
            load = .failed(failure)
        }
        guard healthAllowance.isAllowed else { return }
        switch await context.call({ server throws(MarfaError) in try await server.attention() }) {
        case .success(let read):
            attention = read
            // An item that is gone is forgotten, so the same concern raised again shows again.
            let current = Set(read.map(\.id))
            if !dismissedIDs.isSubset(of: current) {
                dismissedIDs.formIntersection(current)
                dismissals.keep(dismissedIDs)
            }
        case .failure(let failure): failures[.attention] = failure
        }
        switch await context.call({ server throws(MarfaError) in try await server.updateStatus() }) {
        case .success(let read): update = read
        case .failure(let failure): failures[.update] = failure
        }
        switch await context.call({ server throws(MarfaError) in try await server.storageUsage() }) {
        case .success(let read): usage = read
        case .failure(let failure): failures[.usage] = failure
        }
    }

    /// Hides an item on this Mac until the Marfa raises something new.
    func dismiss(_ item: AttentionItem) {
        dismissedIDs.insert(item.id)
        dismissals.keep(dismissedIDs)
    }

    /// Whether a newer release than the one the Marfa runs is waiting.
    var updateAvailable: Bool { update?.isAvailable == true }

    /// Starting an update restarts the Marfa, so it needs `instance.maintain`.
    var updateAllowance: OwnerAllowance { context.allowance(of: .instanceMaintain) }

    /// Reads the release status again. The Marfa looks for a new release on its own schedule, so this reads what it has
    /// found; no call asks it to look now.
    func checkForUpdates() async {
        switch await context.call({ server throws(MarfaError) in try await server.updateStatus() }) {
        case .success(let read):
            update = read
            failures[.update] = nil
        case .failure(let failure):
            failures[.update] = failure
        }
    }

    /// Starts the update to the newest release, then keeps the status it answers.
    func startUpdate() async {
        guard updateAllowance.isAllowed else { return }
        switch await context.call({ server throws(MarfaError) in try await server.startUpdate() }) {
        case .success(let read):
            update = read
            failures[.update] = nil
        case .failure(let failure):
            failures[.update] = failure
        }
    }
}
