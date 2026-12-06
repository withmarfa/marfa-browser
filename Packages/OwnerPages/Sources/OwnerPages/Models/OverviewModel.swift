import Foundation
import Marfa
import MarfaAPI
import Observation

/// Where the owner's dismissals of what needs attention are kept, on this Mac.
@MainActor
public protocol AttentionDismissals: AnyObject {
    /// The identifiers of the items the owner dismissed.
    func dismissed() -> Set<String>
    /// Keeps `ids` as the dismissed items.
    func keep(_ ids: Set<String>)
}

/// Dismissals kept for the length of the run.
@MainActor
public final class MemoryDismissals: AttentionDismissals {
    private var ids: Set<String>

    public init(_ ids: Set<String> = []) {
        self.ids = ids
    }

    public func dismissed() -> Set<String> { ids }
    public func keep(_ ids: Set<String>) { self.ids = ids }
}

/// Dismissals kept in the app's settings, one list for each Marfa, since a Marfa's identifier is never shared.
@MainActor
public final class DefaultsDismissals: AttentionDismissals {
    private let key: String
    private let defaults: UserDefaults

    public init(instanceID: String, defaults: UserDefaults = .standard) {
        key = "dismissedAttention.\(instanceID)"
        self.defaults = defaults
    }

    public func dismissed() -> Set<String> { Set(defaults.stringArray(forKey: key) ?? []) }
    public func keep(_ ids: Set<String>) { defaults.set(ids.sorted(), forKey: key) }
}

/// The part of the Overview that one read answers.
public enum OverviewRead: Hashable, Sendable, CaseIterable {
    case overview, attention, update, usage
}

/// The Overview of the owner's Marfa: its name and address, the release it runs, whether an update is waiting, how much it
/// holds and what needs the owner's attention.
@MainActor @Observable
public final class OverviewModel {
    public private(set) var load: OwnerLoad = .notLoaded
    public private(set) var overview: InstanceOverview?
    public private(set) var update: UpdateStatus?
    public private(set) var usage: StorageUsage?
    public private(set) var attention: [AttentionItem] = []
    /// Why one part of the page could not be read, so the rest of the page still shows.
    public private(set) var failures: [OverviewRead: OwnerFailure] = [:]
    /// One line about how this Mac follows the Marfa, which the app sets from the data layer.
    public var syncLine: String?

    private let context: OwnerContext
    private let dismissals: any AttentionDismissals
    private var dismissedIDs: Set<String>

    /// How many items of attention the Home page lists.
    public static let homeLimit = 3

    public init(context: OwnerContext, dismissals: any AttentionDismissals = MemoryDismissals()) {
        self.context = context
        self.dismissals = dismissals
        dismissedIDs = dismissals.dismissed()
    }

    /// What the owner may do about the parts that need `instance.read`.
    public var healthAllowance: OwnerAllowance { context.allowance(of: .instanceRead) }

    public var name: String? { overview?.name }
    /// The release the Marfa runs.
    public var release: String? { overview?.version ?? update?.release }
    /// The address the Marfa is reached at.
    public var address: String { context.server.url.absoluteString }

    /// The release an update would install, when it is newer than the one running.
    public var updateAvailable: String? {
        guard let update, update.isAvailable, let latest = update.latest?.release else { return nil }
        guard let offered = PluginVersion(latest), let running = PluginVersion(update.release) else { return latest }
        return offered > running ? latest : nil
    }

    /// How many items the Marfa holds.
    public var itemCount: Int? { overview?.total }

    /// The bytes the Marfa's files take.
    public var fileBytes: Int64? { usage?.files.bytes }

    /// Everything that needs attention, apart from what the owner dismissed.
    public var needsAttention: [AttentionItem] { attention.filter { !dismissedIDs.contains($0.id) } }

    /// What Home lists: at most three.
    public var onHome: [AttentionItem] { Array(needsAttention.prefix(Self.homeLimit)) }

    public func reload() async {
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
    public func dismiss(_ item: AttentionItem) {
        dismissedIDs.insert(item.id)
        dismissals.keep(dismissedIDs)
    }

    /// Shows every dismissed item again.
    public func restoreDismissed() {
        dismissedIDs = []
        dismissals.keep([])
    }
}
