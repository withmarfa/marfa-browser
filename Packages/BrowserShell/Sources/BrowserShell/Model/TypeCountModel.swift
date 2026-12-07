import BrowserCore
import Foundation
import Observation

/// How many items each type tab above a list would show, read from the Marfa for the list's narrowing.
///
/// The counts are the Marfa's, so there are none while it cannot be reached, and never an old count beside a new
/// narrowing.
@MainActor
@Observable
final class TypeCountModel {
    /// The count of each type with the types beneath it, or `nil` while the counts are not known.
    private(set) var byType: [String: Int]?
    /// The count of every item the narrowing selects, or `nil` while it is not known.
    private(set) var total: Int?
    @ObservationIgnored private var loaded: ItemQuery?

    /// Reads the counts for `query`, which holds no type narrowing, and keeps what it read.
    ///
    /// A query that differs from the one last read clears the counts first. The same query read again keeps the
    /// counts shown until the new ones arrive. A failed read clears them.
    func load(_ query: ItemQuery, types: [TypeEntry], from counting: any ItemCounting) async {
        if loaded != query {
            byType = nil
            total = nil
            loaded = nil
        }
        do {
            let own = try await counting.typeCounts(for: query)
            guard !Task.isCancelled else { return }
            byType = TypeCounts.including(subtypes: own, in: types)
            total = TypeCounts.all(own)
            loaded = query
        } catch {
            guard !Task.isCancelled else { return }
            byType = nil
            total = nil
            loaded = nil
        }
    }
}
