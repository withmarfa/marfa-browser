import BrowserCore
import CoreGraphics
import Foundation
import Observation

/// What the palette shows and where its choice is: its mode, the words typed, the last results, the chosen row and the
/// Actions panel.
///
/// It opens empty each time. It keeps the last results on screen until the search for the words now typed answers,
/// and chooses the first row after each new set of results, so the list never flashes empty and Return always means
/// the row a person sees chosen.
@MainActor
@Observable
final class PaletteModel {
    private(set) var isShown = false
    private(set) var mode = PaletteMode.items
    private(set) var text = ""
    /// The last results the search gave, for ``foundWords``.
    private(set) var found: [FoundItem] = []
    /// The words ``found`` answers, or `nil` while no search has answered since the words were last emptied.
    private(set) var foundWords: String?
    /// Whether a search for the words now typed is under way.
    private(set) var isSearching = false
    /// Whether the search for ``foundWords`` failed.
    private(set) var searchFailed = false
    /// The chosen row's ID, or `nil` for the first row.
    private(set) var chosenID: String?
    /// Whether the last change to ``isShown`` fades: opening and Esc fade, Open and Run close at once.
    private(set) var changeFades = true
    private var problem: (message: String, words: String)?

    private(set) var actionsShown = false
    private(set) var actionsText = ""
    /// The chosen action's ID, or `nil` for the first.
    private(set) var actionsChosenID: String?

    /// The items opened most recently, read while the palette shows.
    var recents: (any ItemListing)?

    @ObservationIgnored private let search: @MainActor (String) async throws -> [FoundItem]
    @ObservationIgnored private let pageSize: Int
    @ObservationIgnored private var searchTask: Task<Void, Never>?
    @ObservationIgnored private var lastPointer: CGPoint?

    /// - Parameters:
    ///   - pageSize: The most results one search gives.
    ///   - search: Searches the Marfa for the words, best match first.
    init(
        pageSize: Int = ShellModel.searchLimit, search: @escaping @MainActor (String) async throws -> [FoundItem]
    ) {
        self.pageSize = pageSize
        self.search = search
    }

    /// The words typed, without the spaces round them.
    var words: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// The problem with making an item from the words now typed, or `nil` once they are other words.
    var shownProblem: String? {
        guard let problem, problem.words == words else { return nil }
        return problem.message
    }

    /// Whether the search for the words now typed answered, found nothing and did not fail.
    var foundNothing: Bool {
        !words.isEmpty && foundWords == words && found.isEmpty && !searchFailed && !isSearching
    }

    /// Whether “No Results” shows: the last search found nothing, and words are still typed.
    ///
    /// It stays true while a search for the next words runs, so the line does not flash away at each key. Only
    /// ``foundNothing`` lets Return make an item.
    var showsNothingFound: Bool {
        !words.isEmpty && foundWords != nil && found.isEmpty && !searchFailed
    }

    /// How many results the field row shows: those found for the words, in the items mode only.
    var count: Int? {
        guard mode == .items, !words.isEmpty, foundWords != nil, !searchFailed else { return nil }
        return found.count
    }

    /// Whether more may match than ``count``, because the search gave a full page.
    var countIsAtLeast: Bool { count.map { $0 >= pageSize } ?? false }

    // MARK: Showing

    /// Shows the palette in `mode`, empty; with the palette open, switches to `mode` and keeps the words.
    func show(_ mode: PaletteMode) {
        guard !isShown else {
            switchMode(to: mode)
            return
        }
        clear()
        self.mode = mode
        changeFades = true
        isShown = true
    }

    /// Shows the palette on items with `text` typed and `problem` over the list, so words that made nothing are not lost.
    ///
    /// The problem stays while the words typed are those, and goes when they change.
    func reopen(typing text: String, problem: String) {
        if isShown { hide(fading: false) }
        show(.items)
        type(text)
        self.problem = (problem, words)
    }

    /// Closes the palette and forgets what was typed.
    ///
    /// - Parameter fading: Whether it fades out, as on Esc, or goes at once, as on Open and Run.
    func hide(fading: Bool) {
        guard isShown else { return }
        changeFades = fading
        isShown = false
        clear()
    }

    /// Esc: closes Actions first, then the palette.
    func escape() {
        if actionsShown {
            hideActions()
        } else {
            hide(fading: true)
        }
    }

