import BrowserCore
import BrowserDesign
import Foundation
import Marfa

// The palette's commands mode, its places and its favourites. The items mode, which the panel over another app has too,
// is `PaletteHost`. The bar's search field takes no typing and opens the palette.

extension SearchScope {
    /// The tier a search looks in, or `nil` for both.
    var tier: Tier? { self == .library ? .library : nil }
}

extension ShellModel {
    /// How many recently opened items the commands mode lists.
    nonisolated static let recentCommandRows = 3

    // MARK: Opening

    /// The bar's search field or its toolbar button: the palette on items.
    func openSearchFromBar() {
        openPalette(.items)
    }

    /// Opens the palette in `mode`, or switches the open palette to `mode`.
    func openPalette(_ mode: PaletteMode) {
        paletteHost.show(mode)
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

    // MARK: What it lists

    /// What the palette needs of this window, held weakly so the palette, which the model owns, keeps no cycle.
    static func paletteWindow(_ reference: ModelReference) -> PaletteHost.Window {
        PaletteHost.Window(
            open: { id, opening in reference.model?.open(id, as: opening) },
            tell: { reference.model?.showProblem($0) },
            say: { reference.model?.showNotice($0) },
            moveToBin: { reference.model?.deletes.requestMoveToBin($0) },
            narrowedTypes: { reference.model?.page.narrowing.types ?? [] },
            commandSections: { reference.model?.commandSections ?? [] },
            run: { reference.model?.run($0) },
            noteKeyboard: { reference.model?.noteKeyboardBeforeOverlay() })
    }

    private var commandSections: [PaletteSection] {
        let words = paletteHost.palette.words
        guard words.isEmpty else {
            let palette = paletteHost.palette
            let titled = PaletteResults.group(palette.found, by: PaletteResults.words(palette.foundWords ?? "")).titles
            let groups = [
                PaletteSection(
                    id: "commands", heading: DesignWords.commands.string,
                    entries: listedCommands.map(PaletteEntry.command)),
                PaletteSection(id: "yourMarfa", heading: Words.yourMarfa.string, entries: yourMarfaEntries),
                PaletteSection(
                    id: "types", heading: Words.paletteTypes.string,
                    entries: marfa.catalog.types.map {
                        .place(.type($0.id), title: marfa.catalog.typeNames.shownPlural($0.id))
                    }),
                PaletteSection(
                    id: "views", heading: DesignWords.views.string,
                    entries: marfa.catalog.savedViews.map { .place(.view($0.id), title: $0.title) }),
                PaletteSection(
                    id: "tags", heading: Words.tags.string,
                    entries: marfa.catalog.tags.map { .place(.tag($0.name), title: $0.name) }),
            ]
            let found = PaletteSection(
                id: "items", heading: DesignWords.items.string, entries: titled.map { .namedItem($0.row) })
            return PaletteResults.sections(
                groups, found: found, to: words, title: title(of:),
                isEnabled: { entry in if case .command(let command) = entry { isEnabled(command) } else { true } })
        }
        var sections: [PaletteSection] = []
        var shown: Set<String> = []
        if let item = openItemRow {
            let own = ownCommands(of: item)
            sections.append(PaletteSection(id: "item", heading: RowText.name(item), entries: own))
            shown.formUnion(own.compactMap { if case .command(let command) = $0 { command.id } else { nil } })
        } else {
            let recent = paletteHost.recentRows.prefix(Self.recentCommandRows).map(PaletteEntry.namedItem)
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
        guard navigation.openItemID != nil, let watcher = page.watcher else { return nil }
        if case .present(let row) = watcher.status { return row }
        return nil
    }

    /// The open item's own commands, the favourite first, each as the catalog has it now.
    private func ownCommands(of item: ItemRow) -> [PaletteEntry] {
        let commands = PaletteCommands.itemCommands(tier: item.tier, isArchived: item.state == .archived)
            .compactMap(catalogued).map(PaletteEntry.command)
        return [.favourite(itemID: item.id, isOn: marfa.isFavourite(item.id))] + commands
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

    /// The words a row shows, which the commands mode matches what is typed against.
    func title(of entry: PaletteEntry) -> String {
        switch entry {
        case .result(let found): RowText.name(found.row)
        case .namedItem(let row): RowText.name(row)
        case .command(let command): title(of: command)
        case .place(_, let title): title
        case .favourite(_, let isOn): (isOn ? DesignWords.removeFromFavorites : .addToFavorites).string
        }
    }

    // MARK: Doing

    /// Does what a row of the commands mode stands for: runs the command, goes to the place or sets the favourite.
    ///
    /// The palette closes first, at once, so a sheet a command opens is not under it. An item's row is the palette
    /// host's.
    func run(_ entry: PaletteEntry) {
        let palette = paletteHost.palette
        switch entry {
        case .result, .namedItem:
            paletteHost.run(entry)
        case .command(let command):
            guard isEnabled(command) else { return }
            palette.hide(fading: false)
            perform(command)
        case .place(let place, _):
            palette.hide(fading: false)
            go(to: place)
        case .favourite(let id, let isOn):
            palette.hide(fading: false)
            Task { await setFavourite(!isOn, of: id) }
        }
    }
}
