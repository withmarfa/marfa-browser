import BrowserCore
import BrowserDesign
import Observation

/// The find bar of one open item, which finds in its page.
///
/// Find selects and highlights matches only. It never changes the text, so it never marks the item unsaved.
@MainActor
@Observable
final class EditorFind: PageFinding {
    private(set) var isShown = false
    /// Counts the times the field must take the keyboard.
    private(set) var focusRequests = 0
    /// The words in the find bar's field, which the page finds once they stop changing.
    var query = "" {
        didSet { if query != oldValue, isShown { findAfterPause() } }
    }

    private let controller: EditorPageController
    @ObservationIgnored private let typing = FindTyping()

    init(controller: EditorPageController) {
        self.controller = controller
    }

    /// What the bar says of its words: nothing until the page has answered these words.
    var count: FindCount {
        guard !query.isEmpty, let found = controller.found.text, found.query == query else { return .waiting }
        return .found(current: found.current, total: found.total, totalIsAtLeast: found.totalIsAtLeast)
    }

    func showFind() {
        focusRequests += 1
        guard !isShown else { return }
        isShown = true
        // The bar opens with the words it last had, and finds them again in the text as it is now.
        if !query.isEmpty { controller.find(query) }
    }

    /// Finds the words once they stop changing; cleared words clear the highlights at once.
    private func findAfterPause() {
        guard !query.isEmpty else {
            typing.cancel()
            return controller.find(query)
        }
        typing.searchAfterPause { [weak self] in
            guard let self, self.isShown else { return }
            self.controller.find(self.query)
        }
    }

    func findNext() {
        step(.next)
    }

    func findPrevious() {
        step(.previous)
    }

    private func step(_ direction: FindDirection) {
        guard !query.isEmpty else { return showFind() }
        isShown = true
        typing.cancel()
        controller.find(query, direction: direction)
    }

    /// Closes the bar, with the selected match still selected, and gives the keyboard back to the text unless the text
    /// is going.
    func close(returningKeyboard: Bool = true) {
        guard isShown else { return }
        isShown = false
        typing.cancel()
        controller.closeFind()
        controller.setTopInset(0)
        if returningKeyboard { controller.focus() }
    }
}
