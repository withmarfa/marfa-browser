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
    /// The item's row as the Marfa's own Bin lists it, for an item the copy does not hold.
    @ObservationIgnored private let binRow: @MainActor () -> ItemRow?

    /// - Parameter binRow: The item's row in the Bin's list, where the item was opened from it. An item the copy does
    ///   not hold is shown in the Bin from it, rather than as gone.
    init(itemID: String, source: any ItemListingSource, binRow: @escaping @MainActor () -> ItemRow? = { nil }) {
        self.itemID = itemID
        self.binRow = binRow
        listing = PlaceQuery.item(withID: itemID).map { source.listing(for: $0) }
    }

    /// Where the item stands, which stays as it was last read while the listing reads again.
    ///
    /// A listing drops its rows when it reads again, and for a moment holds none. The page keeps its editor through
    /// that, because an editor that is taken away and made again loses the person's place in the text.
    var status: Status {
        guard let listing else { return binRow().map(Status.inBin) ?? .missing }
        if listing.count > 0, let row = listing.row(at: 0), row.id == itemID {
            seen = row
            return Self.status(of: row)
        }
        if listing.count == 0, !listing.isLoading, let row = binRow() { return .inBin(row) }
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
        return listing.count == 0 && !listing.isLoading && listing.completeness != .complete && binRow() == nil
    }

    /// The version of the item as this Mac's copy holds it now, or `nil` while the copy holds no row for it.
    ///
    /// An item only the Marfa's own Bin lists has none, so a window of its own could not show it.
    var heldVersion: Int64? {
        guard let listing, listing.count > 0, listing.row(at: 0)?.id == itemID else { return nil }
        return listing.version(at: 0)
    }

    /// The row of the item as last read, which the page keeps showing while it reads again.
    var row: ItemRow? {
        switch status {
        case .present(let row), .inBin(let row): row
        case .loading, .missing: nil
        }
    }
}
