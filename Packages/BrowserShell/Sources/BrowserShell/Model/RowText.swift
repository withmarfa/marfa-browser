import BrowserCore
import BrowserDesign
import Foundation
import Marfa

/// The types the shell knows by name, so a row can say `Note` for `core.note`.
struct TypeNames: Sendable {
    private let entries: [String: TypeEntry]

    init(_ types: [TypeEntry] = []) {
        entries = Dictionary(types.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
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
