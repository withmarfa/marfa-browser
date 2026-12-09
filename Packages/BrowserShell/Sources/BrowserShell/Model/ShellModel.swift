import BrowserCore
import BrowserDesign
import Foundation
import Marfa
import Observation

/// How a list is drawn.
public enum ListDisplay: String, Hashable, Sendable, Codable, CaseIterable {
    case list
    case gallery
}

/// The value an item's own window is keyed by.
///
/// It names the Marfa as well as the item, so a window restored for a Marfa that is not open waits for it instead of
/// showing another's item.
public struct ItemWindowValue: Hashable, Codable, Sendable {
    public var instanceID: String
    public var itemID: String

    public init(instanceID: String, itemID: String) {
        self.instanceID = instanceID
        self.itemID = itemID
    }
}

/// What one browser window shows and does.
///
/// It turns the place and the open item of ``NavigationHub`` into the listings the views draw, keeps the selection by
/// item ID, runs the commands, and holds the sheets and the notices. Its deletes run in its ``DeleteFlow``. What every
/// window of the Marfa shares (the catalog, the counts, the favourites, the recent items and the held changes) is the
/// ``MarfaModel`` it is made from. It holds no row: the views read them from the listing as they appear.
@MainActor
@Observable
public final class ShellModel {
    /// What the Marfa's windows share.
    let marfa: MarfaModel
    let services: BrowserServices
    let backend: any ShellBackend
    let cardPictures = CardPictures()
    /// The counts of the list's own narrowing, for the type tabs where they do not count every item.
    let typeCounts = TypeCountModel()
    /// The property the item panel is changing, kept by the window so a value outlives the page it was typed on.
    let propertyEdits: PropertyEditModel

    /// The listing of the place shown, or `nil` for a place that is not a list.
    private(set) var listing: (any ItemListing)?
    /// Whether ``listing`` reads the Marfa's own Bin rather than the copy, so a move to or from the Bin makes a new one.
    @ObservationIgnored private var listingReadsBin = false
    /// What narrows and orders the place shown.
    private(set) var narrowing = ListNarrowing()
    var display: ListDisplay {
        didSet {
            defaults.set(display.rawValue, forKey: Self.displayKey(instanceID))
            if display != oldValue {
                // The other display is a new scroll view, which starts at the top. Its lines hold other rows, so the
                // first row on screen is a different place there: a selected row in view is the place instead.
                keepSelectedRowInView(columns: oldValue == .list ? ListGrid.list.columns : ListGrid.gallery.columns)
                isRestoringListSpot = true
            }
        }
    }
    var selection = ListSelection()
    /// Whether the filter row shows because the filter button was pressed, which a place left and entered again starts
    /// without.
    var filtersShown = false
    /// How the lists lay out their rows.
    private(set) var layout: ListLayout
    @ObservationIgnored var viewport = ListViewport()
    @ObservationIgnored private var lastPrefetch: Range<Int>?
    /// The row of a selection of several that the mouse went down on, which becomes the only one selected when the mouse
    /// comes up without a drag.
    @ObservationIgnored private var collapsingTo: String?
    /// The letters typed to select a row.
    @ObservationIgnored var typedPrefix = TypedPrefix()
    /// Where each place's list was left, so coming back to it finds the same rows.
    @ObservationIgnored var listSpots: [Place: ListSpot] = [:]
    /// Whether the list of the place just entered is yet to be put back where it was, which is at its top for a place not
    /// left before.
    @ObservationIgnored var isRestoringListSpot = false
    /// Whether the list's place is kept as it was while the list is hidden, until the list is shown again and put back.
    @ObservationIgnored var holdsPlace = false
    /// Counts the moves to another place, which each put the list back where that place's list was left.
    private(set) var placeMoves = 0
    /// How the palette and Quick Add reach this window's keyboard, and what held it when they opened.
    @ObservationIgnored var keyboard = KeyboardHolding()
    /// How many times the keyboard was given back to the list as the palette or Quick Add closed.
    var listKeyboardReturns = 0

