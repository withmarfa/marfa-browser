import BrowserCore
import BrowserDesign
import Foundation
import Observation

import struct Marfa.ListFilters
import struct Marfa.Sort

/// What a new item's Collections menu lists: the collections by name, or those the Marfa finds for the words typed.
///
/// With nothing typed it reads the first rows of a list of the collections in the order of their names, so nothing
/// reads the whole list; Search finds any of the rest.
@MainActor
@Observable
final class CollectionChoices {
    /// The most collections the menu lists at once.
    static let shown = 50

    var query = "" {
        didSet { if query != oldValue { find() } }
    }
    /// The collections found for the words typed, until the words change.
    private(set) var found: [NamedChoice] = []

    @ObservationIgnored private let listing: any ItemListing
    @ObservationIgnored private let search: any ItemSearch
    @ObservationIgnored private var searching: Task<Void, Never>?

    init(listings: any ItemListingSource, search: any ItemSearch) {
        var filters = ListFilters()
        filters.types = [MarfaTypes.collection]
        filters.states = [.active]
        listing = listings.listing(
            for: ItemQuery(filters: filters, sort: Sort(field: .property(name: "title"), direction: .ascending)))
        self.search = search
    }

    /// The rows the menu shows now.
    var rows: [NamedChoice] {
        guard Self.isBlank(query) else { return found }
        return (0..<min(listing.count, Self.shown)).compactMap { index in
            listing.row(at: index).map { NamedChoice(id: $0.id, name: RowText.name($0)) }
        }
    }

    /// Searches after a short pause, and keeps the rows shown until the new ones arrive.
    private func find() {
        searching?.cancel()
        let words = query
        guard !Self.isBlank(words) else {
            found = []
            return
        }
        searching = Task { [weak self, search] in
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled else { return }
            let hits = (try? await search.search(words, types: [MarfaTypes.collection], limit: Self.shown)) ?? []
            guard !Task.isCancelled, let self, self.query == words else { return }
            self.found = hits.map { NamedChoice(id: $0.row.id, name: RowText.name($0.row)) }
        }
    }

    private static func isBlank(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
