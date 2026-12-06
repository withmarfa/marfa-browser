import BrowserCore
import Foundation

/// The items a person opened lately, newest first, kept on this Mac for one Marfa.
///
/// What is kept is only item IDs, under the Marfa's instance ID, so two Marfas never share a list and the list is gone
/// with the Mac's own settings. An ID whose item no longer exists is dropped when the list is read against what exists.
struct RecentItems: Equatable {
    /// The most items kept.
    static let limit = 30

    private let defaults: UserDefaults
    private let key: String
    private(set) var ids: [String]

    init(instanceID: String, defaults: UserDefaults = .standard) {
        self.defaults = defaults
        key = Self.key(for: instanceID)
        ids = defaults.stringArray(forKey: key) ?? []
    }

    static func key(for instanceID: String) -> String { "shell.recentItems.\(instanceID)" }

    /// Puts the item first, and keeps the list to ``limit``.
    mutating func opened(_ id: String) {
        ids.removeAll { $0 == id }
        ids.insert(id, at: 0)
        if ids.count > Self.limit { ids.removeLast(ids.count - Self.limit) }
        save()
    }

    mutating func forget(_ gone: some Collection<String>) {
        guard !gone.isEmpty else { return }
        let before = ids
        ids.removeAll { gone.contains($0) }
        if ids != before { save() }
    }

    /// The rows of the recent items that exist, in the order they were opened.
    ///
    /// - Parameter found: The rows read for ``ids``. An ID with no row here is skipped.
    func ordered(_ found: [ItemRow]) -> [ItemRow] {
        let byID = Dictionary(found.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return ids.compactMap { byID[$0] }
    }

    private func save() {
        defaults.set(ids, forKey: key)
    }
}
