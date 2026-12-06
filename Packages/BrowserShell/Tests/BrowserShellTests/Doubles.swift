import BrowserCore
import Foundation
import Marfa
import Observation

@testable import BrowserShell

/// A listing over rows in memory that counts what the shell asks of it.
@MainActor
@Observable
final class FakeListing: ItemListing {
    var query: ItemQuery
    var rows: [ItemRow]
    var completeness: Completeness = .complete
    var isLoading = false
    var error: (any Error)?
    var connection: CopyConnection = .following

    @ObservationIgnored private(set) var rowReads: Set<Int> = []
    @ObservationIgnored private(set) var prefetched: [Range<Int>] = []
    @ObservationIgnored private(set) var queries: [ItemQuery] = []

    init(query: ItemQuery = ItemQuery(), rows: [ItemRow] = []) {
        self.query = query
        self.rows = rows
    }

    var count: Int { rows.count }

    func id(at index: Int) -> String? { rows.indices.contains(index) ? rows[index].id : nil }

    func row(at index: Int) -> ItemRow? {
        guard rows.indices.contains(index) else { return nil }
        rowReads.insert(index)
        return rows[index]
    }

    func prefetch(_ visible: Range<Int>) { prefetched.append(visible) }

    func change(to query: ItemQuery) {
        queries.append(query)
        self.query = query
    }

    func refresh() async {}
}

/// A source that makes a ``FakeListing`` for each query and keeps it, so a test reaches the listing the shell made.
@MainActor
final class FakeSource: ItemListingSource {
    var made: [FakeListing] = []
    /// Every row the Marfa holds, which a listing picks its own from.
    var world: [ItemRow] = []

    func listing(for query: ItemQuery) -> any ItemListing {
        let listing = FakeListing(query: query, rows: world)
        made.append(listing)
        return listing
    }
}

extension ItemRow {
    static func make(
        _ id: String, title: String? = nil, type: String = "core.note", tier: Tier? = .library, state: ItemState = .active,
        updated: Date = Date(timeIntervalSince1970: 1_000_000)
    ) -> ItemRow {
        ItemRow(
            id: id, title: title ?? "Item \(id)", type: type, tier: tier, state: state, sourceName: nil, created: updated,
            updated: updated, occurred: updated)
    }
}
