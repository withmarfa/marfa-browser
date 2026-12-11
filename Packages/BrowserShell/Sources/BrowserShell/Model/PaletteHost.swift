import BrowserCore
import BrowserDesign
import Foundation
import Marfa
import Observation

/// One action in the Actions panel.
enum PaletteAction: String, CaseIterable, Hashable {
    case open, openInNewWindow, copyLink, favourite, moveToBin

    /// The groups the panel splits its actions into, by a hairline.
    static let groups: [[PaletteAction]] = [[.open, .openInNewWindow, .copyLink, .favourite], [.moveToBin]]
}

/// The palette's items mode, for a browser window and for the panel over another app: what it lists, what its rows and
/// actions do, and the item it makes when nothing is found.
///
/// It reads the open Marfa from the ``MarfaModel`` and the window only through ``Window``, so it works the same where
/// there is no window. A window adds the commands mode, the places and the favourites around it.
@MainActor
@Observable
final class PaletteHost {
    /// How many hits one search reads: one page.
    nonisolated static let searchLimit = 100
    /// How many recently opened items the palette lists, of the ``RecentItems/mostLimit`` the Marfa keeps.
    nonisolated static let recentShown = 20

    /// What the host needs of the window it is for, or of the app where there is none.
    struct Window {
        /// Opens an item in the way given or the person's own.
        ///
        /// It records nothing: the window records an item as it opens it, and the panel as it hands it over.
        var open: @MainActor (_ itemID: String, _ opening: ItemOpening?) -> Void
        /// Tells the person of a problem.
        var tell: @MainActor (_ problem: String) -> Void
        /// Shows a notice; the panel shows none.
        var say: @MainActor (_ text: String) -> Void = { _ in }
        /// Shows the commands where they can act, which is a browser window; `nil` where the palette lists them itself.
        var searchCommands: (@MainActor () -> Void)?
        /// Asks the question that moving items to the Bin asks; `nil` where there is no window to ask it in, so the
        /// Actions panel offers no Move to Bin.
        var moveToBin: (@MainActor (_ ids: [String]) -> Void)?
        /// The types the window's list is narrowed to.
        var narrowedTypes: @MainActor () -> [String] = { [] }
        /// The commands mode's groups for the words typed.
        var commandSections: @MainActor () -> [PaletteSection] = { [] }
        /// Does what a row of the commands mode stands for.
        var run: @MainActor (_ entry: PaletteEntry) -> Void = { _ in }
        /// Notes what holds the keyboard as the palette opens.
        var noteKeyboard: @MainActor () -> Void = {}
    }

    /// What the palette shows and where its choice is.
    let palette: PaletteModel
    /// The type the palette's Return with nothing found makes, as its offer names it.
    private(set) var newType = MarfaTypes.note

    let marfa: MarfaModel
    private let quickAdd: QuickAddHost
    private let window: Window

    /// - Parameter quickAdd: The Quick Add of the same window, which shows instead of the palette and never with it.
    init(marfa: MarfaModel, quickAdd: QuickAddHost, window: Window) {
        self.marfa = marfa
        self.quickAdd = quickAdd
        self.window = window
        palette = PaletteModel(pageSize: Self.searchLimit) {
            [backend = marfa.backend, preferences = marfa.services.preferences] words in
            try await backend.search(words, in: preferences.searchScope.tier, limit: Self.searchLimit)
        }
        quickAdd.palette = self
    }

    // MARK: Opening

    /// Opens the palette in `mode`, or switches the open palette to `mode`.
    ///
    /// Only one of the palette and Quick Add shows. Quick Add holding nothing typed closes as Esc closes it; Quick Add
    /// holding words stays, with them, and the palette does not open, because nothing typed goes without the person's
    /// choice.
    func show(_ mode: PaletteMode) {
        window.noteKeyboard()
        if let held = quickAdd.quickAdd {
            guard !held.holdsWords else { return }
            held.cancel()
        }
        if !palette.isShown {
            palette.recents = recentListing()
            newType = MarfaTypes.note
            Task { newType = await makeType() }
        }
        palette.show(mode)
    }

    /// Closes the palette at once, as Quick Add opening does.
    func close() {
        if palette.isShown { palette.hide(fading: false) }
    }

    /// One listing of every recently opened item, which the palette orders by when each was opened, or `nil` where the
    /// person chose not to show them.
    private func recentListing() -> (any ItemListing)? {
        guard marfa.services.preferences.showsRecentlyOpened else { return nil }
        let ids = shownRecentIDs
        guard !ids.isEmpty, let list = FilterText.list(ids) else { return nil }
        let filters = ListFilters(states: [.active, .archived], filter: "id in \(list)")
        let listing = marfa.services.listings.listing(for: ItemQuery(filters: filters))
        listing.prefetch(0..<ids.count)
        return listing
    }

