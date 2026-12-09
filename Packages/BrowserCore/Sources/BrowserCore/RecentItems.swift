import Foundation

/// The items opened most recently in one Marfa, newest first, which the palette shows before anything is typed.
///
/// It is kept in `UserDefaults` under the Marfa's instance ID, so each Marfa has its own and every window of a Marfa
/// reads the same. It holds item IDs only; whoever shows them reads the items. It always keeps ``mostLimit``, so no
/// caller can cut the list short; one that shows fewer takes a prefix of ``ids``.
@MainActor
public struct RecentItems {
    /// How many items it keeps: the most values a filter's `in` takes, so one read finds them all.
    public nonisolated static let mostLimit = 50

    public let instanceID: String
    private let defaults: UserDefaults

    /// - Parameters:
    ///   - instanceID: The Marfa's instance ID.
    ///   - defaults: Where they are kept.
    public init(instanceID: String, defaults: UserDefaults = .standard) {
        self.instanceID = instanceID
        self.defaults = defaults
    }

    /// The key the IDs are kept under.
    public nonisolated static func key(_ instanceID: String) -> String { "recentItems.\(instanceID)" }

    /// The IDs, the most recently opened first, at most ``mostLimit``.
    public var ids: [String] {
        Array((defaults.stringArray(forKey: Self.key(instanceID)) ?? []).prefix(Self.mostLimit))
    }

    /// How many items it keeps now, which Settings shows.
    public var count: Int { ids.count }

    /// Puts `id` first, taking it from where it was, and lets the oldest go past ``mostLimit``.
    public func record(_ id: String) {
        guard !id.isEmpty else { return }
        var ids = self.ids.filter { $0 != id }
        ids.insert(id, at: 0)
        defaults.set(Array(ids.prefix(Self.mostLimit)), forKey: Self.key(instanceID))
    }

    /// Forgets every item this Marfa kept.
    public func clear() {
        defaults.removeObject(forKey: Self.key(instanceID))
    }
}
