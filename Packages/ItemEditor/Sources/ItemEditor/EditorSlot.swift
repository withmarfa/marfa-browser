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

/// The editor a pane shows, and the move from one item to the next.
@MainActor
@Observable
final class EditorSlot<Editor: ItemEditing> {
    private(set) var editor: Editor?

    /// Closes the editor shown, then makes and starts the next, unless the task that asked was cancelled meanwhile.
    ///
    /// Leaving an item closes its editor as a window close does, so the person is told at once of text it could not
    /// save. Another move can run while this one waits for a close, so it closes whatever editor is shown once the wait
    /// ends, until none is. A cancelled move closes only the editor it waited for: the callers of one close go on in no
    /// set order, so the editor shown after the wait can be one a newer move made.
    func show(_ make: () -> Editor?) async {
        while let previous = editor {
            await previous.close()
            if editor === previous { editor = nil }
            if Task.isCancelled { return }
        }
        guard !Task.isCancelled, let next = make() else { return }
        editor = next
        await next.start()
    }

    /// Closes the editor shown, and shows none.
    func clear() {
        guard let editor else { return }
        self.editor = nil
        Task { await editor.close() }
    }
}

extension EditorModel: ItemEditing {}