    /// The recently opened items the palette lists: the newest ones, as many as it shows.
    private var shownRecentIDs: [String] { Array(marfa.recent.ids.prefix(Self.recentShown)) }

    /// The recently opened items the copy holds, the most recent first.
    ///
    /// It reads only the few rows of the recent items' own listing.
    var recentRows: [ItemRow] {
        guard let listing = palette.recents else { return [] }
        var rows: [String: ItemRow] = [:]
        for index in 0..<listing.count {
            if let row = listing.row(at: index) { rows[row.id] = row }
        }
        return shownRecentIDs.compactMap { rows[$0] }
    }

    // MARK: What it lists

    /// The palette's groups for its mode and the words typed.
    var sections: [PaletteSection] {
        switch palette.mode {
        case .items: itemSections
        case .commands: window.commandSections()
        }
    }

    /// The rows in the order the list shows them.
    var entries: [PaletteEntry] { sections.flatMap(\.entries) }

    /// The chosen row.
    var chosenEntry: PaletteEntry? { palette.chosen(in: entries) }

    var itemSections: [PaletteSection] {
        // Until the first search answers, the recently opened items stay, as the last results do after it.
        guard palette.foundWords != nil, !palette.words.isEmpty else {
            let recent = recentRows.map { PaletteEntry.result(FoundItem(row: $0)) }
            return recent.isEmpty
                ? [] : [PaletteSection(id: "recent", heading: DesignWords.recentlyOpened.string, entries: recent)]
        }
        // The results stay those of the last words answered until the search for the words now typed answers.
        let words = PaletteResults.words(palette.foundWords ?? "")
        let grouped = PaletteResults.group(palette.found, by: words)
        return [
            PaletteSection(
                id: "titles", heading: DesignWords.titles.string, entries: grouped.titles.map(PaletteEntry.result)),
            PaletteSection(
                id: "text", heading: DesignWords.inTheText.string, entries: grouped.text.map(PaletteEntry.result)),
        ].filter { !$0.entries.isEmpty }
    }

    /// The item Actions acts on: the chosen result, in the items mode.
    var actionsItem: ItemRow? {
        guard palette.mode == .items, let entry = chosenEntry else { return nil }
        if case .result(let found) = entry { return found.row }
        return nil
    }

    /// ⌘J or the Actions button: opens Actions on the chosen result, or closes it.
    func toggleActions() {
        palette.toggleActions(on: actionsItem == nil ? nil : chosenEntry?.id)
    }

    // MARK: Doing

    /// Return: opens the chosen item, runs the chosen command, goes to the chosen place, or, with nothing found for the
    /// words in the items mode, makes an item named with them.
    func runChosen() {
        if palette.mode == .items, palette.foundNothing {
            makeItem(titled: palette.words, typed: palette.text)
        } else if let entry = chosenEntry {
            run(entry)
        }
    }

    /// Does what a row stands for: an item opens here, and anything else is the window's.
    ///
    /// The palette closes first, at once, so a sheet a command opens is not under it.
    func run(_ entry: PaletteEntry) {
        switch entry {
        case .result, .namedItem:
            guard let id = entry.itemID else { return }
            palette.hide(fading: false)
            window.open(id, nil)
        default:
            window.run(entry)
        }
    }

    /// ⌘↩: opens the chosen item in a window of its own.
    func openChosenInNewWindow() {
        guard let id = chosenEntry?.itemID else { return }
        palette.hide(fading: false)
        window.open(id, .ownWindow)
    }

    /// The mode button: the other mode.
    ///
    /// Commands act on a browser window, so the palette in the panel over another app hands over to the browser for them.
    func switchMode() {
        if let searchCommands = window.searchCommands, palette.mode == .items {
            palette.hide(fading: false)
            searchCommands()
        } else {
            palette.toggleMode()
        }
    }

    // MARK: Actions

    /// The Actions panel's actions for `item` that match what is typed in its field, in their groups.
    ///
    /// Move to Bin asks in a window, so the palette in the panel over another app does not offer it.
    func actions(for item: ItemRow) -> [[PaletteAction]] {
        PaletteAction.groups.map { group in
            group.filter {
                ($0 != .moveToBin || window.moveToBin != nil)
                    && PaletteResults.wordStarts(actionTitle($0, for: item), with: palette.actionsText)
            }
        }.filter { !$0.isEmpty }
    }

    /// An action's words for `item`.
    func actionTitle(_ action: PaletteAction, for item: ItemRow) -> String {
        actionDesign(action, for: item).words.string
    }

