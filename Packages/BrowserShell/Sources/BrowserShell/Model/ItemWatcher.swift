import BrowserCore
import Marfa
import Observation

/// Follows one item that is open, so the page can say when it is gone.
///
/// An item deleted elsewhere is not an error: the page says so and the list moves on. The watcher holds a listing of
/// that one item in any state, so it hears of a delete, a move to the bin and a purge.
@MainActor
@Observable
final class ItemWatcher {
    enum Status: Equatable {
        /// The item has not been read yet.
        case loading
        case present(ItemRow)
        /// The item is in the bin.
        case inBin(ItemRow)
        /// The copy holds no such item, and it is whole, so the item is gone.
        case missing
    }

    let itemID: String
    @ObservationIgnored private let listing: (any ItemListing)?
    @ObservationIgnored private var seen: ItemRow?

    init(itemID: String, source: any ItemListingSource) {
        self.itemID = itemID
        listing = PlaceQuery.item(withID: itemID).map { source.listing(for: $0) }
    }

    var status: Status {
        guard let listing else { return .missing }
        if listing.count > 0, let row = listing.row(at: 0), row.id == itemID {
            seen = row
            return row.state == .trashed ? .inBin(row) : .present(row)
        }
        if listing.count == 0, listing.completeness == .complete, !listing.isLoading { return .missing }
        if listing.count == 0, seen != nil, !listing.isLoading { return .missing }
        return .loading
    }

    /// The row of the item as last read, which the page keeps showing while it reads again.
    var row: ItemRow? {
        switch status {
        case .present(let row), .inBin(let row): row
        case .loading, .missing: nil
        }
    }
}
