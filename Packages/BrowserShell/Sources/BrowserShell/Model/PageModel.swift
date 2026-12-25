import BrowserCore
import BrowserDesign
import Foundation
import Marfa
import Observation

/// How a list is drawn.
enum ListDisplay: String, Hashable, Sendable, Codable, CaseIterable {
    case list
    case gallery
}

/// What one window shows of its place: the list and how it is narrowed, laid out and selected, the open item's watcher,
/// and the lists of Home and of a collection.
///
/// It turns the place and the open item of ``NavigationHub`` into the listings the views draw. Each window has its own,
/// beside its ``ShellModel``; what every window of the Marfa shares is the ``MarfaModel`` it reads. It holds no row: the
/// views read them from the listing as they appear.
@MainActor
@Observable
final class PageModel {
    /// What the page needs from the window it is in.
    struct Window {
        /// Whether an item, or a new item's page, fills the page and leaves no room for the place.
        var placeIsHidden: @MainActor () -> Bool = { false }
        /// Says something to the person.
        var tell: @MainActor (String) -> Void = { _ in }
        /// Says something went wrong.
        var tellProblem: @MainActor (String) -> Void = { _ in }
    }

    /// What `sync()` found had changed, for the window to bring its own parts in step.
    struct Changes: Equatable {
        /// The place is not the one last synced.
        var placeMoved = false
        /// The open item is not the one last watched.
        var itemChanged = false
        /// The open item went and nothing took its place, so the list takes the keyboard back unless something else holds
        /// it.
        var itemClosed = false
    }

    let marfa: MarfaModel
    private let window: Window
    let defaults: UserDefaults
    /// The counts of the list's own narrowing, for the type tabs where they do not count every item.
    let typeCounts = TypeCountModel()

    /// The listing of the place shown, or `nil` for a place that is not a list.
    private(set) var listing: (any ItemListing)?
    /// Where the gallery has found a day to start in the list shown, and the item it found there, which a new query
    /// forgets.
    private(set) var dayStarts: [Int: String] = [:]
    /// Whether ``listing`` reads the Marfa's own Bin rather than the copy, so a move to or from the Bin makes a new one.
    @ObservationIgnored private var listingReadsBin = false
    /// What narrows and orders the place shown.
    private(set) var narrowing = ListNarrowing()
    var display: ListDisplay {
        didSet {
            defaults.set(display.rawValue, forKey: Self.displayKey(marfa.instanceID))
            if display != oldValue {
                // The other display is a new scroll view, which starts at the top. Its lines hold other rows, so the
                // first row on screen is a different place there: a selected row in view is the place instead.
                keepSelectedRowInView(grid: oldValue == .list ? .list : galleryGrid)
                isRestoringListSpot = true
            }
        }
    }
    /// How many cards the gallery shows across, which follows its width and the text size.
    var galleryColumns = PartSize.galleryColumns
    var galleryGrid: ListGrid { ListGrid(columns: galleryColumns) }
    /// How the list shown lays out its items.
    var grid: ListGrid { display == .gallery ? galleryGrid : .list }
    var selection = ListSelection() {
        didSet {
            selectedByMouse = isClicking
            waitingForList?.cancel()
        }
    }
    /// What a key asked of the whole list while only its first rows are listed, until it does it or the selection
    /// changes.
    @ObservationIgnored private var waitingForList: Task<Void, Never>?
    /// Whether the selection last changed under the mouse, so the list waits out a double-click before it moves the row.
    @ObservationIgnored private(set) var selectedByMouse = false
    @ObservationIgnored private var isClicking = false
    /// Whether the filter row shows because the filter button was pressed, which a place left and entered again starts
    /// without.
    var filtersShown = false
    /// How the lists lay out their rows.
    private(set) var layout: ListLayout
    @ObservationIgnored var viewport = ListViewport()
    /// How much of the list's foot the selection bar covers, which the list follows to keep the selected row clear of it.
    private(set) var selectionBarCover: CGFloat = 0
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
    /// The row a key moved the selection to, which the list brings into view.
    private(set) var rowToReveal: RowToReveal?

    /// The item shown in place of the list, followed so the page can say when it is gone.
    private(set) var watcher: ItemWatcher?
    /// Where the title of an item just added takes the keyboard as its page first shows.
    ///
    /// It is where the caret was in the new item's title when it was added, and it goes once another item or place
    /// shows.
    var titleCaretAfterAdd: (itemID: String, range: Range<Int>)?

