import BrowserCore

import enum Marfa.Completeness

extension PageModel {
    /// Whether the copy is still filling, so none of Home's counts is final.
    ///
    /// A count of a listing that is partial can fall as well as rise while the first catch-up reads, so Home shows none.
    var homeIsFilling: Bool {
        [marfa.overview, homeLibrary, homeFeed, homeAllItems].contains { $0?.completeness == .partial }
    }

    /// How many items a list on Home holds, or `nil` while the copy is filling.
    func homeCount(of listing: (any ItemListing)?) -> Int? {
        homeIsFilling ? nil : listing?.count
    }

    /// The line at the foot of Home that says how many items All Items lists, or that the copy is still filling.
    var homeSummary: String {
        homeCount(of: homeAllItems).map(Words.itemCount) ?? Words.stillFilling.string
    }
}
