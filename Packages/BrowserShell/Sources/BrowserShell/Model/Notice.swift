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

/// What undoes an action on items.
struct UndoStep: Sendable {
    var title: String
    var action: ItemAction
    var ids: [String]
}
