import AppKit
import BrowserCore
import BrowserDesign

/// A step on the model's undo manager, spent once whichever of the notice's button and the Mac's Undo runs it first.
@MainActor
final class UndoTarget {
    /// What it does, which narrows to the items an earlier run moved.
    var step: UndoStep
    var isSpent = false

    init(_ step: UndoStep) {
        self.step = step
    }
}

extension ShellModel {
    /// The step that undoes `action` on `ids`, or `nil` for an action that has none or no items to undo it on.
    static func undoStep(for action: ItemAction, ids: [String]) -> UndoStep? {
        guard !ids.isEmpty else { return nil }
        let (undoing, name): (ItemAction, DesignWords)
        switch action {
        case .archive: (undoing, name) = (.unarchive, .archive)
        case .unarchive: (undoing, name) = (.archive, .unarchive)
        case .moveToBin: (undoing, name) = (.restore, .moveToBin)
        case .restore: (undoing, name) = (.moveToBin, .restore)
        default: return nil
        }
        return UndoStep(title: Words.undo.string, name: name.string, action: undoing, redo: action, ids: ids)
    }

    /// The step whose undo is `undoing`, for a notice an item's own window handed over.
    static func undoStep(undoingWith undoing: ItemAction, ids: [String]) -> UndoStep? {
        [ItemAction.archive, .unarchive, .moveToBin, .restore]
            .lazy.compactMap { undoStep(for: $0, ids: ids) }.first { $0.action == undoing }
    }

    /// Offers the step to Command-Z and Edit > Undo, which then name it, and keeps it for the notice.
    func remember(_ step: UndoStep) {
        let target = UndoTarget(step)
        noticeUndo = target
        register(target)
    }

    private func register(_ target: UndoTarget) {
        // A step registered while the manager undoes or redoes goes to the other stack, inside the group it has open.
        let grouping = !(undoManager.isUndoing || undoManager.isRedoing)
        if grouping { undoManager.beginUndoGrouping() }
        // The manager keeps no target, so the handler holds it until the manager drops the step.
        undoManager.registerUndo(withTarget: target) { [weak self, target] _ in
            MainActor.assumeIsolated { self?.undoByManager(target) }
        }
        undoManager.setActionName(target.step.name)
        if grouping { undoManager.endUndoGrouping() }
    }

    /// Runs the notice's Undo, which leaves nothing for Command-Z to undo again.
    func undo(_ step: UndoStep) async {
        let target = noticeUndo.flatMap { $0.step.id == step.id ? $0 : nil } ?? UndoTarget(step)
        guard claim(target) else { return }
        undoManager.removeAllActions(withTarget: target)
        await perform(target.step, retrying: nil)
    }

    /// Runs a step the model's undo manager chose, for Command-Z or Edit > Undo and Redo.
    ///
    /// The step that takes it back registers as it runs, so the manager puts it where Redo or Undo finds it.
    private func undoByManager(_ target: UndoTarget) {
        guard claim(target) else { return }
        let back = UndoTarget(target.step.reversed)
        register(back)
        Task { await perform(target.step, retrying: back) }
    }

    /// Takes the step for the one that runs it, and takes its notice away.
    private func claim(_ target: UndoTarget) -> Bool {
        guard !target.isSpent else { return false }
        target.isSpent = true
        if notice?.undo?.id == target.step.id { dismissNotice() }
        return true
    }

    /// Does what the step says.
    ///
    /// When it fails for some items, the person is told and only those items are offered again. A step that finds an
    /// item already as it asks leaves it, so the step that takes this one back leaves it too.
    ///
    /// - Parameter retrying: The step registered to take this one back, which goes when this one fails.
    private func perform(_ step: UndoStep, retrying back: UndoTarget?) async {
        let result = await backend.apply(step.action, to: step.ids)
        let failed = Set(result.failures.map(\.id))
        page.selection.remove(step.ids.filter { !failed.contains($0) })
        if let problem = result.failureWords(of: step.ids) {
            showProblem(problem)
            if let back { undoManager.removeAllActions(withTarget: back) }
            register(UndoTarget(step.limited(to: failed)))
            return
        }
        let moved = result.moved(of: step.ids)
        if moved.isEmpty {
            if let back { undoManager.removeAllActions(withTarget: back) }
            Words.alreadyDone(step.action, count: step.ids.count).map { showNotice($0) }
        } else if let back, moved.count < step.ids.count {
            back.step = back.step.limited(to: Set(moved))
        }
    }
}
