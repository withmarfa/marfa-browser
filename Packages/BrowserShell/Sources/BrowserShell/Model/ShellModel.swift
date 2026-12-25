import BrowserCore
import Foundation
import Marfa
import Observation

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

/// What one browser window does: it runs the commands, opens items, and holds the notices.
///
/// What the window shows of its place (the list, its selection, the open item) is its ``PageModel``. Its sheets and
/// prompts are its ``ShellSheets``, its palette and Quick Add are its ``PaletteHost`` and ``QuickAddHost``, and its
/// deletes run in its ``DeleteFlow``. What every window of the Marfa shares (the catalog, the counts, the favourites,
/// the recent items and the held changes) is the ``MarfaModel`` it is made from. It holds no row: the views read them
/// from the listing as they appear.
@MainActor
@Observable
final class ShellModel {
    /// What the Marfa's windows share.
    let marfa: MarfaModel
    let services: BrowserServices
    let backend: any ShellBackend
    let cardPictures = CardPictures()
    /// What the window shows of its place.
    let page: PageModel
    /// The property the item panel is changing, kept by the window so a value outlives the page it was typed on.
    let propertyEdits: PropertyEditModel

    /// How the palette and Quick Add reach this window's keyboard, and what held it when they opened.
    @ObservationIgnored var keyboard = KeyboardHolding()
    /// How many times the keyboard was given back to the list as the palette or Quick Add closed.
    var listKeyboardReturns = 0

    /// The page the window's find commands act on.
    let findTarget = FindTarget()

    /// Where an item should open in a window of its own, until the view asks for the window.
    var pendingWindow: ItemWindowValue?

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

    /// The palette, which finds items and commands over the page: its items mode is the panel over another app's too.
    let paletteHost: PaletteHost
    /// Quick Add, which the panel over another app has as well.
    let quickAddHost: QuickAddHost
    /// The item the window of this model is for, when the window is an item's own; `nil` for a browser window.
    ///
    /// The item commands then act on it, whatever the browser shows.
    var windowItem: WindowItem?

    /// The sheets and prompts the window shows over its page, and a new item's page.
    let sheets: ShellSheets
    /// The window's deletes, with their question and progress.
    let deletes: DeleteFlow
    /// Quick Look over the window, which follows the list's selection.
    let quickLook: QuickLook
    /// Open With, Save a Copy and Print for the open item's file.
    let fileCommands: ItemFileCommands
    private(set) var notice: ShellNotice?
    @ObservationIgnored private var noticeTask: Task<Void, Never>?

    let instanceID: String
    let rowPatience: Duration

    /// - Parameter marfa: What the Marfa's windows share, which this window reads its catalog, counts, favourites and
    ///   recent items from.
    convenience init(marfa: MarfaModel) {
        self.init(marfa: marfa, rowPatience: .seconds(1))
    }

    /// - Parameter rowPatience: How long a new item's page waits for its item's row after Add before it gives way to
    ///   the item's page anyway.
    init(marfa: MarfaModel, rowPatience: Duration) {
        self.rowPatience = rowPatience
        let reference = ModelReference()
        let page = PageModel(marfa: marfa, window: Self.pageWindow(reference))
        self.page = page
        sheets = ShellSheets(marfa: marfa, page: page, window: Self.sheetsWindow(reference))
        deletes = DeleteFlow(
            backend: marfa.backend, window: Self.deleteWindow(reference), unsaved: marfa.services.unsavedText)
        quickLook = QuickLook(window: Self.quickLookWindow(reference))
        fileCommands = ItemFileCommands(window: Self.fileCommandsWindow(reference))
        self.marfa = marfa
        services = marfa.services
        backend = marfa.backend
        propertyEdits = PropertyEditModel(
            editing: marfa.backend, unsaved: marfa.services.unsavedText, setAside: marfa.setAside)
        instanceID = marfa.instanceID
        let quickAdd = QuickAddHost(marfa: marfa, window: Self.quickAddWindow(reference))
        quickAddHost = quickAdd
        paletteHost = PaletteHost(marfa: marfa, quickAdd: quickAdd, window: Self.paletteWindow(reference))
        reference.model = self
    }

    var navigation: NavigationHub { services.navigation }
    var place: Place { services.navigation.place }

