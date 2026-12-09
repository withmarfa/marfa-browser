import BrowserCore
import BrowserDesign
import Foundation
import Marfa

// The palette: what it lists and what its rows and actions do. The bar's search field takes no typing and opens it.

/// One action in the Actions panel.
enum PaletteAction: String, CaseIterable, Hashable {
    case open, openInNewWindow, copyLink, favourite, moveToBin

    /// The groups the panel splits its actions into, by a hairline.
    static let groups: [[PaletteAction]] = [[.open, .openInNewWindow, .copyLink, .favourite], [.moveToBin]]
}

extension SearchScope {
    /// The tier a search looks in, or `nil` for both.
    var tier: Tier? { self == .library ? .library : nil }
}

extension ShellModel {
    /// How many hits one search reads: one page.
    nonisolated static let searchLimit = 100
    /// How many recently opened items the commands mode lists.
    nonisolated static let recentCommandRows = 3

    /// The items this Marfa opened most recently, as many as the palette lists.
    var recentItems: RecentItems { RecentItems(instanceID: instanceID, defaults: defaults) }

    /// The items this Marfa opened most recently, as many as are kept, which an item opened in this window is recorded
    /// in, so the Collections page finds collections among more than the palette lists.
    ///
    /// The palette over another app records into the same list with a smaller limit (withmarfa/marfa-browser#195),
    /// which cuts it short.
    var recentlyOpened: RecentItems {
        RecentItems(instanceID: instanceID, limit: RecentItems.mostLimit, defaults: defaults)
    }

    // MARK: Opening

    /// The bar's search field or its toolbar button: the palette on items.
    func openSearchFromBar() {
        openPalette(.items)
    }

    /// Opens the palette in `mode`, or switches the open palette to `mode`.
    ///
    /// Only one of the palette and Quick Add shows. Quick Add holding nothing typed closes as Esc closes it; Quick Add
    /// holding words stays, with them, and the palette does not open, because nothing typed goes without the person's
    /// choice.
    func openPalette(_ mode: PaletteMode) {
        noteKeyboardBeforeOverlay()
        if let quickAdd {
            guard !quickAdd.holdsWords else { return }
            quickAdd.cancel()
        }
        if !palette.isShown {
            palette.recents = recentListing()
            paletteNewType = MarfaTypes.note
            Task { paletteNewType = await paletteMakeType() }
        }
        palette.show(mode)
    }

    /// Takes what the app handed to a browser window and acts on it here: the palette it asked for, then a problem to
    /// tell, a notice to show and a command to run.
    func takeHandedRequests() {
        if let mode = navigation.takePaletteRequest() { openPalette(mode) }
        if let problem = navigation.takeProblemRequest() { showProblem(problem) }
        if let notice = navigation.takeNoticeRequest() {
            let step = Self.undoStep(undoingWith: notice.undoAction, ids: notice.ids)
            showNotice(notice.text, undo: step)
            step.map(remember)
        }
        if let command = navigation.takeCommandRequest() { perform(command) }
    }

    /// One listing of every recently opened item, which the palette orders by when each was opened, or `nil` where the
    /// person chose not to show them.
    private func recentListing() -> (any ItemListing)? {
        guard services.preferences.showsRecentlyOpened else { return nil }
        let ids = recentItems.ids
        guard !ids.isEmpty, let list = FilterText.list(ids) else { return nil }
        let filters = ListFilters(states: [.active, .archived], filter: "id in \(list)")
        let listing = services.listings.listing(for: ItemQuery(filters: filters))
        listing.prefetch(0..<ids.count)
        return listing
    }

    /// The recently opened items the copy holds, the most recent first.
    ///
    /// It reads only the few rows of the recent items' own listing.
    var recentRows: [ItemRow] {
        guard let listing = palette.recents else { return [] }
        var rows: [String: ItemRow] = [:]
        for index in 0..<listing.count {
            if let row = listing.row(at: index) { rows[row.id] = row }
        }
        return recentItems.ids.compactMap { rows[$0] }
    }

    // MARK: What it lists

    /// The palette's groups for its mode and the words typed.
    var paletteSections: [PaletteSection] {
        switch palette.mode {
        case .items: itemSections
        case .commands: commandSections
        }
    }

