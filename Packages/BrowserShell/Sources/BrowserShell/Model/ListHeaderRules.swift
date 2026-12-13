import BrowserCore

/// What tops a list in each state of the page: which tabs it keeps and when it gives them up.
enum ListHeaderRules {
    /// The type tabs after All.
    ///
    /// A list with no items has nothing to switch between, so it keeps only All. A narrowed list keeps them, since the
    /// person chose a type or a filter that left it empty and can still change it.
    ///
    /// Where the counts are known, a type with no items is not shown unless it is the one chosen.
    static func typeTabs(
        _ types: [TypeEntry], itemCount: Int, isNarrowed: Bool, counts: [String: Int]? = nil, chosen: String? = nil
    ) -> [TypeEntry] {
        guard !(itemCount == 0 && !isNarrowed) else { return [] }
        guard let counts else { return types }
        return types.filter { counts[$0.id, default: 0] > 0 || $0.id == chosen }
    }

    /// The number on the All tab.
    ///
    /// It is the Marfa's count of the list where it has one, else the list's own total while no type is chosen. It is
    /// never the rows read.
    static func allCount(counted: Int?, chosen: String?, total: Int?) -> Int? {
        counted ?? (chosen == nil ? total : nil)
    }

    /// The number on the tab of `type`.
    ///
    /// It is the Marfa's count where it has them, else the list's own total on the type chosen. It is never the rows
    /// read.
    static func typeCount(of type: String, counts: [String: Int]?, chosen: String?, total: Int?) -> Int? {
        counts.map { $0[type] ?? 0 } ?? (chosen == type ? total : nil)
    }

    /// The words under a collection's name for how many it holds, or `nil` while that is not known.
    static func collectionCount(total: Int?) -> String? {
        total.map(Words.itemCount)
    }

    /// Whether the header is a compact title and a count instead of tabs: a list folded beside an open item is too
    /// narrow for them.
    ///
    /// The Bin and the places that are not lists keep their own headers.
    static func foldsToTitle(_ place: Place, besideItem: Bool) -> Bool {
        guard besideItem else { return false }
        switch place {
        case .allItems, .library, .feed, .tag, .view, .type, .collection: return true
        case .home, .bin, .views, .yourMarfa: return false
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