    /// The item shown in place of the list, followed so the page can say when it is gone.
    private(set) var watcher: ItemWatcher?
    /// Where the title of an item just added takes the keyboard as its page first shows.
    ///
    /// It is where the caret was in the new item's title when it was added, and it goes once another item or place
    /// shows.
    var titleCaretAfterAdd: (itemID: String, range: Range<Int>)?
    /// Where an item should open in a window of its own, until the view asks for the window.
    var pendingWindow: ItemWindowValue?

    // Home.
    /// The newest items of the Library, for Home's cards.
    private(set) var homeLibrary: (any ItemListing)?
    /// The newest items of the Feed, for Home's list.
    private(set) var homeFeed: (any ItemListing)?
    /// The collection the page shows, read for its name.
    private(set) var placeItem: (any ItemListing)?
    /// The collections nested in the collection the page shows, made once for the page and again only when its sort
    /// changes, so the page's header can come and go without reading them again.
    private(set) var nestedCollections: NestedCollections?
    /// How many days the Bin keeps an item, 0 when nothing expires, or `nil` before the setting is read or when it
    /// cannot be.
    private(set) var binRetentionDays: Int?

    /// The steps of item actions, kept apart from the window's undo manager, which typing uses.
    ///
    /// Edit > Undo and Redo run them when no text holds the keyboard (`UndoRouting`). Each step is its own group, so none
    /// waits for an event.
    @ObservationIgnored let undoManager: UndoManager = {
        let manager = UndoManager()
        manager.groupsByEvent = false
        manager.levelsOfUndo = 100
        return manager
    }()
    /// The step the notice offers, which the notice's button and the undo manager both run, and only one of them once.
    @ObservationIgnored var noticeUndo: UndoTarget?

    /// The palette, which finds items and commands over the page.
    let palette: PaletteModel
    /// Where a model with no window of its own, such as the panel over another app, sends what a window would do and
    /// show; `nil` for a browser window's own model.
    @ObservationIgnored var elsewhere: ShellElsewhere?
    /// The item the window of this model is for, when the window is an item's own; `nil` for a browser window.
    ///
    /// The item commands then act on it, whatever the browser shows.
    var windowItem: WindowItem?

    // Panels and prompts.
    var infoPanelShown = false
    /// The small sheet that is open, if one is.
    var nameSheet: NameSheetKind?
    /// The items the Add Tag sheet's tag picker changes, while it is open.
    var tagSheet: TagSheetTarget?
    /// Whether the open item's panel shows its tag picker.
    var panelTagPickerShown = false
    /// The item the Change Type sheet is open for, if it is.
    var changeTypeTarget: ChangeTypeTarget?
    /// The type the palette's Return with nothing found makes, as its offer names it.
    var paletteNewType = MarfaTypes.note
    /// Quick Add, while it shows.
    var quickAdd: QuickAddModel?
    /// Whether Quick Add fades as it goes: on Esc it does, and after Add it goes at once.
    var quickAddFadesOut = true
    /// Whether this model draws pages, as a browser window’s does.
    ///
    /// A model with no window, such as one that hosts Quick Add in a panel over other apps, sets it to `false`, so
    /// nothing it shows offers to open a new item’s page.
    @ObservationIgnored var showsPages = true
    /// A new item's page, while it shows.
    var newItem: NewItemModel?
    /// Leaving a new item's page that holds words, while the person is asked whether to discard them.
    var newItemLeave: NewItemLeave?
    /// Leaving a new item's page while its Add runs, which waits for the Add to finish.
    @ObservationIgnored var newItemLeaveAfterAdd: NewItemLeave?