    private var itemSections: [PaletteSection] {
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

    private var commandSections: [PaletteSection] {
        let words = palette.words
        guard words.isEmpty else {
            let commands = PaletteResults.narrow(
                listedCommands.map(PaletteEntry.command) + placeEntries, to: words, title: title(of:),
                isEnabled: { entry in if case .command(let command) = entry { isEnabled(command) } else { true } })
            let titled = PaletteResults.group(palette.found, by: PaletteResults.words(palette.foundWords ?? "")).titles
            return [
                PaletteSection(id: "commands", heading: DesignWords.commands.string, entries: commands),
                PaletteSection(
                    id: "items", heading: DesignWords.items.string, entries: titled.map { .namedItem($0.row) }),
            ].filter { !$0.entries.isEmpty }
        }
        var sections: [PaletteSection] = []
        var shown: Set<String> = []
        if let item = openItemRow {
            let own = ownCommands(of: item)
            sections.append(PaletteSection(id: "item", heading: RowText.name(item), entries: own))
            shown.formUnion(own.compactMap { if case .command(let command) = $0 { command.id } else { nil } })
        } else {
            let recent = recentRows.prefix(Self.recentCommandRows).map(PaletteEntry.namedItem)
            if !recent.isEmpty {
                sections.append(
                    PaletteSection(id: "recent", heading: DesignWords.recentlyOpened.string, entries: Array(recent)))
            }
        }
        let go =
            PaletteCommands.go.compactMap(catalogued).map(PaletteEntry.command)
            + yourMarfaEntries
        let add = PaletteCommands.add.compactMap(catalogued).map(PaletteEntry.command)
        shown.formUnion((PaletteCommands.go + PaletteCommands.add).map(\.id))
        let rest = listedCommands.filter { !shown.contains($0.id) && isEnabled($0) }.map(PaletteEntry.command)
        sections.append(PaletteSection(id: "go", heading: DesignWords.go.string, entries: go))
        sections.append(PaletteSection(id: "add", heading: DesignWords.addHeading.string, entries: add))
        if !rest.isEmpty {
            sections.append(PaletteSection(id: "rest", heading: DesignWords.commands.string, entries: rest))
        }
        return sections
    }

    /// The open item's row, while one is open and the copy holds it.
    var openItemRow: ItemRow? {
        guard navigation.openItemID != nil, let watcher else { return nil }
        if case .present(let row) = watcher.status { return row }
        return nil
    }

    /// The open item's own commands, the favourite first, each as the catalog has it now.
    private func ownCommands(of item: ItemRow) -> [PaletteEntry] {
        let commands = PaletteCommands.itemCommands(tier: item.tier, isArchived: item.state == .archived)
            .compactMap(catalogued).map(PaletteEntry.command)
        return [.favourite(itemID: item.id, isOn: isFavourite(item.id))] + commands
    }

    /// Every command the palette may list, in the catalog's order.
    private var listedCommands: [BrowserCommand] {
        services.commands.commands.filter { !PaletteCommands.unlisted.contains($0.id) }
    }

    /// The command as the catalog has it, or `nil` where the app does not offer it.
    private func catalogued(_ command: BrowserCommand) -> BrowserCommand? {
        services.commands.command(id: command.id)
    }

    /// The pages of Your Marfa that have been built, each by its own title.
    private var yourMarfaEntries: [PaletteEntry] {
        services.panes.yourMarfaPlaces.map { .place(.yourMarfa($0.section), title: $0.title) }
    }

    /// Where the Marfa mark leads: the first page of Your Marfa that has been built, or `nil` while there is none.
    var yourMarfaHome: Place? {
        services.panes.yourMarfaPlaces.first.map { .yourMarfa($0.section) }
    }

    /// Goes to the first page of Your Marfa that has been built, if there is one.
    func goToYourMarfa() {
        if let home = yourMarfaHome { go(to: home) }
    }

    /// The places the commands mode finds by name when words are typed: each page of Your Marfa, type, view and tag.
    private var placeEntries: [PaletteEntry] {
        yourMarfaEntries
            + types.map { .place(.type($0.id), title: $0.plural) }
            + savedViews.map { .place(.view($0.id), title: $0.title) }
            + tags.map { .place(.tag($0.name), title: $0.name) }
    }

    /// The words a row shows, which the commands mode matches what is typed against.
    func title(of entry: PaletteEntry) -> String {
        switch entry {
        case .result(let found): RowText.name(found.row)
        case .namedItem(let row): RowText.name(row)
        case .command(let command): title(of: command)
        case .place(_, let title): title
        case .favourite(_, let isOn): (isOn ? DesignWords.removeFromFavourites : .addToFavourites).string
        }
    }

    /// The rows in the order the list shows them.
    var paletteEntries: [PaletteEntry] { paletteSections.flatMap(\.entries) }

    /// The chosen row.
    var chosenPaletteEntry: PaletteEntry? { palette.chosen(in: paletteEntries) }

    /// The item Actions acts on: the chosen result, in the items mode.
    var actionsItem: ItemRow? {
        guard palette.mode == .items, let entry = chosenPaletteEntry else { return nil }
        if case .result(let found) = entry { return found.row }
        return nil
    }

    /// ⌘J or the Actions button: opens Actions on the chosen result, or closes it.
    func toggleActions() {
        palette.toggleActions(on: actionsItem == nil ? nil : chosenPaletteEntry?.id)
    }

    // MARK: Doing

    /// Return: opens the chosen item, runs the chosen command, goes to the chosen place, or, with nothing found for the
    /// words in the items mode, makes an item named with them.
    func runChosenPaletteEntry() {
        if palette.mode == .items, palette.foundNothing {
            makeItem(titled: palette.words, typed: palette.text)
        } else if let entry = chosenPaletteEntry {
            run(entry)
        }
    }

    /// Does what a row stands for.
    ///
    /// The palette closes first, at once, so a sheet a command opens is not under it.
    func run(_ entry: PaletteEntry) {
        switch entry {
        case .result, .namedItem:
            guard let id = entry.itemID else { return }
            palette.hide(fading: false)
            open(id)
        case .command(let command):
            guard isEnabled(command) else { return }
            palette.hide(fading: false)
            perform(command)
        case .place(let place, _):
            palette.hide(fading: false)
            go(to: place)
        case .favourite(let id, let isOn):
            palette.hide(fading: false)
            setFavourite(id, isOn: !isOn)
        }
    }

    /// ⌘↩: opens the chosen item in a window of its own.
    func openChosenInNewWindow() {
        guard let id = chosenPaletteEntry?.itemID else { return }
        palette.hide(fading: false)
        open(id, as: .ownWindow)
    }

    /// The Actions panel's actions for `item` that match what is typed in its field, in their groups.
    ///
    /// Move to Bin asks in a window, so the palette in the panel over another app does not offer it.
    func actions(for item: ItemRow) -> [[PaletteAction]] {
        PaletteAction.groups.map { group in
            group.filter {
                ($0 != .moveToBin || elsewhere == nil)
                    && PaletteResults.wordStarts(actionTitle($0, for: item), with: palette.actionsText)
            }
        }.filter { !$0.isEmpty }
    }

    /// The mode button: the other mode.
    ///
    /// Commands act on a browser window, so the palette in the panel over another app hands over to the browser for them.
    func switchPaletteMode() {
        if let elsewhere, palette.mode == .items {
            palette.hide(fading: false)
            elsewhere.searchCommands()
        } else {
            palette.toggleMode()
        }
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
        case .favourite: isFavourite(item.id) ? .removeFromFavourites : .addToFavourites
        case .moveToBin: .moveToBin
        }
    }

