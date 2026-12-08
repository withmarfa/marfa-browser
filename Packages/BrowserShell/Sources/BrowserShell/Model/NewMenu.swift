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
        let creatable = types.filter { $0.creatable && seen.insert($0.id).inserted }
        let names = Self.names(of: creatable)
        let entries = Dictionary(
            creatable.map { ($0.id, Entry(id: $0.id, name: names[$0.id] ?? $0.label)) }, uniquingKeysWith: { a, _ in a }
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

    /// What a type Marfa ships is called after its label when a plugin's type has the same label.
    static let shippedName = "Marfa"

    /// The name of each type that shares its label with another, made distinct.
    ///
    /// Every type of the group takes a name after its label, so none reads as another's duplicate: a plugin's type
    /// its plugin's name, the one Marfa ships `Marfa`, and where that is not enough, the type's identifier.
    static func names(of types: [TypeEntry]) -> [String: String] {
        var result: [String: String] = [:]
        for (_, group) in Dictionary(grouping: types, by: { $0.label.lowercased() }) where group.count > 1 {
            let qualified = group.map { (type: $0, plugin: plugin(of: $0.id)) }
            let pluginNames = qualified.compactMap(\.plugin)
            for (type, plugin) in qualified {
                if let plugin, pluginNames.filter({ $0 == plugin }).count == 1 {
                    result[type.id] = "\(type.label) (\(plugin))"
                } else if plugin == nil, pluginNames.count == qualified.count - 1 {
                    result[type.id] = "\(type.label) (\(Self.shippedName))"
                } else {
                    result[type.id] = "\(type.label) (\(type.id))"
                }
            }
        }
        return result
    }

    /// The plugin a type comes from, named from the start of its identifier, or `nil` for a type Marfa ships.
    private static func plugin(of id: String) -> String? {
        guard let first = id.split(separator: ".").first, first != "core", id.contains(".") else { return nil }
        return first.prefix(1).uppercased() + first.dropFirst()
    }
}