    /// The files chosen or dropped, while the dialog that adds them shows.
    var addingFiles: AddFilesModel?
    /// Whether the file chooser for Add Files shows.
    var isChoosingFiles = false
    /// The name or Change Type sheet that shows, which a dismissal the person chooses cancels.
    @ObservationIgnored let shownSheet = ShownSheet()
    /// The window's deletes, with their question and progress.
    let deletes: DeleteFlow
    /// What the model reads the time from, which a test replaces.
    @ObservationIgnored var now: () -> Date = Date.init
    private(set) var notice: ShellNotice?
    var previewURL: URL?
    @ObservationIgnored private var noticeTask: Task<Void, Never>?

    @ObservationIgnored private var narrowings: [Place: ListNarrowing] = [:]
    @ObservationIgnored var viewQueries: [String: SavedViewQuery] = [:]
    @ObservationIgnored private var syncedPlace: Place?
    let defaults: UserDefaults
    let instanceID: String

    /// - Parameter marfa: What the Marfa's windows share, which this window reads its catalog, counts, favourites and
    ///   recent items from.
    public init(marfa: MarfaModel) {
        let reference = ModelReference()
        deletes = DeleteFlow(backend: marfa.backend, window: Self.deleteWindow(reference))
        self.marfa = marfa
        services = marfa.services
        backend = marfa.backend
        propertyEdits = PropertyEditModel(
            editing: marfa.backend, unsaved: marfa.services.unsavedText, setAside: marfa.setAside)
        defaults = marfa.defaults
        instanceID = marfa.instanceID
        palette = PaletteModel(pageSize: Self.searchLimit) {
            [backend = marfa.backend, preferences = marfa.services.preferences] words in
            try await backend.search(words, in: preferences.searchScope.tier, limit: Self.searchLimit)
        }
        display =
            marfa.defaults.string(forKey: Self.displayKey(marfa.instanceID)).flatMap(ListDisplay.init(rawValue:))
            ?? .list
        layout = ListLayout.read(marfa.instanceID, from: marfa.defaults)
        reference.model = self
    }

    static func displayKey(_ instanceID: String) -> String { "shell.display.\(instanceID)" }

    var navigation: NavigationHub { services.navigation }
    var place: Place { services.navigation.place }

    /// Whether the open item fills the page, as opposed to sitting beside the list.
    var itemFillsPage: Bool {
        guard navigation.openItemID != nil else { return false }
        return listing == nil || services.preferences.itemOpening != .besideList
    }

    var isItemBesideList: Bool { navigation.openItemID != nil && !itemFillsPage }

    /// Whether an item, or a new item's page, fills the page and leaves no room for the place.
    var placeIsHidden: Bool {
        newItem != nil ? newItemFillsPage : navigation.openItemID != nil && itemFillsPage
    }

    /// Reads how long the Bin keeps an item, for its rule and its Expires column.
    func readBinRetention() async {
        binRetentionDays = await backend.binRetentionDays()
    }

    // MARK: Keeping the page in step with navigation

    /// Brings the listings and the open item in step with where the navigation is.
    ///
    /// The window calls it when the place, the open item or an open request changes. It does the same work however
    /// often it is called.
    func sync() {
        if let request = navigation.takeOpenRequest() { open(request.itemID, as: request.opening) }

        let place = navigation.place
        if place != syncedPlace {
            syncedPlace = place
            selection.clear()
            filtersShown = false
            lastPrefetch = nil
            typedPrefix.reset()
            isRestoringListSpot = true
            holdsPlace = false
            placeMoves += 1
            narrowing = narrowings[place] ?? ListNarrowing()
            previewURL = nil
            infoPanelShown = false
            panelTagPickerShown = false
            syncHome(place == .home)
            if case .collection(let id) = place {
                placeItem = PlaceQuery.item(withID: id).map { services.listings.listing(for: $0) }
                // Opening a collection's page opens the collection, so it leads the recent ones.
                marfa.recent.record(id)
            } else {
                placeItem = nil
            }
            // A view read before is told at each open; one read now is told when it arrives.
            if case .view(let id) = place, let view = viewQueries[id] { tellIfOrderNotApplied(view) }
        }
        updateListing()

        let openID = navigation.openItemID
        if titleCaretAfterAdd?.itemID != openID { titleCaretAfterAdd = nil }
        if watcher?.itemID != openID {
            // The item's page held the keyboard, or its Close button did, so the list takes it back as the item goes.
            if openID == nil, watcher != nil, !placeIsHidden, !overlayIsOpen { listKeyboardReturns += 1 }
            watcher = openID.map { id in
                ItemWatcher(itemID: id, source: services.listings) { [weak self] in self?.binRow(of: id) }
            }
            infoPanelShown = false
            panelTagPickerShown = false
        }
    }

