import Foundation

/// The items opened most recently in one Marfa, newest first, which the palette shows before anything is typed.
///
/// It is kept in `UserDefaults` under the Marfa's instance ID, so each Marfa has its own and every window of a Marfa
/// reads the same. It holds item IDs only; whoever shows them reads the items.
@MainActor
public struct RecentItems {
    /// How many items it keeps by default.
    public nonisolated static let defaultLimit = 20
    /// The most it can keep: the most values a filter's `in` takes, so one read finds them all.
    public nonisolated static let mostLimit = 50

    public let instanceID: String
    /// How many items it keeps; an older one goes when a new one comes.
    public let limit: Int
    private let defaults: UserDefaults

    /// - Parameters:
    ///   - instanceID: The Marfa's instance ID.
    ///   - limit: How many items to keep, from 1 to ``mostLimit``.
    ///   - defaults: Where they are kept.
    public init(instanceID: String, limit: Int = defaultLimit, defaults: UserDefaults = .standard) {
        self.instanceID = instanceID
        self.limit = min(max(limit, 1), Self.mostLimit)
        self.defaults = defaults
    }

    /// The key the IDs are kept under.
    public nonisolated static func key(_ instanceID: String) -> String { "recentItems.\(instanceID)" }

    /// The IDs, the most recently opened first, at most ``limit``.
    public var ids: [String] {
        Array((defaults.stringArray(forKey: Self.key(instanceID)) ?? []).prefix(limit))
    }

    /// How many items it keeps now, which Settings shows.
    public var count: Int { ids.count }

    /// Puts `id` first, taking it from where it was, and lets the oldest go past ``limit``.
    public func record(_ id: String) {
        guard !id.isEmpty else { return }
        var ids = self.ids.filter { $0 != id }
        ids.insert(id, at: 0)
        defaults.set(Array(ids.prefix(limit)), forKey: Self.key(instanceID))
    }

    /// Forgets every item this Marfa kept.
    public func clear() {
        defaults.removeObject(forKey: Self.key(instanceID))
    }
}
