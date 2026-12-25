import BrowserCore

import enum Marfa.Completeness

extension PageModel {
    private var homeLists: [any ItemListing] {
        [marfa.overview, homeLibrary, homeFeed, homeAllItems].compactMap(\.self)
    }

    /// How many items a list on Home holds, or `nil` until every list on Home is whole, so the counts show together.
    func homeCount(of listing: (any ItemListing)?) -> Int? {
        homeLists.contains { $0.completeness == .partial } ? nil : listing?.total
    }

    /// The line at the foot of Home that says how many items All Items lists or that the copy is still filling, or
    /// `nil` while a whole copy's lists are being read.
    var homeSummary: String? {
        homeCount(of: homeAllItems).map(Words.itemCount)
            ?? (homeLists.contains(where: marfa.isFilling) ? Words.stillFilling.string : nil)
    }
}