    /// The design's command an action is drawn as.
    func actionDesign(_ action: PaletteAction, for item: ItemRow) -> Command {
        switch action {
        case .open: .open
        case .openInNewWindow: .openInNewWindow
        case .copyLink: .copyLink
        case .favourite: marfa.isFavourite(item.id) ? .removeFromFavourites : .addToFavourites
        case .moveToBin: .moveToBin
        }
    }

    /// The keys an action shows: Return and ⌘↩ for the two that open, and the catalog's own for the rest.
    func actionKeys(_ action: PaletteAction) -> ShortcutKeys? {
        switch action {
        case .open: ShortcutKeys("\r")
        case .openInNewWindow: ShortcutKeys("\r", .command)
        case .copyLink: marfa.services.shortcut(.copyLink)?.keys
        case .favourite: nil
        case .moveToBin: marfa.services.shortcut(.moveToBin)?.keys
        }
    }

    /// Runs an action on `item`, and closes the palette.
    func perform(_ action: PaletteAction, on item: ItemRow) {
        palette.hide(fading: false)
        switch action {
        case .open: window.open(item.id, nil)
        case .openInNewWindow: window.open(item.id, .ownWindow)
        case .copyLink: copyLink(of: item.id)
        case .favourite:
            let isOn = !marfa.isFavourite(item.id)
            let backend = marfa.backend
            let tell = window.tell
            Task { _ = await Self.setFavourite(isOn, of: [item.id], through: backend, tell: tell) }
        case .moveToBin: window.moveToBin?([item.id])
        }
    }

    /// Adds the favourite tag to the items or takes it off, and says only a failure.
    static func setFavourite(
        _ on: Bool, of ids: [String], through backend: any ShellBackend, tell: @MainActor (String) -> Void
    ) async -> Bool {
        let tag = ItemDetail.favouriteTag
        let result = await backend.apply(on ? .addTag(tag) : .removeTag(tag), to: ids)
        guard let first = result.failures.first else { return true }
        tell(Words.failure(first.reason, count: result.failures.count, of: ids.count))
        return false
    }

    /// Puts the link of the item on the pasteboard, as the app's link.
    private func copyLink(of id: String) {
        guard let url = ItemAppLink(instanceID: marfa.instanceID, itemID: id)?.url else {
            window.tell(Words.noLink.string)
            return
        }
        Pasteboard.copy(url.absoluteString)
        window.say(Words.linkCopied.string)
    }

    // MARK: Making

    /// Makes an item named `title`, offline too, and opens it: the palette's Return with nothing found.
    ///
    /// The palette is free from Return on. Until the item exists, `typed` (the words as typed, spaces and all) is a
    /// field registered with ``UnsavedText``, so a quit or a sign-out waits for the make or lists the words. When the
    /// make fails the words are reported with the reason, as any text that could not be kept is.
    ///
    /// It goes through the one create path, with an ID made on this Mac. On a type's page it makes that type when a
    /// title is all the type needs, and otherwise a note.
    func makeItem(titled title: String, typed: String) {
        palette.hide(fading: false)
        let making = Task { () -> Result<(item: MadeItem, type: String), any Error> in
            let type = await makeType()
            let place = marfa.services.navigation.place
            let draft = NewItemDraft(type: type, title: title, tier: NewItemType.tier(for: place))
            do { return .success((try await marfa.backend.make(draft), type)) } catch { return .failure(error) }
        }
        let unsaved = marfa.services.unsavedText
        let field = unsaved.register(Words.newItem.string) {
            switch await making.value {
            case .success: .kept
            case .failure(let error): .failed(reason: Words.makingProblem(error))
            }
        }
        // A make that has not answered within the list's patience is reported as any slow save is, and a late answer
        // takes the report back.
        Task {
            switch await unsaved.withinPatience(making) {
            case .success(let made)?:
                unsaved.unregister(field)
                marfa.recentTypes.made(made.type)
                window.open(made.item.id, ItemOpening.afterMaking(marfa.services.preferences.itemOpening))
            case .failure?, nil:
                unsaved.letGo(field, text: { typed })
            }
        }
    }

    /// The type the palette's Return with nothing found makes: the type shown when a title is all it needs, or a note.
    func makeType() async -> String {
        let shown = NewItemType.shown(
            place: marfa.services.navigation.place, narrowed: window.narrowedTypes(), types: marfa.catalog.types)
        guard shown != MarfaTypes.note, let form = try? await marfa.backend.form(for: shown), form.needsOnlyTitle else {
            return MarfaTypes.note
        }
        return shown
    }

    /// The type's name the palette's offer uses, such as Note.
    var newTypeName: String { marfa.catalog.typeNames.label(newType) }
}
