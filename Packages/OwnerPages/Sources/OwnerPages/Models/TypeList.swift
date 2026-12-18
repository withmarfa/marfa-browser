import BrowserDesign
import Foundation
import Marfa
import SwiftUI

/// One line of the type list: a type, and how far in it sits under the type it is a subtype of.
struct TypeListLine: Hashable, Sendable, Identifiable {
    let row: TypeRow
    /// 0 for a type on the top level of its group, 1 for a subtype, and so on.
    let depth: Int

    var id: String { row.id }
}

/// The groups in the order the list shows them.
extension TypeGroup {
    static let listOrder: [TypeGroup] = [.yours, .builtIn, .fromPlugins, .fromApps]

    /// The heading the list gives the group.
    var heading: Text {
        switch self {
        case .yours: Text(Words.typeGroupYours.string)
        case .builtIn: Text(Words.typeGroupMarfa.string)
        case .fromPlugins: Text(Words.typeGroupPlugins.string)
        case .fromApps: Text(Words.typeGroupApps.string)
        }
    }
}

extension TypesModel {
    /// The lines of one group, with each subtype one step in under its parent.
    ///
    /// A type whose parent is in another group is shown at the top of its own group, so it is never left out. A parent
    /// listed in ``collapsed`` hides its subtypes.
    static func lines(of rows: [TypeRow], collapsed: Set<String> = []) -> [TypeListLine] {
        let ids = Set(rows.map(\.id))
        var lines: [TypeListLine] = []
        func add(_ row: TypeRow, depth: Int) {
            lines.append(TypeListLine(row: row, depth: depth))
            guard !collapsed.contains(row.id) else { return }
            for child in rows where child.type.parent == row.id {
                add(child, depth: depth + 1)
            }
        }
        for row in rows where !(row.type.parent.map(ids.contains) ?? false) {
            add(row, depth: 0)
        }
        return lines
    }

    /// The family of colour a type's icon is drawn in, from the type and the types above it.
    static func family(of type: ItemType, in rows: [TypeRow]) -> TypeFamily {
        var ancestors: [String] = []
        var next = type.parent
        while let parent = next, !ancestors.contains(parent), parent != type.id {
            ancestors.append(parent)
            next = rows.first { $0.id == parent }?.type.parent
        }
        return TypeFamily.of(type: type.id, ancestors: ancestors, isFromPlugin: type.origin == .plugin)
    }

    /// Whether a type has subtypes, which keeps it from being deleted.
    static func hasSubtypes(_ id: String, in rows: [TypeRow]) -> Bool {
        rows.contains { $0.type.parent == id }
    }

    /// How many types have this one as their parent, which the list shows after its name.
    static func subtypeCount(_ id: String, in rows: [TypeRow]) -> Int {
        rows.count { $0.type.parent == id }
    }
}