    private func updateListing() {
        defer { keepNestedCollections() }
        let place = navigation.place
        var viewQuery: ItemQuery?
        if case .view(let id) = place {
            viewQuery = viewQueries[id]?.query
            if viewQuery == nil { loadView(id) }
        }
        guard let query = PlaceQuery.query(for: place, narrowing: narrowing, view: viewQuery) else {
            listing = nil
            return
        }
        let readsBin = place == .bin
        if let listing, listingReadsBin == readsBin {
            listing.change(to: query)
        } else {
            listingReadsBin = readsBin
            listing =
                readsBin
                ? services.listings.listing(for: .bin, narrowedBy: query) : services.listings.listing(for: query)
        }
    }

    /// Keeps the nested collections made for the collection the page shows, in the sort its items have, and none for
    /// another place.
    private func keepNestedCollections() {
        guard case .collection(let id) = navigation.place else {
            nestedCollections = nil
            return
        }
        let sort = listing?.query.sort
        if let nestedCollections, nestedCollections.parent == id, nestedCollections.sort == sort { return }
        nestedCollections = NestedCollections(source: services.listings, parent: id, sort: sort)
    }

    /// The counts the type tabs show: the shared ones where the tabs count every item, else the list's own.
    var tabCounts: TypeCountModel { typeCountQuery == MarfaModel.unnarrowedCountQuery ? marfa.typeCounts : typeCounts }

    /// The query the type tabs count: the list shown with no type chosen, so each tab counts what it would list.
    ///
    /// It is `nil` where the place has no type tabs.
    var typeCountQuery: ItemQuery? {
        switch place {
        case .allItems, .library, .feed, .tag:
            var unchosen = narrowing
            unchosen.choose(type: nil)
            guard var query = PlaceQuery.query(for: place, narrowing: unchosen) else { return nil }
            query.sort = nil
            return query
        default:
            return nil
        }
    }

    /// Says that a view's order was not applied, for a view the person has just opened.
    private func tellIfOrderNotApplied(_ view: SavedViewQuery) {
        if !view.orderApplied { showNotice(Words.viewOrderNotApplied) }
    }

    private func loadView(_ id: String) {
        Task {
            guard let query = await backend.query(forView: id) else {
                showProblem(Words.viewMissing)
                return
            }
            viewQueries[id] = query
            if navigation.place == .view(id) {
                updateListing()
                tellIfOrderNotApplied(query)
            }
        }
    }

    /// Reads the lists Home shows, which only Home needs.
    private func syncHome(_ atHome: Bool) {
        guard atHome else {
            homeLibrary = nil
            homeFeed = nil
            return
        }
        if homeLibrary == nil, let query = PlaceQuery.query(for: .library, narrowing: ListNarrowing()) {
            homeLibrary = services.listings.listing(for: query)
        }
        if homeFeed == nil, let query = PlaceQuery.query(for: .feed, narrowing: ListNarrowing()) {
            homeFeed = services.listings.listing(for: query)
        }
    }

    /// How many favourites Home shows, which is as many as it has up to ``PartSize/homeFavourites``.
    var homeFavouriteCount: Int { min(marfa.favourites?.count ?? 0, PartSize.homeFavourites) }

