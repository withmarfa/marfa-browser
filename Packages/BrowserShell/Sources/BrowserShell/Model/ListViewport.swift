import CoreGraphics
import Foundation

/// Which rows of a list are on screen, and the rows to read ahead of them.
///
/// The list reports the rows its scroll view shows, so what a list of any size asks the listing for follows the screen.
/// A lazy list draws rows beyond the screen and keeps them a while, so the rows drawn are not the rows seen.
struct ListViewport: Equatable {
    /// How many rows beyond the ones on screen are read ahead, each way.
    static let margin = 25

    /// How much of a row counts it as on screen: more than a sliver of it.
    static let seenThreshold = 0.5

    /// Where a row sits in the scroll view, and the part of the scroll view that shows rows.
    struct RowPlace: Equatable {
        var frame: CGRect
        var area: CGRect
    }

    private(set) var visible: Set<Int> = []
    /// Where the selected rows sit, as each reports it while it is drawn.
    private(set) var places: [Int: RowPlace] = [:]
    /// How much of the scroll view's foot the selection bar covers.
    private(set) var foot: CGFloat = 0

    mutating func appeared(_ index: Int) { visible.insert(index) }
    mutating func disappeared(_ index: Int) { visible.remove(index) }

    /// Takes `rows` as the ones on screen.
    mutating func show(_ rows: Set<Int>) { visible = rows }

    mutating func place(_ index: Int, at place: RowPlace?) { places[index] = place }

    mutating func cover(foot: CGFloat) { self.foot = foot }

    /// Whether the row at `place` shows above the selection bar: its top in the scroll view, and its foot above the bar
    /// or, for a row taller than what the bar leaves, at least its top.
    ///
    /// The area a row reports ends where the bar starts, since the list's foot keeps the bar's room as a margin. A row
    /// lies a fraction of a point off where a scroll puts it, since the list estimates the heights of rows it has not
    /// drawn, so a point either way still counts.
    func isClear(_ place: RowPlace) -> Bool {
        let floor = place.area.maxY + 1
        guard place.frame.minY >= place.area.minY - 1 else { return false }
        return place.frame.maxY <= floor || (place.frame.height > floor - place.area.minY && place.frame.minY < floor)
    }

    /// Whether any of the row at `place` shows in the scroll view, under the selection bar included, which is not the
    /// same as above the bar.
    func isShown(_ place: RowPlace) -> Bool {
        place.frame.maxY > place.area.minY && place.frame.minY < place.area.maxY + foot
    }

    /// Whether rows are reported on screen and none is within a few screens of the row at `index`.
    func isFar(from index: Int) -> Bool { !visible.isEmpty && !visible.contains { abs($0 - index) <= Self.farAway } }

    /// More rows than a few screens hold.
    private static let farAway = 200

    /// The first row on screen, or `nil` while none is.
    var top: Int? { visible.min() }

    /// How many items a page moves in a list whose lines hold `columns` items: the lines on screen less one, so the
    /// last line seen leads the next page, and never less than a line.
    func pageItems(columns: Int) -> Int {
        let lines = Set(visible.map { $0 / columns }).count
        return max(1, lines - 1) * columns
    }

    /// The rows to have read: those on screen and ``margin`` rows beyond them, within a list of `count` rows.
    func window(count: Int) -> Range<Int>? {
        guard let first = visible.min(), let last = visible.max(), count > 0 else { return nil }
        let lower = max(0, first - Self.margin)
        let upper = min(count, last + 1 + Self.margin)
        return lower < upper ? lower..<upper : nil
    }
}
