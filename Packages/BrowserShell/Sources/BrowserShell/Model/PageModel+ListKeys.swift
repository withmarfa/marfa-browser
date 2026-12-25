import BrowserCore
import Foundation
import Marfa

/// Where a place's list was left: the item at its top, or the row an item was opened from, and that row's place.
struct ListSpot: Equatable {
    var itemID: String
    var index: Int
    /// Whether the row is the one an item was opened from, which has only to be in view and not at the top.
    var isOpened: Bool

    /// How far from `index` the item is looked for when the list returns, so a list of any size costs the same.
    static let radius = 100
}

extension PageModel {
    /// Moves the selection as `move` says in a list laid out as `grid`, and returns the row it reached, or `nil` when
    /// the list holds none.
    ///
    /// A move that ends at the last row while only the list's first rows are listed waits for the rest, and then
    /// brings the row it reached into view itself. A move to the end of the list goes nowhere when the rest cannot be
    /// read.
    ///
    /// After Escape it moves on from the row the selection was cleared at, not from an end of the list.
    @discardableResult
    func moveSelection(_ move: ListMove, extending: Bool, grid: ListGrid = .list) -> Int? {
        guard let listing, listing.count > 0 else { return nil }
        let count = listing.count
        let current =
            selection.cursorIndex(count: count, idAt: listing.id(at:))
            ?? selection.resumeIndex(count: count, idAt: listing.id(at:))
        var target = move.target(
            from: current, count: count, grid: grid, page: viewport.pageItems(columns: grid.columns))
        if case .rows(let rows) = move, let current {
            target = lines(grid).item(rows, linesFrom: current)
        }
        if target == count - 1,
            waitsForWholeList({ page in
                page.moveSelection(move, extending: extending, grid: grid).map(page.reveal)
            })
        {
            return nil
        }
        // Back from no row at all goes to the last one, as End does.
        if target == count - 1, move == .last || current == nil, saysWholeListIsUnread() { return nil }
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
    /// It waits while the list is hidden or being put back where it was, so the rows that go and come with it do not
    /// replace the place, and it reads the rows the scroll view shows, not the rows drawn, which a lazy list keeps beyond
    /// the screen. The row an item was opened from stays the place while it is in view.
    func keepListSpot() {
        guard !isRestoringListSpot, !holdsPlace, !placeIsHidden, let listing, let top = viewport.top,
            let id = listing.id(at: top)
        else { return }
        if let spot = listSpots[place], spot.isOpened, viewport.visible.contains(spot.index),
            listing.id(at: spot.index) == spot.itemID
        {
            return
        }
        listSpots[place] = ListSpot(itemID: id, index: top, isOpened: false)
    }

    /// Keeps the row an item is opened from as where this place's list was left, so it is in view when the list comes
    /// back, and returns whether the list holds it.
    @discardableResult
    func keepOpenedRow(_ id: String) -> Bool {
        guard let listing,
            let index = selection.index(of: id, count: listing.count, idAt: listing.id(at:))
        else { return false }
        listSpots[place] = ListSpot(itemID: id, index: index, isOpened: true)
        return true
    }

    /// Keeps the row the selection ends at as where this place's list was left, when that row is on screen or a line
    /// from it in a list laid out as `grid`.
    func keepSelectedRowInView(grid: ListGrid) {
        guard selectedRowIsNearView(grid: grid), let listing,
            let index = selection.cursorIndex(count: listing.count, idAt: listing.id(at:)),
            let id = listing.id(at: index)
        else { return }
        keepOpenedRow(id)
    }

    /// The row to scroll to when this place's list appears again, and whether it goes to the top, or `nil` for a place
    /// not left before.
    ///
    /// The item is looked for only near where it was. When it is not there, the row at its old place stands in.
    func listSpotToRestore() -> ListScrollTarget? {
        guard let listing, listing.count > 0, let spot = listSpots[place] else { return nil }
        return ListScrollTarget(
            index: index(of: spot, in: listing) ?? min(spot.index, listing.count - 1), atTop: !spot.isOpened)
    }

    private func index(of spot: ListSpot, in listing: any ItemListing) -> Int? {
        ListSelection.locate(
            spot.itemID, near: spot.index, count: listing.count, radius: ListSpot.radius, idAt: listing.id(at:))
    }

    /// Where the list of the place just entered goes: where it was left, or its top for a place not left before.
    ///
    /// It waits a turn for the rows to be laid out, then until the listing lists the row it was left at or has stopped
    /// reading. It returns `nil` when the wait is cancelled, as when the place moves again.
    func listSpotToPutBack() async -> ListScrollTarget? {
        await Task.yield()
        for await canPutBack in Observations({ @MainActor [self] in canPutListBack }) where canPutBack { break }
        guard !Task.isCancelled else { return nil }
        return listSpotToRestore() ?? ListScrollTarget(index: 0, atTop: true)
    }

    private var canPutListBack: Bool {
        guard let listing else { return false }
        guard listing.count > 0 else { return !listing.isLoading && listing.completeness != .partial }
        guard listing.isListingMore, let spot = listSpots[place] else { return true }
        return index(of: spot, in: listing) != nil
    }

    /// The list's view has put the list back where it was, or found nothing to put back.
    ///
    /// The place is kept again from the next rows the scroll view reports, not from those it reported before it moved.
    func restoredListSpot() {
        isRestoringListSpot = false
    }

    /// Where the list is put back when it is shown again after an item filled the page: the row an item was opened from
    /// when that row is not in view, and otherwise the row at its top.
    ///
    /// It waits a turn for the rows to be laid out and reads no row. It returns `nil` when the list is not shown again, or
    /// the row an item was opened from is in view.
    func spotToReturnTo() async -> ListScrollTarget? {
        await Task.yield()
        guard !Task.isCancelled, !placeIsHidden, holdsPlace, let spot = listSpots[place] else { return nil }
        if spot.isOpened, viewport.visible.contains(spot.index) { return nil }
        return listSpotToRestore()
    }

    /// The list is shown again and is where it was, so its place is kept from what it shows.
    func returnedToPlace() {
        holdsPlace = false
    }
}

extension PageModel {
    /// The ID of the open item once the Marfa no longer holds it, or `nil` while it is there or not yet read.
    var goneOpenItemID: String? {
        guard let watcher, case .missing = watcher.status else { return nil }
        return watcher.itemID
    }

