import BrowserCore
import BrowserDesign
import Foundation
import Marfa

/// The types the shell knows by name, so a row can say `Note` for `core.note`.
struct TypeNames: Sendable {
    /// What a type Marfa ships is called after its name when another type has the same name.
    static let shippedName = "Marfa"
    /// The namespaces of the types Marfa ships.
    private static let shippedNamespaces: Set<Substring> = ["core", "system", "marfa"]

    private let entries: [String: TypeEntry]
    private let shownLabels: [String: String]
    private let shownPlurals: [String: String]

    init(_ types: [TypeEntry] = []) {
        entries = Dictionary(types.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        shownLabels = Self.distinct(types, by: \.label, entries: entries)
        shownPlurals = Self.distinct(types, by: \.plural, entries: entries)
    }

    func entry(_ id: String) -> TypeEntry? { entries[id] }

    /// The type's name in the singular.
    ///
    /// A type the shell has not read yet is named from its identifier, so a row never shows a blank.
    func label(_ id: String) -> String {
        entries[id]?.label ?? Self.name(fromIdentifier: id)
    }

    func plural(_ id: String) -> String {
        entries[id]?.plural ?? Self.name(fromIdentifier: id)
    }

    /// The type's name in the singular, with what tells it from another type of the same name when there is one.
    ///
    /// A menu, a tab or a title that offers a type uses it; a row that names an item's type uses ``label(_:)``.
    func shownLabel(_ id: String) -> String { shownLabels[id] ?? label(id) }

    /// The type's name in the plural, with what tells it from another type of the same name when there is one.
    func shownPlural(_ id: String) -> String { shownPlurals[id] ?? plural(id) }

    /// The types in the order of their shown plural names.
    func byShownPlural(_ types: [TypeEntry]) -> [TypeEntry] {
        types.sorted { shownPlural($0.id).localizedStandardCompare(shownPlural($1.id)) == .orderedAscending }
    }

    func isFile(_ id: String) -> Bool { entries[id]?.isFile ?? false }

    /// The type's family of color, from the type and the types it sits beneath.
    func family(_ id: String) -> TypeFamily {
        var ancestors: [String] = []
        var next = entries[id]?.parent
        while let parent = next, !ancestors.contains(parent), parent != id {
            ancestors.append(parent)
            next = entries[parent]?.parent
        }
        return TypeFamily.of(type: id, ancestors: ancestors)
    }

    /// The name of each type that shares it with another, made distinct, by the type's identifier.
    ///
    /// Every type of the group takes a name after its own, so none reads as another's duplicate: the plugin's or
    /// namespace's name, such as `Tasks (Tickets)`, `Marfa` for a type Marfa ships, and where that is not enough, the
    /// type's identifier.
    static func distinct(
        _ types: [TypeEntry], by name: KeyPath<TypeEntry, String>, entries: [String: TypeEntry]
    ) -> [String: String] {
        var result: [String: String] = [:]
        for (_, group) in Dictionary(grouping: types, by: { $0[keyPath: name].lowercased() }) where group.count > 1 {
            let qualified = group.map { (type: $0, by: qualifier(of: $0.id, entries: entries)) }
            for (type, by) in qualified {
                let isUnique = qualified.filter { $0.by == by }.count == 1
                result[type.id] = "\(type[keyPath: name]) (\(isUnique ? by : type.id))"
            }
        }
        return result
    }

    /// What tells a type from another of the same name: `Marfa` for a type Marfa ships, the plural of a plugin's
    /// family under `common`, such as `Tickets`, or the name of the type's namespace.
    private static func qualifier(of id: String, entries: [String: TypeEntry]) -> String {
        let parts = id.split(separator: ".")
        guard let first = parts.first, parts.count > 1 else { return id }
        if shippedNamespaces.contains(first) { return shippedName }
        let root = first == "common" && parts.count > 2 ? "\(first).\(parts[1])" : String(first)
        return entries[root]?.plural ?? name(fromIdentifier: root)
    }

    /// `core.web_page` as `Web page`.
    static func name(fromIdentifier id: String) -> String {
        let last = id.split(separator: ".").last.map(String.init) ?? id
        let words = last.replacing("_", with: " ").replacing("-", with: " ")
        return words.prefix(1).uppercased() + words.dropFirst()
    }
}

/// The words a row shows for an item.
enum RowText {
    /// The item's name, or `Untitled` when it has none.
    static func name(_ row: ItemRow) -> String { name(title: row.title) }

    /// A name, or `Untitled` for none.
    static func name(title: String?) -> String {
        guard let title, hasName(title: title) else { return Words.untitled.string }
        return title
    }

    /// Whether a title is a name, and not empty or only spaces.
    static func hasName(title: String?) -> Bool {
        !(title ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    static func tier(_ tier: Tier?) -> String? {
        switch tier {
        case .library: Words.library.string
        case .feed: Words.feed.string
        case nil: nil
        }
    }

    /// What a row's tier column shows: the tier, or the item's state in the tier's place for an item that is not active.
    static func tierLabel(_ row: ItemRow) -> (name: String, style: TierLabel.Style)? {
        if row.state != .active {
            return (Words.stateName(row.state), .outline)
        }
        return tier(row.tier).map { ($0, row.tier == .feed ? .feed : .library) }
    }

    /// The name of the source that wrote the item, or `nil` for an item that has none.
    static func source(_ row: ItemRow) -> String? {
        guard let name = row.sourceName, !name.isEmpty else { return nil }
        return name
    }

    /// The date a list shows beside a name, which follows the order the list is in.
    static func date(of row: ItemRow, sort: SortChoice) -> Date {
        switch sort {
        case .created: row.created
        case .edited: row.updated
        case .date: row.occurred
        case .lastActivity: row.lastActivity
        }
    }
}
