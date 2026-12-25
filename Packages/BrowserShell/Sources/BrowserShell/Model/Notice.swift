import BrowserCore
import Foundation

/// A short message the shell shows at the foot of the window until the person dismisses it.
struct ShellNotice: Identifiable, Equatable {
    enum Kind: Equatable {
        case info
        case problem
    }

    let id = UUID()
    var text: String
    var kind: Kind = .info
    /// The words of an item action that can be undone, for the button that undoes it.
    var undo: UndoStep?
    /// The item the notice's Open button opens, such as one just added.
    var opens: String?

    static func == (lhs: ShellNotice, rhs: ShellNotice) -> Bool { lhs.id == rhs.id }
}

/// What undoes an action on items, and what redoes it.
struct UndoStep: Sendable, Identifiable {
    let id = UUID()
    /// The words on the notice's button.
    var title: String
    /// The action's name in the Edit menu, such as "Move to Bin" for Undo Move to Bin.
    var name: String
    /// What undoing does.
    var action: ItemAction
    /// What redoing does.
    var redo: ItemAction
    var ids: [String]

    /// The step that takes this one back, which a redo is.
    var reversed: UndoStep {
        UndoStep(title: title, name: name, action: redo, redo: action, ids: ids)
    }

    /// The same step for only the items in `ids`.
    func limited(to ids: Set<String>) -> UndoStep {
        UndoStep(title: title, name: name, action: action, redo: redo, ids: self.ids.filter(ids.contains))
    }
}

extension BatchResult {
    /// The items of `ids` the action changed, leaving out those that failed and those already as it asked.
    func moved(of ids: [String]) -> [String] {
        let skipped = Set(failures.map(\.id)).union(unchanged)
        return ids.filter { !skipped.contains($0) }
    }

    /// What the failures say, counted against the items the action tried, which leaves out those already as it asked.
    func failureWords(of ids: [String]) -> String? {
        failures.first.map { Words.failure($0.reason, count: failures.count, of: ids.count - unchanged.count) }
    }
}
