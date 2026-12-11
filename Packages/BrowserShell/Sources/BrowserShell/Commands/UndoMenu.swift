import AppKit
import BrowserCore
import Observation

/// What Edit > Undo and Redo do and say.
///
/// While text holds the keyboard they are the text's own: they go down the responder chain and read the title and
/// state from the first responder's undo manager. Otherwise they run the steps of item actions, which the model keeps
/// on a manager of its own, apart from the window's, so typing's Redo is never touched.
@MainActor
struct UndoRouting {
    private let textManager: UndoManager?
    private let itemManager: UndoManager?
    let holdsText: Bool

    /// - Parameters:
    ///   - firstResponder: What holds the keyboard in the key window.
    ///   - items: The model's undo manager, or `nil` when the key window has no model.
    init(firstResponder: NSResponder?, items: UndoManager?) {
        holdsText = Self.holdsText(firstResponder)
        textManager = holdsText ? firstResponder?.undoManager : nil
        itemManager = items
    }

    /// Whether `responder` is a text view that can be typed into, or part of a view the person types into.
    ///
    /// A web view that only shows a page is not text: only the item editor's is (`TypingSurface`).
    static func holdsText(_ responder: NSResponder?) -> Bool {
        if let text = responder as? NSTextView { return text.isEditable }
        var view = responder as? NSView
        while let current = view {
            if current is TypingSurface { return true }
            view = current.superview
        }
        return false
    }

    private var manager: UndoManager? { holdsText ? textManager : itemManager }

    var undoTitle: String { manager?.undoMenuItemTitle ?? Self.plainUndo }
    var redoTitle: String { manager?.redoMenuItemTitle ?? Self.plainRedo }
    var canUndo: Bool { manager?.canUndo ?? false }
    var canRedo: Bool { manager?.canRedo ?? false }

    func undo() {
        if holdsText {
            NSApp.sendAction(Selector(("undo:")), to: nil, from: nil)
        } else {
            itemManager?.undo()
        }
    }

    func redo() {
        if holdsText {
            NSApp.sendAction(Selector(("redo:")), to: nil, from: nil)
        } else {
            itemManager?.redo()
        }
    }

    private static var plainUndo: String { Words.undo.string }
    private static var plainRedo: String { Words.redo.string }

    /// What the two items show, to tell when the menu must be drawn again.
    // periphery:ignore - Equality compares each field, which tells SwiftUI when to run again.
    struct Snapshot: Equatable {
        var undoTitle: String
        var redoTitle: String
        var canUndo: Bool
        var canRedo: Bool
    }

    var snapshot: Snapshot {
        Snapshot(undoTitle: undoTitle, redoTitle: redoTitle, canUndo: canUndo, canRedo: canRedo)
    }
}

/// Keeps the Undo and Redo items of the Edit menu current.
///
/// The menu's commands cannot see which view holds the keyboard or what an undo manager holds, so this draws them again
/// when the items would read differently, after each window update and each change to an undo manager.
@MainActor @Observable
final class UndoMenu {
    private(set) var revision = 0
    /// The window's model, which the menu's body sets from the focused scene.
    @ObservationIgnored var model: ShellModel?
    @ObservationIgnored private var shown: UndoRouting.Snapshot?
    @ObservationIgnored private var observers: [any NSObjectProtocol] = []

    init() {
        let names: [Notification.Name] = [
            NSWindow.didUpdateNotification, .NSUndoManagerDidUndoChange, .NSUndoManagerDidRedoChange,
            .NSUndoManagerDidCloseUndoGroup,
        ]
        observers = names.map { name in
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            }
        }
    }

    isolated deinit {
        observers.forEach(NotificationCenter.default.removeObserver)
    }

    /// What the items do now, for the first responder of the key window.
    func routing(for model: ShellModel?) -> UndoRouting {
        UndoRouting(firstResponder: NSApp.keyWindow?.firstResponder, items: model?.undoManager)
    }

    private func refresh() {
        let now = routing(for: model).snapshot
        guard now != shown else { return }
        shown = now
        revision += 1
    }
}
