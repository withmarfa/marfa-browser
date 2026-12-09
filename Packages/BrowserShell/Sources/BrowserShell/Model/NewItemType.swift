import BrowserCore

import enum Marfa.Tier

/// What a new item is made as before the person chooses: the type and tier of where they are.
///
/// Quick Add and the palette's Return on words that match nothing both start from it, in a browser window and in the
/// panel over another app.
enum NewItemType {
    /// The type of the place shown, or the one type the list is narrowed to, or a note, or the first that can be made
    /// here.
    ///
    /// - Parameter narrowed: The types the window's list is narrowed to; none where there is no list.
    static func shown(place: Place, narrowed: [String], types: [TypeEntry]) -> String {
        if case .type(let id) = place, types.first(where: { $0.id == id })?.makeable != false {
            return id
        }
        if let type = narrowed.first, narrowed.count == 1, types.first(where: { $0.id == type })?.makeable == true {
            return type
        }
        return types.first { $0.id == MarfaTypes.note && $0.makeable }?.id ?? types.first { $0.makeable }?.id
            ?? MarfaTypes.note
    }

    /// The tier a new item lands in: the Feed where the Feed is shown, and otherwise the Library.
    static func tier(for place: Place) -> Tier {
        place == .feed ? .feed : .library
    }
}
