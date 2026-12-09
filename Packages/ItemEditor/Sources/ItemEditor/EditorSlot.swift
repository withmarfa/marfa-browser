import Observation

/// An editor of one item, which saves its text before it goes.
@MainActor
protocol ItemEditing: AnyObject {
    func start() async
    /// Saves the editor's text and lets it go. A second call waits for the first.
    func stop() async
    /// Stops the editor as its pane goes, such as when its window closes, and tells the person at once of text it could
    /// not save, since the notices that would say so go with the pane.
    func close() async
}

/// The editor a pane shows.
///
/// Each item has its own pane, so the editor of the item before goes with its pane, at the
/// same time as this one opens.
@MainActor
@Observable
final class EditorSlot<Editor: ItemEditing> {
    private(set) var editor: Editor?

    /// Makes and starts the editor, unless the task that asked was cancelled first because the pane has gone.
    func open(_ make: () -> Editor?) async {
        guard !Task.isCancelled, let next = make() else { return }
        editor = next
        await next.start()
    }

    /// Closes the editor shown, and shows none.
    ///
    /// The pane calls it as it goes, so the person is told at once of text the
    /// editor could not save, since the notices that would say so go with the pane.
    func clear() {
        guard let editor else { return }
        self.editor = nil
        Task { await editor.close() }
    }
}

extension EditorModel: ItemEditing {}
