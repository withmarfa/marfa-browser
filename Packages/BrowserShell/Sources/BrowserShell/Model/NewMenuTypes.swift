import BrowserCore

/// The types the New menu offers: the ones the person makes most, then the rest.
struct NewMenuTypes: Equatable {
    /// The most types the menu lists before its Other submenu.
    static let mostListed = 8

    struct Entry: Equatable, Identifiable {
        var id: String
        /// The type's name, with what tells it from another type of the same name when there is one.
        var name: String
    }

    /// The types listed in the menu itself: those with most items first, then those with none, in the catalog's order.
    var listed: [Entry]
    /// The types in the Other submenu, in the catalog's order.
    var other: [Entry]

    /// Splits the types the person may make.
    ///
    /// - Parameters:
    ///   - types: The catalog.
    ///   - counts: How many items each type has, or `nil` while the Marfa cannot count, when the catalog's order stands.
    init(types: [TypeEntry], counts: [String: Int]?) {
        var seen = Set<String>()
        let creatable = types.filter { $0.creatable && seen.insert($0.id).inserted }
        let names = Self.names(of: creatable)
        let entries = creatable.map { Entry(id: $0.id, name: names[$0.id] ?? $0.label) }
        let used = counts.map { counts in
            entries.enumerated()
                .filter { (counts[$0.element.id] ?? 0) > 0 }
                .sorted {
                    let (a, b) = (counts[$0.element.id] ?? 0, counts[$1.element.id] ?? 0)
                    return a != b ? a > b : $0.offset < $1.offset
                }
                .map(\.element)
        }
        // A type nobody has made yet follows the ones made, so a Marfa with few items still lists eight.
        let ordered =
            used.map { used in used + entries.filter { entry in !used.contains { $0.id == entry.id } } } ?? entries
        listed = Array(ordered.prefix(Self.mostListed))
        let shown = Set(listed.map(\.id))
        other = entries.filter { !shown.contains($0.id) }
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