    // Home.
    /// The newest items of the Library, for Home's cards.
    private(set) var homeLibrary: (any ItemListing)?
    /// The newest items of the Feed, for Home's list.
    private(set) var homeFeed: (any ItemListing)?
    /// The newest items of All Items, which leaves parts out as its page does, for Home's list.
    private(set) var homeAllItems: (any ItemListing)?
    /// The collection the page shows, read for its name.
    private(set) var placeItem: (any ItemListing)?
    /// The collections nested in the collection the page shows, made once for the page and again only when its sort
    /// changes, so the page's header can come and go without reading them again.
    private(set) var nestedCollections: NestedCollections?
    /// How many days the Bin keeps an item, 0 when nothing expires, or `nil` before the setting is read or when it
    /// cannot be.
    private(set) var binRetentionDays: Int?
    /// The dates the Marfa gives the items of the Bin's list, which the page forgets as it leaves the Bin.
    let binDates = BinDates()

    /// What the page reads the time from, which a test replaces.
    @ObservationIgnored var now: () -> Date = Date.init

    @ObservationIgnored private var narrowings: [Place: ListNarrowing] = [:]
    @ObservationIgnored var viewQueries: [String: SavedViewQuery] = [:]
    @ObservationIgnored private var syncedPlace: Place?

    /// - Parameters:
    ///   - marfa: What the Marfa's windows share, which the page reads its listings and counts from.
    ///   - window: What the page needs from the window it is in.
    init(marfa: MarfaModel, window: Window = Window()) {
        self.marfa = marfa
        self.window = window
        defaults = marfa.defaults
        display =
            marfa.defaults.string(forKey: Self.displayKey(marfa.instanceID)).flatMap(ListDisplay.init(rawValue:))
            ?? .list
        layout = ListLayout.read(marfa.instanceID, from: marfa.defaults)
    }

    static func displayKey(_ instanceID: String) -> String { "shell.display.\(instanceID)" }

    private var services: BrowserServices { marfa.services }
    private var backend: any ShellBackend { marfa.backend }
    private var navigation: NavigationHub { marfa.services.navigation }
    var place: Place { marfa.services.navigation.place }
    var placeIsHidden: Bool { window.placeIsHidden() }

    // MARK: Keeping the page in step with navigation

    /// Brings the listings and the open item in step with where the navigation is, and says what changed.
    ///
    /// It does the same work however often it is called.
    func sync() -> Changes {
        var changes = Changes()
        let place = navigation.place
        if place != syncedPlace {
            syncedPlace = place
            changes.placeMoved = true
            selection.clear()
            filtersShown = false
            lastPrefetch = nil
            typedPrefix.reset()
            isRestoringListSpot = true
            holdsPlace = false
            placeMoves += 1
            narrowing = narrowings[place] ?? ListNarrowing()
            binDates.forget()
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
            changes.itemChanged = true
            changes.itemClosed = openID == nil && watcher != nil
            watcher = openID.map { id in
                ItemWatcher(itemID: id, source: services.listings) { [weak self] in self?.binRow(of: id) }
            }
        }
        return changes
    }

    /// Notes that a day starts at `index`, so the gallery starts a line there.
    func foundDayStart(_ index: Int) {
        dayStarts[index] = listing?.id(at: index)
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
            dayStarts = [:]
            return
        }
        let readsBin = place == .bin
        if listing?.query != query || listingReadsBin != readsBin { dayStarts = [:] }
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

    /// What the type tabs read their counts again for: the query, how many items the Marfa holds once that is known,
    /// and, where the place leaves parts out, how often the copy's edges changed.
    // periphery:ignore - Equality compares each field, which tells the page when to read again.
    struct TypeCountKey: Equatable {
        let query: ItemQuery?
        let items: Int?
        let edges: Int
    }

    var typeCountKey: TypeCountKey {
        let namesEdges = PlaceQuery.namesEdges(place, narrowing: narrowing)
        return TypeCountKey(
            query: typeCountQuery, items: marfa.overview.total, edges: namesEdges ? marfa.edgeChanges : 0)
    }

