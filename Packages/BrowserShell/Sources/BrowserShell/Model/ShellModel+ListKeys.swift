import BrowserCore
import Foundation

/// Where a place's list was left: the item at its top, or the row an item was opened from, and that row's place.
struct ListSpot: Equatable {
    var itemID: String
    var index: Int
    /// Whether the row is the one an item was opened from, which has only to be in view and not at the top.
    var isOpened: Bool

    /// How far from `index` the item is looked for when the list returns, so a list of any size costs the same.
    static let radius = 100
}

extension ShellModel {
    /// Moves the selection as `move` says in a list laid out as `grid`, and returns the row it reached, or `nil` when
    /// the list holds none.
    @discardableResult
    func moveSelection(_ move: ListMove, extending: Bool, grid: ListGrid = .list) -> Int? {
        guard let listing, listing.count > 0 else { return nil }
        let count = listing.count
        let current = selection.cursorIndex(count: count, idAt: listing.id(at:))
        let target = move.target(
            from: current, count: count, grid: grid, page: viewport.pageItems(columns: grid.columns))
        return selection.move(to: target, extending: extending, count: count, idAt: listing.id(at:))
    }

    /// Whether letters were typed a moment ago, so the next one adds to them.
    var isTypingToSelect: Bool { typedPrefix.isActive(at: now()) }

    /// Selects the first row whose name starts with what has been typed, and returns where it is, or `nil` when none
    /// does.
    ///
    /// It looks only at the rows the list has asked the listing for, which are the rows on screen and a margin, and a
    /// row it already selected stays selected while it still matches.
    @discardableResult
    func typeToSelect(_ characters: String) -> Int? {
        guard let listing, let window = viewport.window(count: listing.count) else { return nil }
        let typed = typedPrefix.add(characters, at: now())
        func starts(_ index: Int) -> Bool {
            guard let row = listing.row(at: index) else { return false }
            return RowText.name(row).range(of: typed, options: [.anchored, .caseInsensitive, .diacriticInsensitive])
                != nil
        }
        if let current = selection.cursorIndex(count: listing.count, idAt: listing.id(at:)), window.contains(current),
            starts(current)
        {
            return current
        }
        guard let index = window.first(where: starts), let id = listing.id(at: index) else { return nil }
        selection.select(only: id, at: index)
        return index
    }

    /// Keeps the first row on screen as where this place's list was left.
    ///
    /// It waits while the list is being put back where it was, so the first rows drawn do not replace the place.
    func keepListSpot() {
        guard !isRestoringListSpot, let listing, let top = viewport.top, let id = listing.id(at: top) else { return }
        listSpots[place] = ListSpot(itemID: id, index: top, isOpened: false)
    }

    /// Keeps the row an item is opened from as where this place's list was left, so it is in view when the list comes
    /// back.
    func keepOpenedRow(_ id: String) {
        guard let listing,
            let index = selection.index(of: id, count: listing.count, idAt: listing.id(at:))
        else { return }
        listSpots[place] = ListSpot(itemID: id, index: index, isOpened: true)
    }

    /// The row to scroll to when this place's list appears again, and whether it goes to the top, or `nil` for a place
    /// not left before.
    ///
    /// The item is looked for only near where it was. When it is not there, the row at its old place stands in.
    func listSpotToRestore() -> (index: Int, atTop: Bool)? {
        guard let listing, listing.count > 0, let spot = listSpots[place] else { return nil }
        let found = ListSelection.locate(
            spot.itemID, near: spot.index, count: listing.count, radius: ListSpot.radius, idAt: listing.id(at:))
        return (found ?? min(spot.index, listing.count - 1), !spot.isOpened)
    }

    /// The list's view has put the list back where it was, or found nothing to put back.
    func restoredListSpot() {
        isRestoringListSpot = false
        keepListSpot()
    }
}
