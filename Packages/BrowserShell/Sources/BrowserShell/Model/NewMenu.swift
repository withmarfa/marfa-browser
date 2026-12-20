import BrowserCore
import Foundation

/// What the New menu offers: a new item of the type shown, the types made most recently, then every type.
///
/// Add Files and Add Web Address sit between Recent and All Types; they are commands, not types, so the menu's view
/// adds them.
struct NewMenu: Equatable {
    /// The most types Recent lists.
    static let recentShown = 4

    struct Entry: Equatable, Identifiable {
        var id: String
        /// The type's name, with what tells it from another type of the same name when there is one.
        var name: String
    }

    /// The type New Item (⌘N) makes.
    var first: Entry?
    /// The types made most recently that can still be made, newest first, without the first.
    var recent: [Entry]
    /// Every type that can be made, by name, for All Types.
    var all: [Entry]

    /// - Parameters:
    ///   - types: The catalog.
    ///   - shown: The type New Item makes: the type shown, or a note.
    ///   - recent: The types made most recently in this Marfa, newest first.
    init(types: [TypeEntry], shown: String, recent: [String]) {
        var seen = Set<String>()
        let makeable = types.filter { $0.makeable && seen.insert($0.id).inserted }
        let names = TypeNames.distinct(
            makeable, by: \.label,
            entries: Dictionary(types.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }))
        let entries = Dictionary(
            makeable.map { ($0.id, Entry(id: $0.id, name: names[$0.id] ?? $0.label)) }, uniquingKeysWith: { a, _ in a }
        )
        first = entries[shown]
        var listed: [Entry] = []
        for id in recent where id != shown && !listed.contains(where: { $0.id == id }) {
            if let entry = entries[id] { listed.append(entry) }
            if listed.count == Self.recentShown { break }
        }
        self.recent = listed
        all = entries.values.sorted {
            let order = $0.name.localizedStandardCompare($1.name)
            return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
        }
    }
}