    /// A selected row reports where it sits in the scroll view, or that it no longer does.
    func rowPlaced(_ index: Int, at place: ListViewport.RowPlace?) { viewport.place(index, at: place) }

    /// A row no longer drawn takes back the place it reported, leaving one that another row at its index reported since.
    func rowGone(_ index: Int, from place: ListViewport.RowPlace?) {
        if viewport.places[index] == place { viewport.place(index, at: nil) }
    }

    /// Whether the row the selection ends at is on screen or a line from it, for a list laid out as `grid`, or shows in
    /// the scroll view at all, as under the selection bar, which can cover more than a line.
    func selectedRowIsNearView(grid: ListGrid) -> Bool {
        if selectedRowPlace?.isShown == true { return true }
        guard let listing,
            let index = selection.cursorIndex(count: listing.count, idAt: listing.id(at:)),
            let first = viewport.top, let last = viewport.visible.max()
        else { return false }
        let lines = lines(grid)
        return (lines.line(of: first) - 1)...(lines.line(of: last) + 1) ~= lines.line(of: index)
    }

    /// Where the row the selection ends at sits, once it is drawn, and whether it shows above the selection bar.
    var selectedRowPlace: (index: Int, place: ListViewport.RowPlace, isShown: Bool, isClear: Bool)? {
        guard let listing,
            let index = selection.cursorIndex(count: listing.count, idAt: listing.id(at:)),
            let place = viewport.places[index]
        else { return nil }
        return (index, place, viewport.isShown(place), viewport.isClear(place))
    }

    /// Takes the open item out of the selection once it is gone.
    ///
    /// The selection bar then does not count an item the list no longer holds. It names that ID alone and reads no row.
    func dropGoneOpenItemFromSelection() {
        guard let id = goneOpenItemID, selection.contains(id) else { return }
        selection.remove([id])
    }
}

/// A row of the list to scroll to, and whether it goes to the top of the view or only into it.
struct ListScrollTarget: Equatable {
    var index: Int
    var atTop: Bool
}
