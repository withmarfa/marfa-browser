import BrowserCore

/// The types the sidebar lists under Items: the ones in use, most used first, with a type's subtypes folded under it.
struct SidebarType: Equatable, Identifiable {
    var type: TypeEntry
    /// How many items the type holds with its subtypes, or `nil` while the Marfa cannot count.
    var count: Int?
    var children: [SidebarType]

    var id: String { type.id }

    /// Whether the type unfolds to show others.
    var isParent: Bool { !children.isEmpty }

    /// The types in use, as a tree.
    ///
    /// - Parameters:
    ///   - types: The catalog.
    ///   - counts: The count of each type with its subtypes, or `nil` while the Marfa cannot count, when every type is
    ///     listed in the catalog's order, with no count.
    ///   - leaving: A type that has a section of its own.
    static func tree(of types: [TypeEntry], counts: [String: Int]?, leaving excluded: String?) -> [SidebarType] {
        let listed = types.filter { $0.id != excluded && (counts == nil || (counts?[$0.id] ?? 0) > 0) }
        let ids = Set(listed.map(\.id))
        let order = Dictionary(
            listed.enumerated().map { ($0.element.id, $0.offset) }, uniquingKeysWith: { first, _ in first })
        let byParent = Dictionary(grouping: listed) { type in
            type.parent.flatMap { $0 != type.id && ids.contains($0) ? $0 : nil }
        }

        func nodes(under parent: String?, seen: Set<String>) -> [SidebarType] {
            let siblings = (byParent[parent] ?? []).filter { !seen.contains($0.id) }
            let made = siblings.map { type in
                SidebarType(
                    type: type, count: counts?[type.id], children: nodes(under: type.id, seen: seen.union([type.id])))
            }
            guard counts != nil else { return made }
            return made.sorted {
                let (a, b) = ($0.count ?? 0, $1.count ?? 0)
                return a != b ? a > b : (order[$0.id] ?? 0) < (order[$1.id] ?? 0)
            }
        }
        return nodes(under: nil, seen: [])
    }
}