    // MARK: Layout

    /// Keeps how the Marfa's lists are laid out.
    func setLayout(_ layout: ListLayout) {
        guard layout != self.layout else { return }
        self.layout = layout
        layout.write(instanceID, to: defaults)
    }

    // MARK: Narrowing

    func setNarrowing(_ narrowing: ListNarrowing) {
        guard narrowing != self.narrowing else { return }
        self.narrowing = narrowing
        narrowings[navigation.place] = narrowing
        lastPrefetch = nil
        updateListing()
    }

    // MARK: Rows on screen

    /// The list's scroll view shows these rows, and reads ahead of them.
    func rowsOnScreen(_ rows: Set<Int>) {
        guard rows != viewport.visible else { return }
        viewport.show(rows)
        keepListSpot()
        guard let listing, let window = viewport.window(count: listing.count), window != lastPrefetch else { return }
        lastPrefetch = window
        listing.prefetch(window)
    }

    // MARK: Selection

    /// The ID of the row at `index` of the list shown.
    func id(at index: Int) -> String? { listing?.id(at: index) }

    /// The mouse goes down on the row at `index`.
    ///
    /// A plain press on a row that is one of several selected keeps the selection, so the selection can be dragged; the
    /// press selects only that row if the mouse comes up with no drag (``releaseClick(_:)``).
    func click(_ index: Int, command: Bool, shift: Bool, waitsForDrag: Bool = true) {
        guard let listing, let id = listing.id(at: index) else { return }
        collapsingTo = nil
        if waitsForDrag, !command, !shift, selection.contains(id), selection.count > 1 {
            collapsingTo = id
        } else if shift {
            selection.extend(to: index, count: listing.count, idAt: listing.id(at:))
        } else if command {
            selection.toggle(id, at: index)
        } else {
            selection.select(only: id, at: index)
        }
    }

    /// Selects only the row at `index`, as an action that opens or selects it does, with no drag to wait for.
    func select(only index: Int) { click(index, command: false, shift: false, waitsForDrag: false) }

    /// The mouse comes up on the row at `index` with no drag since it went down.
    func releaseClick(_ index: Int) {
        defer { collapsingTo = nil }
        guard let listing, let id = listing.id(at: index), collapsingTo == id else { return }
        selection.select(only: id, at: index)
    }

    func selectAll() {
        guard let listing else { return }
        selection.selectAll(count: listing.count, idAt: listing.id(at:))
    }

    /// The items an action applies to: the selection, or the open item when nothing is selected.
    ///
    /// While a new item's page shows, only what is on screen: the selection in the list beside the page, and never the
    /// open item, which the page stands over. An item's own window acts on its item alone.
    var targets: [String] {
        if let windowItem { return [windowItem.id] }
        if newItem != nil { return newItemFillsPage ? [] : orderedSelection }
        if !selection.isEmpty { return orderedSelection }
        return navigation.openItemID.map { [$0] } ?? []
    }

    private var orderedSelection: [String] {
        selection.ids.sorted()
    }

    /// How many items an action applies to, worked out as `targets` is but from the selection's count, so asking
    /// copies and sorts nothing.
    var targetCount: Int {
        if windowItem != nil { return 1 }
        if newItem != nil { return newItemFillsPage ? 0 : selection.count }
        if !selection.isEmpty { return selection.count }
        return navigation.openItemID == nil ? 0 : 1
    }

    /// The one item an action applies to, or `nil` when it applies to none or to several.
    var singleTarget: String? {
        guard targetCount == 1 else { return nil }
        if let windowItem { return windowItem.id }
        if newItem != nil || !selection.isEmpty { return selection.ids.first }
        return navigation.openItemID
    }

    // MARK: Opening

