import BrowserCore

import enum Marfa.Tier

/// Which of Move to Library and Move to Feed apply to some items: a move applies when one of them is not already
/// where it goes.
struct SelectionMoves: Equatable {
    var toLibrary: Bool
    var toFeed: Bool

    /// - Parameter tiers: Each item's tier, or `nil` for an item whose tier is not known, which either move may apply to.
    init(tiers: some Sequence<Tier?>) {
        toLibrary = tiers.contains { $0 != .library }
        toFeed = tiers.contains { $0 != .feed }
    }
}

extension PageModel {
    /// Which moves apply to the selected items.
    ///
    /// The tier the list's query names answers for every item; else each selected item's row among those read does,
    /// so the whole list is never read. An item whose row is not read could be in either, so both moves apply to it.
    var selectionMoves: SelectionMoves {
        guard let listing else { return SelectionMoves(tiers: []) }
        if let tier = listing.query.filters.tier { return SelectionMoves(tiers: [tier]) }
        var read: [String: Tier?] = [:]
        for index in viewport.window(count: listing.count) ?? 0..<0 {
            if let row = listing.row(at: index) { read[row.id] = row.tier }
        }
        return SelectionMoves(tiers: selection.ids.map { read[$0] ?? nil })
    }
}