    private func clear() {
        searchTask?.cancel()
        text = ""
        found = []
        foundWords = nil
        isSearching = false
        searchFailed = false
        problem = nil
        chosenID = nil
        lastPointer = nil
        actionsShown = false
        actionsText = ""
        actionsChosenID = nil
    }

    /// Switches to `mode`, keeping the words and running them again in the new mode.
    func switchMode(to mode: PaletteMode) {
        guard mode != self.mode else { return }
        self.mode = mode
        chosenID = nil
        actionsShown = false
        runSearch()
    }

    /// The mode button: switches to the other mode.
    func toggleMode() {
        switchMode(to: mode == .items ? .commands : .items)
    }

    // MARK: Typing and choosing

    /// Takes what is typed in the palette's field.
    func type(_ text: String) {
        guard text != self.text else { return }
        self.text = text
        actionsShown = false
        // Commands narrow as the words change; results are chosen afresh when they arrive.
        if mode == .commands { chosenID = nil }
        runSearch()
    }

    private func runSearch() {
        searchTask?.cancel()
        let words = self.words
        guard !words.isEmpty else {
            found = []
            foundWords = nil
            isSearching = false
            searchFailed = false
            chosenID = nil
            return
        }
        isSearching = true
        searchTask = Task { [search] in
            let answer: Result<[FoundItem], any Error>
            do { answer = .success(try await search(words)) } catch { answer = .failure(error) }
            guard !Task.isCancelled else { return }
            switch answer {
            case .success(let hits):
                found = hits
                searchFailed = false
            case .failure:
                found = []
                searchFailed = true
            }
            foundWords = words
            isSearching = false
            guard mode == .items else { return }
            // Actions keeps acting on its item while the new results hold it; otherwise it closes.
            if actionsShown, found.contains(where: { PaletteEntry.result($0).id == chosenID }) { return }
            actionsShown = false
            chosenID = nil
        }
    }

    /// The chosen row of `entries`: the one chosen, or the first when it is not among them.
    func chosen(in entries: [PaletteEntry]) -> PaletteEntry? {
        entries.first { $0.id == chosenID } ?? entries.first
    }

    /// ↑ or ↓: moves the choice by `delta` rows, stopping at the ends.
    func move(by delta: Int, in entries: [PaletteEntry]) {
        guard !entries.isEmpty else { return }
        let current = entries.firstIndex { $0.id == chosenID } ?? 0
        chosenID = entries[min(max(current + delta, 0), entries.count - 1)].id
    }

    /// The pointer is over the row `id` at `location`, in the screen's coordinates.
    ///
    /// The row is chosen only when the pointer moved: a list scrolling under a still pointer chooses nothing. While
    /// Actions is open, the choice stays on the item it acts on.
    func pointer(at location: CGPoint, over id: String) {
        guard location != lastPointer, !actionsShown else { return }
        let moved = lastPointer != nil
        lastPointer = location
        if moved { chosenID = id }
    }

    // MARK: Actions

    /// ⌘J: opens Actions for the chosen result, or closes it.
    ///
    /// The choice stays on that result while Actions shows.
    ///
    /// - Parameter result: The ID of the chosen result, or `nil` when no result is chosen, so there is nothing to act
    ///   on.
    func toggleActions(on result: String?) {
        if actionsShown {
            hideActions()
        } else if let result {
            chosenID = result
            actionsText = ""
            actionsChosenID = nil
            actionsShown = true
        }
    }

    func hideActions() {
        actionsShown = false
    }

    /// Takes what is typed in the Actions panel's field.
    func typeAction(_ text: String) {
        guard text != actionsText else { return }
        actionsText = text
        actionsChosenID = nil
    }

    /// The chosen action of `ids`: the one chosen, or the first when it is not among them.
    func chosenAction(in ids: [String]) -> String? {
        ids.first { $0 == actionsChosenID } ?? ids.first
    }

    /// ↑ or ↓ in Actions: moves the choice by `delta`, stopping at the ends.
    func moveAction(by delta: Int, in ids: [String]) {
        guard !ids.isEmpty else { return }
        let current = ids.firstIndex { $0 == actionsChosenID } ?? 0
        actionsChosenID = ids[min(max(current + delta, 0), ids.count - 1)]
    }

    /// Chooses the action `id`, as the pointer over it does.
    func chooseAction(_ id: String) {
        actionsChosenID = id
    }
}