    /// Whether the item `id` can open in a window of its own.
    ///
    /// Any item can, except one only the Marfa's Bin lists: a window of its own reads the copy alone, so it would say
    /// the item is gone. An item in the Bin that the copy holds opens there, with its text and Restore.
    func canOpenInWindow(_ id: String) -> Bool {
        guard place == .bin else { return true }
        return watcher?.itemID == id && watcher?.heldVersion != nil
    }

    /// Opens the item as `opening` or the person's setting says.
    ///
    /// An item only the Marfa's Bin lists opens in this window, which knows the Bin's row of an item the copy does not
    /// hold.
    ///
    /// Opening it in this window leaves a new item's page, which asks first when the page holds words.
    func open(_ id: String, as opening: ItemOpening? = nil) {
        // A model with no window hands the item to the browser window, which opens it as its own setting says.
        if let elsewhere {
            marfa.recent.record(id)
            elsewhere.open(id, opening)
            return
        }
        if let windowItem {
            openFromItemWindow(id, as: opening, in: windowItem)
            return
        }
        let opening = opening ?? services.preferences.itemOpening
        let inThisWindow = opening != .ownWindow || !canOpenInWindow(id)
        if inThisWindow {
            guard leaveNewItem(then: { [weak self] in self?.open(id, as: opening) }) else { return }
        }
        marfa.recent.record(id)
        switch opening {
        case .ownWindow where !canOpenInWindow(id):
            navigation.show(item: id)
            sync()
        case .ownWindow:
            pendingWindow = ItemWindowValue(instanceID: instanceID, itemID: id)
        case .fullPane, .besideList:
            keepOpenedRow(id)
            navigation.show(item: id)
            holdsPlace = placeIsHidden
            sync()
        }
    }

    func openRow(at index: Int) {
        guard let id = listing?.id(at: index) else { return }
        openListed(id)
    }

    /// Opens an item of the list shown: on the list of every collection, the collection's page, and otherwise the item.
    func openListed(_ id: String) {
        if listsCollections { go(to: .collection(id)) } else { open(id) }
    }

    /// Closes the open item, or a new item's page, which is all Close does while one shows.
    func closeItem() {
        if let windowItem {
            windowItem.close()
            return
        }
        if newItem != nil {
            leaveNewItem(then: {})
            return
        }
        navigation.show(item: nil)
        sync()
    }

    func go(to place: Place) {
        guard leaveNewItem(then: { [weak self] in self?.go(to: place) }) else { return }
        navigation.go(to: place)
        sync()
    }

    /// Goes back, or leaves a new item's page for what showed before it.
    func back() {
        if newItem != nil {
            leaveNewItem(then: {})
            return
        }
        navigation.back()
        sync()
    }

    func forward() {
        guard leaveNewItem(then: { [weak self] in self?.forward() }) else { return }
        navigation.forward()
        sync()
    }

    // MARK: Notices

    func showNotice(_ text: String, undo: UndoStep? = nil, opens itemID: String? = nil) {
        post(ShellNotice(text: text, kind: .info, undo: undo, opens: itemID), lasting: true)
    }

    func showProblem(_ text: String) {
        if let elsewhere {
            elsewhere.tell(text)
            return
        }
        post(ShellNotice(text: text, kind: .problem), lasting: false)
    }

    func dismissNotice() {
        noticeTask?.cancel()
        notice = nil
    }

