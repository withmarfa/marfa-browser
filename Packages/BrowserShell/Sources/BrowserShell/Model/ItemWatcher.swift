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

    /// Where the item stands, which stays as it was last read while the listing reads again.
    ///
    /// A listing drops its rows when it reads again, and for a moment holds none. The page keeps its editor through
    /// that, because an editor that is taken away and made again loses the person's place in the text.
    var status: Status {
        guard let listing else { return .missing }
        if listing.count > 0, let row = listing.row(at: 0), row.id == itemID {
            seen = row
            return Self.status(of: row)
        }
        if listing.count > 0 || listing.isLoading { return seen.map(Self.status(of:)) ?? .loading }
        if listing.completeness == .complete || seen != nil { return .missing }
        return .loading
    }

    private static func status(of row: ItemRow) -> Status {
        row.state == .trashed ? .inBin(row) : .present(row)
    }

    /// Whether the item is not on this Mac yet: its copy is still arriving and has not yet held it.
    var hasNotArrived: Bool {
        guard let listing, seen == nil else { return false }
        return listing.count == 0 && !listing.isLoading && listing.completeness != .complete
    }

    /// The row of the item as last read, which the page keeps showing while it reads again.
    var row: ItemRow? {
        switch status {
        case .present(let row), .inBin(let row): row
        case .loading, .missing: nil
        }
    }
}
