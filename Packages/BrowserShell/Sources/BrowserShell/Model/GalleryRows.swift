import Foundation

/// Where Up and Down go in the gallery, which draws each stretch of one day as rows of its own under the day's heading.
///
/// A card sits in the column of its place in its stretch, so a card is not above the card a line's worth of items
/// before it. Up and Down go to the card in the stretch above or below, in the same column, or the nearest one when
/// that stretch is shorter.
enum GalleryRows {
    /// The card `rows` rows below `current`, or above when `rows` is negative, or `current` when there are not as many
    /// rows.
    ///
    /// - Parameters:
    ///   - current: The card the selection ends at.
    ///   - rows: How many rows to move, down when positive.
    ///   - columns: How many cards a line holds.
    ///   - count: How many cards the list holds.
    ///   - runs: The stretches of one day in a line, in order, as the gallery draws them.
    static func target(
        from current: Int, rows: Int, columns: Int, count: Int, runs: (_ line: Int) -> [Range<Int>]
    ) -> Int {
        var line = current / columns
        var drawn = runs(line)
        guard var row = drawn.firstIndex(where: { $0.contains(current) }) else { return current }
        let column = current - drawn[row].lowerBound
        let lastLine = (count - 1) / columns
        for _ in 0..<abs(rows) {
            if rows > 0 {
                if row + 1 < drawn.count {
                    row += 1
                } else if line < lastLine, case let next = runs(line + 1), !next.isEmpty {
                    line += 1
                    drawn = next
                    row = 0
                } else {
                    break
                }
            } else {
                if row > 0 {
                    row -= 1
                } else if line > 0, case let before = runs(line - 1), !before.isEmpty {
                    line -= 1
                    drawn = before
                    row = before.count - 1
                } else {
                    break
                }
            }
        }
        let reached = drawn[row]
        return min(reached.lowerBound + column, reached.upperBound - 1)
    }
}