    private func post(_ notice: ShellNotice, lasting: Bool) {
        noticeTask?.cancel()
        self.notice = notice
        guard lasting else { return }
        let id = notice.id
        noticeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(8))
            guard !Task.isCancelled, let self, self.notice?.id == id else { return }
            self.notice = nil
        }
    }

    // MARK: Changing items

    /// Applies an action to items and says what became of it.
    func apply(_ action: ItemAction, to ids: [String]) async {
        var ids = ids
        if action != .restore, action != .moveToBin {
            let binned = ids.filter(isKnownInBin)
            if !binned.isEmpty {
                showProblem(Words.inBinCantChange(count: binned.count))
                ids.removeAll(where: binned.contains)
            }
        }
        guard !ids.isEmpty else { return }
        if action == .moveToBin, await unsavedBeforeBinning(ids) != nil { return }
        report(await backend.apply(action, to: ids), of: action, on: ids)
    }

    /// Whether this window knows the item is in the Bin: it is the open item and its page says so, or the Bin's list
    /// shows it.
    private func isKnownInBin(_ id: String) -> Bool {
        if let shown = windowItem?.watcher ?? watcher, shown.itemID == id, case .inBin = shown.status { return true }
        return binRow(of: id) != nil
    }

    /// Saves the text of an item's own window before its item goes to the Bin, which refuses a save after that, and
    /// gives why it may not go, having said so, or `nil` when it may.
    ///
    /// When some text cannot be kept, nothing goes and the window stays open with it.
    func unsavedBeforeBinning(_ ids: [String]) async -> String? {
        guard let windowItem, ids.contains(windowItem.id) else { return nil }
        guard let failure = await services.unsavedText.flushAll(reportShown: false).failures.first else { return nil }
        showProblem(Words.notBinnedBecauseUnsaved(failure.reason))
        return failure.reason
    }

    /// Says what became of `action` on `ids`: why it failed, or that it is done.
    ///
    /// Both kinds of window word it here. An item's own window closes once its item is in the Bin, so a browser window
    /// tells the person how it went, when one is open.
    func report(_ result: BatchResult, of action: ItemAction, on ids: [String]) {
        let failed = Set(result.failures.map(\.id))
        let done = ids.filter { !failed.contains($0) }
        switch action {
        case .archive, .moveToBin, .restore, .unarchive:
            selection.remove(done)
        default: break
        }
        let closesWindow = action == .moveToBin && windowItem.map { done.contains($0.id) } == true
        if let first = result.failures.first {
            let problem = Words.failure(first.reason, count: result.failures.count, of: ids.count)
            if closesWindow { navigation.tell(problem) } else { showProblem(problem) }
        } else if closesWindow, let undo = Self.undoStep(for: action, ids: ids) {
            navigation.askToShow(
                HandedNotice(
                    text: Words.done(action, count: ids.count), undoTitle: undo.title, undoAction: undo.action,
                    ids: undo.ids))
        } else {
            let step = Self.undoStep(for: action, ids: ids)
            showNotice(Words.done(action, count: ids.count), undo: step)
            step.map(remember)
        }
        if closesWindow { windowItem?.close() }
    }

    /// The Bin's listing while the window shows the Bin read from the Marfa, else `nil`.
    var binListing: (any ItemListing)? {
        place == .bin && listingReadsBin ? listing : nil
    }

    /// The row the Bin's list shows for `id`, for an item the copy does not hold, or `nil` where it shows none.
    func binRow(of id: String) -> ItemRow? {
        binListing?.readRow(of: id)
    }

    /// Closes the open item when it is among `ids`, which this window deleted for good, so its page never says the
    /// item was deleted somewhere else.
    func closeOpenItem(ifAmong ids: [String]) {
        guard windowItem == nil, let open = navigation.openItemID, ids.contains(open) else { return }
        navigation.show(item: nil)
        sync()
    }

    // MARK: Files and links

    /// Shows the file of the item `id` in Quick Look.
    func quickLook(_ id: String) async {
        do {
            guard let url = try await backend.fileCopy(of: id) else {
                showNotice(Words.noFile)
                return
            }
            previewURL = url
        } catch {
            showProblem(Words.couldNotShowFile)
        }
    }

    /// The link to hand to another app: the web address when the Marfa gave one, else the app's own link.
    func shareLink(of id: String) -> URL? {
        ShellLinks.share(instanceID: instanceID, itemID: id, web: backend.webURL(of: id))
    }

    /// The link that opens the item in this app.
    func appLink(of id: String) -> URL? {
        ItemAppLink(instanceID: instanceID, itemID: id)?.url
    }
}