    /// Reads the type counts each time ``typeCountKey`` changes, until the task ends, after a short wait so a run of
    /// changes asks once.
    ///
    /// - Parameter pause: Waits for the time it is given, which a test holds to decide when a wait ends.
    func keepTypeCounts(
        pause: @escaping @MainActor (Duration) async -> Void = { try? await Task.sleep(for: $0) }
    ) async {
        var reading: Task<Void, Never>?
        var last: TypeCountKey?
        defer { reading?.cancel() }
        for await key in Observations({ @MainActor [self] in typeCountKey }) {
            // The key reads the whole narrowing, so it also fires for a change that leaves it equal.
            guard key != last else { continue }
            last = key
            reading?.cancel()
            reading = Task { [self] in
                await pause(.milliseconds(250))
                guard !Task.isCancelled else { return }
                await readTypeCounts()
            }
        }
    }

    /// Reads the list's own type counts, where the tabs do not count every item.
    func readTypeCounts() async {
        guard let query = typeCountQuery, tabCounts !== marfa.typeCounts else { return }
        await typeCounts.load(query, from: marfa.backend)
    }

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
        if !view.orderApplied { window.tell(Words.viewOrderNotApplied.string) }
    }

    private func loadView(_ id: String) {
        Task {
            guard let query = await backend.query(forView: id) else {
                window.tellProblem(Words.viewMissing.string)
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
            homeAllItems = nil
            return
        }
        LaunchSignposts.homeAsked()
        if homeLibrary == nil, let query = PlaceQuery.query(for: .library, narrowing: ListNarrowing()) {
            homeLibrary = services.listings.listing(for: query)
        }
        if homeFeed == nil, let query = PlaceQuery.query(for: .feed, narrowing: ListNarrowing()) {
            homeFeed = services.listings.listing(for: query)
        }
        if homeAllItems == nil, let query = PlaceQuery.query(for: .allItems, narrowing: ListNarrowing()) {
            homeAllItems = services.listings.listing(for: query)
        }
    }

    /// How many favourites Home shows, which is as many as it has up to ``PartSize/homeFavourites``.
    var homeFavouriteCount: Int { min(marfa.favourites?.count ?? 0, PartSize.homeFavourites) }

    // MARK: Layout

    /// Keeps how the Marfa's lists are laid out.
    func setLayout(_ layout: ListLayout) {
        guard layout != self.layout else { return }
        self.layout = layout
        layout.write(marfa.instanceID, to: defaults)
    }

    // MARK: Narrowing

    /// Narrows the list, and selects nothing once it lists other items: a selected item may no longer be among them.
    func setNarrowing(_ narrowing: ListNarrowing) {
        guard narrowing != self.narrowing else { return }
        let listed = listing?.query.filters
        self.narrowing = narrowing
        narrowings[navigation.place] = narrowing
        lastPrefetch = nil
        updateListing()
        if listing?.query.filters != listed { selection.clear() }
    }

    // MARK: Rows on screen

    /// The selection bar covers `height` of the list's foot, or nothing when it does not show.
    func selectionBarCovers(_ height: CGFloat) {
        viewport.cover(foot: height)
        selectionBarCover = height
    }

    /// The list's scroll view shows these rows, and reads ahead of them.
    func rowsOnScreen(_ rows: Set<Int>) {
        guard rows != viewport.visible else { return }
        viewport.show(rows)
        keepListSpot()
        guard let listing, let window = viewport.window(count: listing.count), window != lastPrefetch else { return }
        lastPrefetch = window
        listing.prefetch(window)
        readBinDates()
    }

    // periphery:ignore - Equality compares each field, which tells the loop when to ask for the screen again.
    struct ListingReads: Equatable {
        var listing: ObjectIdentifier
        var count: Int
        var completeness: Completeness
        var isLoading: Bool
        var isFollowing: Bool
    }

    /// What says to ask for the screen again: a new listing, a new count or completeness, the end of a read, or a Marfa
    /// lost or reached again.
    var listingReads: ListingReads? {
        listing.map {
            ListingReads(
                listing: ObjectIdentifier($0), count: $0.count, completeness: $0.completeness, isLoading: $0.isLoading,
                isFollowing: $0.connection == .following)
        }
    }

    /// Asks again for the rows on screen each time ``listingReads`` changes, until the task ends.
    ///
    /// A read can let go of rows the screen still shows, and the screen asks only when its rows change, so a list
    /// standing still would stay blank. Asking for rows the listing holds reads nothing, so nothing changes at rest.
    func keepScreenRead() async {
        var last: ListingReads?
        for await reads in Observations({ @MainActor [self] in listingReads }) {
            guard reads != last else { continue }
            last = reads
            guard let reads, !reads.isLoading else { continue }
            askForScreen()
        }
    }

    /// Asks the listing for the rows on screen and its margin, whether or not it was asked for them before.
    func askForScreen() {
        guard let listing else { return }
        if let binListing { binDates.keep(in: binListing) }
        guard let window = viewport.window(count: listing.count) else { return }
        lastPrefetch = window
        listing.prefetch(window)
        readBinDates()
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
        isClicking = waitsForDrag
        defer { isClicking = false }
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
        isClicking = true
        defer { isClicking = false }
        selection.select(only: id, at: index)
    }

    /// Has the list bring the row at `index` into view.
    func reveal(_ index: Int) {
        rowToReveal = RowToReveal(index: index, count: (rowToReveal?.count ?? 0) + 1)
    }

    /// Selects every item of the list, once they are all listed.
    func selectAll() {
        guard let listing, !waitsForWholeList({ $0.selectAll() }), !saysWholeListIsUnread() else { return }
        selection.selectAll(count: listing.count, idAt: listing.id(at:))
    }

    /// Has `act` run once the whole list is listed, when it lists only its first rows so far, and returns whether it
    /// waits.
    func waitsForWholeList(_ act: @escaping @MainActor (PageModel) -> Void) -> Bool {
        waitingForList?.cancel()
        guard let listing, listing.isListingMore else { return false }
        waitingForList = Task { [weak self] in
            for await isListingMore in Observations({ @MainActor in listing.isListingMore }) where !isListingMore {
                break
            }
            guard !Task.isCancelled, let self, self.listing === listing else { return }
            act(self)
        }
        return true
    }

    /// Whether the list still lists only its first rows because the read of the rest failed, which it tells the person,
    /// so an action on the whole list never takes those rows for it.
    func saysWholeListIsUnread() -> Bool {
        guard let listing, listing.completeness == .partial, listing.error != nil else { return false }
        window.tellProblem(Words.couldNotReadList.string)
        return true
    }

    // MARK: The Bin

    /// The Bin's listing while the window shows the Bin read from the Marfa, else `nil`.
    var binListing: (any ItemListing)? {
        place == .bin && listingReadsBin ? listing : nil
    }

    /// The row the Bin's list shows for `id`, for an item the copy does not hold, or `nil` where it shows none.
    func binRow(of id: String) -> ItemRow? {
        binListing?.readRow(of: id)
    }

    /// Reads how long the Bin keeps an item, for its rule and its Expires column.
    ///
    /// Every date follows the setting, so a change of it forgets them.
    func readBinRetention() async {
        let days = await backend.binRetentionDays()
        guard !Task.isCancelled else { return }
        if days != binRetentionDays {
            binRetentionDays = days
            binDates.forget()
        }
        askForScreen()
    }

    /// Reads the dates of the rows on screen and those around them, where the Bin's Expires column shows.
    private func readBinDates() {
        guard display == .list, BinExpiry.shows(binRetentionDays), let binListing,
            let window = viewport.window(count: binListing.count)
        else { return }
        binDates.read(window, of: binListing, from: backend)
    }
}

extension PageModel {
    /// The ID of the collection the page shows, or `nil` on any other page.
    var collectionID: String? {
        if case .collection(let id) = place { id } else { nil }
    }

    /// The ID of the saved view the page shows, or `nil` on any other page.
    var viewID: String? {
        if case .view(let id) = place { id } else { nil }
    }

    /// The query the list shows now, with the filters and the sort the person chose.
    var shownQuery: ItemQuery? {
        PlaceQuery.query(for: place, narrowing: narrowing, view: viewID.flatMap { viewQueries[$0]?.query })
    }

    /// The name of the collection the page shows, or an empty string while it is read.
    var collectionName: String {
        placeItem?.row(at: 0).map(RowText.name) ?? ""
    }

    /// Whether the list can be saved as a view: a list of items, never the Bin.
    var canSaveAsView: Bool { place != .bin && shownQuery != nil }
}

/// A row a key moved the selection to, counted so a second move to the same row is brought into view too.
struct RowToReveal: Equatable {
    var index: Int
    var count: Int

    /// Where the list scrolls to: the very top, header and all, for the first row, and the row just into view else.
    var target: ListScrollTarget { ListScrollTarget(index: index, atTop: index == 0) }
}
