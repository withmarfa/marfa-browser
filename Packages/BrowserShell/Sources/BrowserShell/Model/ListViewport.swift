import Foundation

/// Which rows of a list are on screen, and the rows to read ahead of them.
///
/// The list reports each row as it appears and disappears, so what a list of any size asks the listing for follows the
/// screen.
struct ListViewport: Equatable {
    /// How many rows beyond the ones on screen are read ahead, each way.
    static let margin = 25

    private(set) var visible: Set<Int> = []

    mutating func appeared(_ index: Int) { visible.insert(index) }
    mutating func disappeared(_ index: Int) { visible.remove(index) }
    mutating func reset() { visible = [] }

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