    /// Whether the open item fills the page, as opposed to sitting beside the list.
    var itemFillsPage: Bool {
        guard navigation.openItemID != nil else { return false }
        return page.listing == nil || services.preferences.itemOpening != .besideList
    }

    var isItemBesideList: Bool { navigation.openItemID != nil && !itemFillsPage }

    /// Whether an item, or a new item's page, fills the page and leaves no room for the place.
    var placeIsHidden: Bool {
        sheets.newItem != nil ? sheets.newItemFillsPage : navigation.openItemID != nil && itemFillsPage
    }

    // MARK: Keeping the page in step with navigation

    /// Brings the page and the window in step with where the navigation is.
    ///
    /// The window calls it when the place, the open item or an open request changes. It does the same work however
    /// often it is called.
    func sync() {
        settleViews()
        if let request = navigation.takeOpenRequest() { open(request.itemID, as: request.opening) }

        let changes = page.sync()
        if changes.placeMoved { quickLook.close() }
        if changes.placeMoved || changes.itemChanged { sheets.infoPanelShown = false }
        // The item's page held the keyboard, or its Close button did, so the list takes it back as the item goes.
        if changes.itemClosed, !placeIsHidden, !overlayIsOpen { listKeyboardReturns += 1 }
    }

    /// What the sheets need of the window of `reference`, which holds the model weakly so the sheets, which it owns,
    /// keep no cycle.
    static func sheetsWindow(_ reference: ModelReference) -> ShellSheets.Window {
        ShellSheets.Window(
            targets: { reference.model?.targets ?? [] },
            hidePalette: {
                reference.model?.paletteHost.close()
            },
            report: { result, action, ids in reference.model?.report(result, of: action, on: ids) },
            go: { reference.model?.go(to: $0) },
            openAdded: { id in
                guard let model = reference.model else { return }
                model.open(id, as: model.newItemOpening)
            },
            open: { reference.model?.open($0) },
            tell: { reference.model?.showNotice($0) },
            tellProblem: { reference.model?.showProblem($0) })
    }

    /// What the page needs of this window, held weakly so the page, which the model owns, keeps no cycle.
    static func pageWindow(_ reference: ModelReference) -> PageModel.Window {
        PageModel.Window(
            placeIsHidden: { reference.model?.placeIsHidden ?? false },
            tell: { reference.model?.showNotice($0) },
            tellProblem: { reference.model?.showProblem($0) })
    }

    /// The items an action applies to: the selection, or the open item when nothing is selected.
    ///
    /// While a new item's page shows, only what is on screen: the selection in the list beside the page, and never the
    /// open item, which the page stands over. An item's own window acts on its item alone.
    var targets: [String] {
        if let windowItem { return [windowItem.id] }
        if sheets.newItem != nil { return sheets.newItemFillsPage ? [] : orderedSelection }
        if !page.selection.isEmpty { return orderedSelection }
        return navigation.openItemID.map { [$0] } ?? []
    }

    private var orderedSelection: [String] {
        page.selection.ids.sorted()
    }

    /// How many items an action applies to, worked out as `targets` is but from the selection's count, so asking
    /// copies and sorts nothing.
    var targetCount: Int {
        if windowItem != nil { return 1 }
        if sheets.newItem != nil { return sheets.newItemFillsPage ? 0 : page.selection.count }
        if !page.selection.isEmpty { return page.selection.count }
        return navigation.openItemID == nil ? 0 : 1
    }

    /// The one item an action applies to, or `nil` when it applies to none or to several.
    var singleTarget: String? {
        guard targetCount == 1 else { return nil }
        if let windowItem { return windowItem.id }
        if sheets.newItem != nil || !page.selection.isEmpty { return page.selection.ids.first }
        return navigation.openItemID
    }

    // MARK: Opening

    /// Whether the item `id` can open in a window of its own.
    ///
    /// Any item can, except one only the Marfa's Bin lists: a window of its own reads the copy alone, so it would say
    /// the item is gone. An item in the Bin that the copy holds opens there, with its text and Restore.
    func canOpenInWindow(_ id: String) -> Bool {
        guard place == .bin else { return true }
        return page.watcher?.itemID == id && page.watcher?.heldVersion != nil
    }

