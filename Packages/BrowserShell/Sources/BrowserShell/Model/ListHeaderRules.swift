import BrowserCore

/// What tops a list in each state of the page: which tabs it keeps and when it gives them up.
enum ListHeaderRules {
    /// The type tabs after All.
    ///
    /// A list with no items has nothing to switch between, so it keeps only All. A narrowed list keeps them, since the
    /// person chose a type or a filter that left it empty and can still change it.
    static func typeTabs(_ types: [TypeEntry], itemCount: Int, isNarrowed: Bool) -> [TypeEntry] {
        itemCount == 0 && !isNarrowed ? [] : types
    }

    /// Whether the header is a title and a count instead of tabs: a list folded beside an open item is too narrow for
    /// them.
    static func foldsToTitle(_ place: Place, besideItem: Bool) -> Bool {
        guard besideItem else { return false }
        switch place {
        case .allItems, .library, .feed, .tag, .view: return true
        case .home, .type, .collection, .bin, .search, .yourMarfa: return false
        }
    }
}
