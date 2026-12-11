import AppKit
import BrowserCore
import BrowserDesign
import Observation
import PDFKit

/// Where a match stands in a PDF: its page and its characters on that page.
struct PDFMatch: Hashable, Sendable {
    let page: Int
    let range: NSRange
}

/// Searches a PDF's text away from the main actor, in a copy of the document of its own.
///
/// A long PDF takes long enough to search that the window would stall, and PDFKit lets one document be used on one
/// thread at a time, so the search reads its own copy.
actor PDFTextSearch {
    private let url: URL
    /// Opened by the first search, on this actor, so the main actor opens the file only for the view.
    private lazy var document = PDFDocument(url: url)
    private var holdsText: Bool?

    init(url: URL) {
        self.url = url
    }

    /// Every match of `query`, ignoring case, in page order, or `nil` when the search was cancelled before it began.
    func matches(of query: String) -> (matches: [PDFMatch], holdsText: Bool)? {
        guard !Task.isCancelled, let document else { return nil }
        let matches = document.findString(query, withOptions: [.caseInsensitive]).compactMap { selection in
            selection.pages.first.map { page in
                PDFMatch(page: document.index(for: page), range: selection.range(at: 0, on: page))
            }
        }
        return (matches, matches.isEmpty ? hasText(document) : true)
    }

    /// Whether any page holds text, which a scan with no text layer does not.
    private func hasText(_ document: PDFDocument) -> Bool {
        if let holdsText { return holdsText }
        let found = (0..<document.pageCount).contains { document.page(at: $0)?.string?.isEmpty == false }
        holdsText = found
        return found
    }
}

/// The find bar of a PDF, which finds in the system's PDF view.
///
/// Find highlights every match and selects one, and changes nothing in the file.
@MainActor
@Observable
final class PDFFind: PageFinding {
    private(set) var isShown = false
    /// Counts the times the field must take the keyboard.
    private(set) var focusRequests = 0
    private(set) var count = FindCount.waiting
    /// The words in the find bar's field, which the PDF is searched for once they stop changing.
    var query = "" {
        didSet { if query != oldValue, isShown { searchAfterPause() } }
    }

    @ObservationIgnored private weak var view: PDFView?
    @ObservationIgnored private var url: URL?
    /// Made by the first search of the file, since most PDFs shown are never searched.
    @ObservationIgnored private var searcher: PDFTextSearch?
    @ObservationIgnored private var searching: Task<Void, Never>?
    @ObservationIgnored private let typing = FindTyping()
    /// The words the matches are for.
    @ObservationIgnored private var searched: String?
    @ObservationIgnored private var matches: [PDFSelection] = []
    @ObservationIgnored private var current: Int?

    /// Finds in `view`, which shows the file at `url`.
    func attach(_ view: PDFView, url: URL) {
        self.view = view
        guard url != self.url else { return }
        self.url = url
        searcher = nil
        forget()
        if isShown, !query.isEmpty { search() }
    }

    func showFind() {
        focusRequests += 1
        guard !isShown else { return }
        isShown = true
        if !query.isEmpty { search() }
    }

    func findNext() {
        step(by: 1)
    }

    func findPrevious() {
        step(by: -1)
    }

    /// Closes the bar and gives the keyboard back to the PDF, with the selected match still selected.
    func close(returningKeyboard: Bool = true) {
        guard isShown else { return }
        isShown = false
        typing.cancel()
        forget()
        if returningKeyboard, let view { view.window?.makeFirstResponder(view) }
    }

    private func step(by offset: Int) {
        guard !query.isEmpty else { return showFind() }
        isShown = true
        typing.cancel()
        guard searched == query else { return search(stepping: offset) }
        guard !matches.isEmpty else { return }
        let count = matches.count
        select(current.map { ($0 + offset + count) % count } ?? (offset > 0 ? 0 : count - 1))
    }

    /// Searches for the words in the field and selects the first match from the page that shows, or with `stepping`
    /// the one after or before it.
    private func search(stepping offset: Int = 0) {
        searching?.cancel()
        forget()
        guard !query.isEmpty, let url else { return }
        let searcher = self.searcher ?? PDFTextSearch(url: url)
        self.searcher = searcher
        let query = query
        searching = Task { [weak self] in
            guard let found = await searcher.matches(of: query), !Task.isCancelled else { return }
            self?.show(found.matches, holdsText: found.holdsText, for: query, stepping: offset)
        }
    }

    /// Searches for the words once they stop changing; the count waits meanwhile, and cleared words clear the
    /// highlights at once.
    private func searchAfterPause() {
        searching?.cancel()
        searched = nil
        count = .waiting
        guard !query.isEmpty else {
            typing.cancel()
            return forget()
        }
        typing.searchAfterPause { [weak self] in
            guard let self, self.isShown else { return }
            self.search()
        }
    }

    private func show(_ found: [PDFMatch], holdsText: Bool, for query: String, stepping offset: Int) {
        guard query == self.query, isShown, let view, let document = view.document else { return }
        searched = query
        let kept = found.compactMap { match -> (page: Int, selection: PDFSelection)? in
            guard let page = document.page(at: match.page), let selection = page.selection(for: match.range) else {
                return nil
            }
            selection.color = .findHighlightColor
            return (match.page, selection)
        }
        matches = kept.map(\.selection)
        view.highlightedSelections = matches
        guard !matches.isEmpty else {
            count = holdsText ? .found(current: 0, total: 0) : .noText
            return
        }
        let shown = view.currentPage.map { document.index(for: $0) } ?? 0
        let first = kept.firstIndex { $0.page >= shown } ?? 0
        select(offset < 0 ? (first + matches.count - 1) % matches.count : first)
    }

    private func select(_ index: Int) {
        current = index
        count = .found(current: index + 1, total: matches.count)
        // The selected match shows in the selection's color: a highlight would draw over it, and a selection draws in
        // the color it carries.
        view?.highlightedSelections = matches.enumerated().compactMap { $0.offset == index ? nil : $0.element }
        let match = matches[index].copy() as? PDFSelection ?? matches[index]
        match.color = nil
        view?.setCurrentSelection(match, animate: true)
        view?.go(to: match)
    }

    private func forget() {
        searching?.cancel()
        searched = nil
        matches = []
        current = nil
        count = .waiting
        view?.highlightedSelections = nil
    }
}