    /// Opens the item as `opening` or the person's setting says.
    ///
    /// An item only the Marfa's Bin lists opens in this window, which knows the Bin's row of an item the copy does not
    /// hold.
    ///
    /// Opening it in this window leaves a new item's page, which asks first when the page holds words.
    ///
    /// A collection opens as its page at once when the caller passes its `row`; otherwise it gives way to its page
    /// once it is read (`showCollectionInstead`). A collection in the Bin opens as an item, with Restore.
    func open(_ id: String, listed row: ItemRow? = nil, as opening: ItemOpening? = nil) {
        if let row, row.id == id, opensAsCollection(row) {
            openCollection(id)
            return
        }
        if let windowItem {
            openFromItemWindow(id, as: opening, in: windowItem)
            return
        }
        let opening = opening ?? services.preferences.itemOpening
        let inThisWindow = opening != .ownWindow || !canOpenInWindow(id)
        if inThisWindow {
            guard sheets.leaveNewItem(then: { [weak self] in self?.open(id, as: opening) }) else { return }
        }
        marfa.recent.record(id)
        switch opening {
        case .ownWindow where !canOpenInWindow(id):
            navigation.show(item: id)
            sync()
        case .ownWindow:
            pendingWindow = ItemWindowValue(instanceID: instanceID, itemID: id)
        case .fullPane, .besideList:
            page.keepOpenedRow(id)
            navigation.show(item: id)
            page.holdsPlace = placeIsHidden
            sync()
        }
    }

    func openRow(at index: Int) {
        guard let id = page.id(at: index) else { return }
        if page.listsCollections { openCollection(id) } else { open(id, listed: page.listing?.row(at: index)) }
    }

    /// Whether the listed `row` opens as its collection's page: a collection that is not in the Bin.
    private func opensAsCollection(_ row: ItemRow) -> Bool {
        place != .bin && row.state != .trashed && CardFaces.isCollection(row, names: marfa.catalog.typeNames)
    }

    /// Opens an item of the list shown, the one the selection ends at: on the list of every collection, the
    /// collection's page, and otherwise the item.
    func openListed(_ id: String) {
        if page.listsCollections { return openCollection(id) }
        let row = page.listing.flatMap { listing in
            page.selection.cursorIndex(count: listing.count, idAt: listing.id(at:)).flatMap(listing.row(at:))
        }
        open(id, listed: row)
    }

    /// Shows the page of the collection `id`, which only a browser window has: an item's own window hands it to one.
    func openCollection(_ id: String) {
        if let windowItem {
            navigation.open(id, as: .fullPane)
            windowItem.bringBrowserForward()
        } else {
            go(to: .collection(id))
        }
    }

    /// The open item once it is read and is a collection, which shows as its collection's page instead.
    ///
    /// On the Bin it stays an item, even once restored.
    var openCollectionID: String? {
        guard place != .bin, case .present(let row)? = (windowItem?.watcher ?? page.watcher)?.status,
            CardFaces.isCollection(row, names: marfa.catalog.typeNames)
        else { return nil }
        return row.id
    }

    /// Shows the open item's collection page in place of the item once it is read and is a collection.
    ///
    /// It is no new step of history. An item's own window hands the item to a browser window and closes.
    func showCollectionInstead() {
        guard let id = openCollectionID else { return }
        if let windowItem {
            openCollection(id)
            windowItem.close()
        } else if navigation.openItemID == id {
            navigation.showInstead(.collection(id))
            sync()
        }
    }

    /// Closes the open item, or a new item's page, which is all Close does while one shows.
    func closeItem() {
        if let windowItem {
            windowItem.close()
            return
        }
        if sheets.newItem != nil {
            sheets.leaveNewItem(then: {})
            return
        }
        navigation.show(item: nil)
        sync()
    }

    func go(to place: Place) {
        guard sheets.leaveNewItem(then: { [weak self] in self?.go(to: place) }) else { return }
        navigation.go(to: place)
        sync()
    }

    /// Goes back, or leaves a new item's page for what showed before it.
    func back() {
        if sheets.newItem != nil {
            sheets.leaveNewItem(then: {})
            return
        }
        navigation.back()
        sync()
    }

    func forward() {
        guard sheets.leaveNewItem(then: { [weak self] in self?.forward() }) else { return }
        navigation.forward()
        sync()
    }

    // MARK: Notices

    func showNotice(_ text: String, undo: UndoStep? = nil, opens itemID: String? = nil) {
        post(ShellNotice(text: text, kind: .info, undo: undo, opens: itemID), lasting: true)
    }

