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

/// Where the keyboard is in the list of types, and what each arrow key does there, as in a Mac outline list.
///
/// Up and Down move between the lines shown, across the groups. Right shows a type's subtypes, and on a type already
/// showing them moves to the first. Left hides them, and on a subtype moves to its parent.
@MainActor struct TypeListCursor: Equatable {
    enum Key { case up, down, left, right }

    /// The type the keyboard is on, or `nil` before it is on any.
    var current: String?
    /// The types whose subtypes are hidden.
    var collapsed: Set<String>

    /// Every line the list shows, with its groups in order.
    func lines(of rows: [TypeRow]) -> [TypeListLine] {
        TypeGroup.listOrder.flatMap { group in
            TypesModel.lines(of: rows.filter { $0.group == group }, collapsed: collapsed)
        }
    }

    /// Moves as `key` says.
    ///
    /// Before the keyboard is on a type, or once its type is gone, Up goes to the last line and any other key to the
    /// first.
    mutating func press(_ key: Key, in rows: [TypeRow]) {
        let lines = lines(of: rows)
        guard let index = lines.firstIndex(where: { $0.id == current }) else {
            current = (key == .up ? lines.last : lines.first)?.id
            return
        }
        let line = lines[index]
        let next = lines.indices.contains(index + 1) ? lines[index + 1] : nil
        let hasSubtypes = TypesModel.hasSubtypes(line.id, in: rows.filter { $0.group == line.row.group })
        let isOpen = hasSubtypes && !collapsed.contains(line.id)
        switch key {
        case .up:
            if index > 0 { current = lines[index - 1].id }
        case .down:
            if let next { current = next.id }
        case .right:
            if hasSubtypes && !isOpen {
                collapsed.remove(line.id)
            } else if let next, isOpen, next.depth > line.depth {
                current = next.id
            }
        case .left:
            if isOpen {
                collapsed.insert(line.id)
            } else if line.depth > 0, let parent = line.row.type.parent {
                current = parent
            }
        }
    }

    /// Shows or hides a type's subtypes, as its chevron does, and moves the keyboard to the type if it was on a subtype
    /// that is now hidden.
    mutating func toggle(_ id: String, in rows: [TypeRow]) {
        collapsed.formSymmetricDifference([id])
        if let current, !lines(of: rows).contains(where: { $0.id == current }) { self.current = id }
    }
}
