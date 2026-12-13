import Foundation

/// A view the person types into that is not a text field or a text view, such as the item editor's web view.
///
/// While one holds the keyboard, Edit > Undo and Redo are its own, as they are for a text field.
@MainActor
public protocol TypingSurface: AnyObject {
    /// The surface's own history, which Edit > Undo and Redo follow, or `nil` while Edit > Undo goes down the
    /// responder chain to the view's undo manager.
    var typingHistory: TypingHistory? { get }
}

extension TypingSurface {
    public var typingHistory: TypingHistory? { nil }
}

/// What Edit > Undo and Redo need of a surface that keeps a history of its own.
public struct TypingHistory {
    public let canUndo: Bool
    public let canRedo: Bool
    public let undo: @MainActor () -> Void
    public let redo: @MainActor () -> Void

    public init(
        canUndo: Bool, canRedo: Bool, undo: @escaping @MainActor () -> Void, redo: @escaping @MainActor () -> Void
    ) {
        self.canUndo = canUndo
        self.canRedo = canRedo
        self.undo = undo
        self.redo = redo
    }
}

extension Notification.Name {
    /// A surface's own history, or whether it answers with it, changed, so Edit > Undo and Redo are drawn again.
    public static let typingHistoryDidChange = Notification.Name("MarfaBrowser.typingHistoryDidChange")
}