    func showProblem(_ text: String, undo: UndoStep? = nil) {
        post(ShellNotice(text: text, kind: .problem, undo: undo), lasting: false)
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
        if let shown = windowItem?.watcher ?? page.watcher, shown.itemID == id, case .inBin = shown.status {
            return true
        }
        return page.binRow(of: id) != nil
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
    /// The count and the undo are of the items that moved. Those already as asked stay as they were, and the selection
    /// lets go of them with the rest. Both kinds of window word it here. An item's own window closes once its item is
    /// in the Bin, so a browser window tells the person how it went, when one is open.
    func report(_ result: BatchResult, of action: ItemAction, on ids: [String]) {
        let moved = result.moved(of: ids)
        switch action {
        case .archive, .moveToBin, .restore, .unarchive:
            let failed = Set(result.failures.map(\.id))
            page.selection.remove(ids.filter { !failed.contains($0) })
        default: break
        }
        let closesWindow = action == .moveToBin && windowItem.map { moved.contains($0.id) } == true
        let step = Self.undoStep(for: action, ids: moved)
        if let problem = result.failureWords(of: ids) {
            if closesWindow {
                navigation.tell(problem)
            } else {
                showProblem(problem, undo: step)
                step.map(remember)
            }
        } else if closesWindow, let step {
            navigation.askToShow(
                HandedNotice(text: Words.done(action, count: moved.count), undoAction: step.action, ids: step.ids))
        } else {
            let said =
                moved.isEmpty ? Words.alreadyDone(action, count: ids.count) : Words.done(action, count: moved.count)
            said.map { showNotice($0, undo: step) }
            step.map(remember)
        }
        if closesWindow { windowItem?.close() }
    }

    /// Closes the open item when it is among `ids`, which this window deleted for good, so its page never says the
    /// item was deleted somewhere else.
    func closeOpenItem(ifAmong ids: [String]) {
        guard windowItem == nil, let open = navigation.openItemID, ids.contains(open) else { return }
        navigation.show(item: nil)
        sync()
    }

    // MARK: Files and links

    /// Shows the file of the item `id` in Quick Look, which then follows the list's selection.
    func quickLook(_ id: String) async {
        await quickLook.open(id, title: listedItem(id)?.title ?? "")
    }

    /// Closes Quick Look while it shows, and otherwise shows the selected item's file, as Space does in the list.
    func toggleQuickLook() {
        if quickLook.isShown {
            quickLook.close()
        } else {
            perform(.quickLook)
        }
    }

    /// The item the list's selection ends at, with its name, or `nil` while there is none.
    var cursorItem: (id: String, title: String)? {
        guard let listing = page.listing,
            let index = page.selection.cursorIndex(count: listing.count, idAt: listing.id(at:)),
            let id = listing.id(at: index)
        else { return nil }
        return (id, listing.row(at: index).map(RowText.name) ?? "")
    }

    /// The item `id` as the selection ends at it, or `nil` when the selection ends elsewhere.
    private func listedItem(_ id: String) -> (id: String, title: String)? {
        cursorItem.flatMap { $0.id == id ? $0 : nil }
    }

    /// What Quick Look needs of the window of `reference`, held weakly so Quick Look, which the model owns, keeps no
    /// cycle.
    static func quickLookWindow(_ reference: ModelReference) -> QuickLook.Window {
        QuickLook.Window(
            cursorItem: { reference.model?.cursorItem },
            fileCopy: { id in try await reference.model?.backend.fileCopy(of: id) },
            grid: { reference.model?.page.grid ?? .list },
            listKey: { action in
                guard let model = reference.model else { return }
                ListKeys.act(action, model: model, grid: model.quickLook.grid)
            },
            tell: { reference.model?.showNotice($0) },
            tellProblem: { reference.model?.showProblem($0) })
    }

    static func fileCommandsWindow(_ reference: ModelReference) -> ItemFileCommands.Window {
        ItemFileCommands.Window(
            openItemID: {
                guard let model = reference.model else { return nil }
                return model.windowItem?.id ?? model.navigation.openItemID
            },
            fileCopy: { id in try await reference.model?.backend.fileCopy(of: id) },
            tellProblem: { reference.model?.showProblem($0) })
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
