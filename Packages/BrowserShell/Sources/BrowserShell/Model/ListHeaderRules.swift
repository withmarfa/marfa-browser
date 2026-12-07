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

    /// Whether the header is a compact title and a count instead of tabs: a list folded beside an open item is too
    /// narrow for them.
    ///
    /// The Bin and the places that are not lists keep their own headers.
    static func foldsToTitle(_ place: Place, besideItem: Bool) -> Bool {
        guard besideItem else { return false }
        switch place {
        case .allItems, .library, .feed, .tag, .view, .type, .collection: return true
        case .home, .bin, .search, .yourMarfa: return false
        }
    }

    /// Where the chevron beside a folded collection's or type's title goes: up to the list of its kind.
    static func parent(of place: Place) -> Place? {
        switch place {
        case .collection: .type(BarPlace.collectionType)
        case .type(let id) where id != BarPlace.collectionType: .allItems
        default: nil
        }
    }
}