    /// The keys an action shows: Return and ⌘↩ for the two that open, and the catalog's own for the rest.
    func actionKeys(_ action: PaletteAction) -> ShortcutKeys? {
        switch action {
        case .open: ShortcutKeys("\r")
        case .openInNewWindow: ShortcutKeys("\r", .command)
        case .copyLink: services.shortcut(.copyLink)?.keys
        case .favourite: nil
        case .moveToBin: services.shortcut(.moveToBin)?.keys
        }
    }

    /// Runs an action on `item`, and closes the palette.
    func perform(_ action: PaletteAction, on item: ItemRow) {
        palette.hide(fading: false)
        switch action {
        case .open: open(item.id)
        case .openInNewWindow: open(item.id, as: .ownWindow)
        case .copyLink: copyLink(of: item.id)
        case .favourite: setFavourite(item.id, isOn: !isFavourite(item.id))
        case .moveToBin: requestMoveToBin([item.id])
        }
    }

    /// Adds the item to the favourites or takes it out.
    func setFavourite(_ id: String, isOn: Bool) {
        Task { await apply(isOn ? .addTag(Self.favouriteTag) : .removeTag(Self.favouriteTag), to: [id]) }
    }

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
            let type = await paletteMakeType()
            let draft = NewItemDraft(type: type, title: title, tier: place == .feed ? .feed : .library)
            do { return .success((try await backend.make(draft), type)) } catch { return .failure(error) }
        }
        let unsaved = services.unsavedText
        let field = unsaved.register(Words.newItem) {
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
                recentTypes.made(made.type)
                open(made.item.id, as: newItemOpening)
            case .failure?, nil:
                unsaved.letGo(field, text: { typed })
            }
        }
    }

    /// The type the palette's Return with nothing found makes: the type shown when a title is all it needs, or a note.
    func paletteMakeType() async -> String {
        let shown = newItemType
        guard shown != MarfaTypes.note, let form = try? await backend.form(for: shown), form.needsOnlyTitle else {
            return MarfaTypes.note
        }
        return shown
    }

    /// The type's name the palette's offer uses, such as Note.
    var newItemTypeName: String { typeNames.label(paletteNewType) }
}
