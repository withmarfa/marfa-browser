import BrowserCore
import Foundation
import Marfa
import Observation

/// What every window of the open Marfa shares: its catalog, the listing of every item and the counts by type, the
/// favourites, the changes it has not taken and its recent items.
///
/// The app makes one for each open copy of a Marfa and gives it to every browser window, item window and the panel
/// over another app, so each of them reads these once. A window never reads them again itself. ``start()`` begins the
/// reads that follow the copy, and ``stop()`` ends them when the copy closes.
@MainActor
@Observable
public final class MarfaModel {
    public let instanceID: String
    let services: BrowserServices
    let backend: any ShellBackend
    let defaults: UserDefaults

    /// The types, saved views and tags, kept current while the model runs.
    let catalog: MarfaCatalog
    /// Every item in the Marfa, attached items and comments included, kept to say how many there are, whether there are
    /// none, and how the copy is connected.
    let overview: any ItemListing
    /// The count of each type among all the Marfa's items, for the New menu and the type tabs where they count every
    /// item.
    let typeCounts = TypeCountModel()
    /// How many times the copy's edges have changed since the model started, which a list that leaves items out by an
    /// edge reads its type counts again for.
    private(set) var edgeChanges = 0
    /// The changes the Marfa has not taken, for the bar's status and its popover.
    let heldChanges: HeldChangeList
    /// The Marfa's property changes that could not be saved after their control went, from every window.
    let setAside: SetAsideChanges
    /// The items opened most recently, which the palette shows the first of and the Collections page reads all of.
    let recent: RecentItems
    let recentTypes: RecentTypes
    /// The items tagged as favourites, for Home.
    private(set) var favourites: (any ItemListing)?

    /// One listing per item a menu asked about, each selecting that item only when it is a favourite.
    @ObservationIgnored private var favouriteProbes: [String: any ItemListing] = [:]
    @ObservationIgnored private var probeOrder: [String] = []
    @ObservationIgnored private var running: [Task<Void, Never>] = []
    @ObservationIgnored private var hasStarted = false
    @ObservationIgnored private var hasStopped = false

    /// - Parameters:
    ///   - services: What the packages share, which the model reads its listings from.
    ///   - backend: The Marfa's catalog, counts, changes and writes.
    ///   - defaults: Where the model keeps its recent items and recent types, and each window its layout.
    public convenience init(services: BrowserServices, backend: any ShellBackend, defaults: UserDefaults) {
        self.init(services: services, backend: backend, defaults: defaults, gatherCatalogFor: .milliseconds(250))
    }

    /// - Parameters:
    ///   - gatherCatalogFor: How long a run of catalog changes is gathered before it is read.
    ///   - catalogPause: Waits for that long.
    init(
        services: BrowserServices, backend: any ShellBackend, defaults: UserDefaults, gatherCatalogFor: Duration,
        catalogPause: @escaping MarfaCatalog.Pause = { try? await Task.sleep(for: $0) }
    ) {
        self.services = services
        self.backend = backend
        self.defaults = defaults
        instanceID = backend.instanceID
        catalog = MarfaCatalog(backend: backend, gather: gatherCatalogFor, pause: catalogPause)
        heldChanges = HeldChangeList(reading: services.changes)
        setAside = SetAsideChanges(editing: backend, unsaved: services.unsavedText)
        recent = RecentItems(instanceID: backend.instanceID, defaults: defaults)
        recentTypes = RecentTypes(defaults: defaults, instanceID: backend.instanceID)
        overview = services.listings.listing(for: PlaceQuery.everyItem() ?? ItemQuery())
        favourites = PlaceQuery.query(for: .tag(ItemDetail.favouriteTag), narrowing: ListNarrowing()).map {
            services.listings.listing(for: $0)
        }
    }

    isolated deinit {
        for task in running { task.cancel() }
    }

    /// How the Marfa is reached now.
    var link: LinkState { LinkState(overview.connection) }

    /// Whether the Marfa holds no item at all, so the page offers a start instead of an empty list.
    var isEmptyMarfa: Bool {
        overview.count == 0 && overview.completeness == .complete && !overview.isLoading && overview.error == nil
    }

    /// Whether `listing` lacks items because the copy is still filling, and not only because its first read is under
    /// way or a read of it failed.
    func isFilling(_ listing: any ItemListing) -> Bool {
        listing.completeness == .partial && listing.error == nil
            && (!listing.isLoading || services.changes.catchUp != nil)
    }

    // MARK: Running

    /// Starts reading the catalog and following it, keeping the counts by type and keeping the held changes, once.
    public func start() {
        guard !hasStarted else { return }
        hasStarted = true
        let (catalog, overview, typeCounts, backend, heldChanges) = (
            catalog, overview, typeCounts, backend, heldChanges
        )
        running = [
            Task { await catalog.follow() },
            Task { await Self.reread(catalog, whenOnlineAgain: overview) },
            Task { await Self.keepTypeCounts(typeCounts, of: overview, from: backend) },
            Task { [weak self] in
                for await _ in backend.edgeChanges() { self?.edgeChanges += 1 }
            },
            Task { await heldChanges.run() },
        ]
    }

    /// Ends every read and drops the probes, so a Marfa that closed is never read again.
    ///
    /// It is safe to call twice.
    public func stop() {
        hasStopped = true
        for task in running { task.cancel() }
        running = []
        catalog.stop()
        favouriteProbes = [:]
        probeOrder = []
    }

    /// Reads the whole catalog again each time the link comes back online, since a copy that was away may have missed
    /// what changed.
    private static func reread(_ catalog: MarfaCatalog, whenOnlineAgain overview: any ItemListing) async {
        var last: LinkState?
        for await link in Observations({ @MainActor in LinkState(overview.connection) }) {
            defer { last = link }
            guard let last, last != .online, link == .online else { continue }
            await catalog.read()
        }
    }

    /// The query of every item with no narrowing, parts included, which the New menu and a type row that lists them count.
    static var unnarrowedCountQuery: ItemQuery? {
        guard var query = PlaceQuery.everyItem() else { return nil }
        query.sort = nil
        return query
    }

    /// Keeps `counts` read until the task ends, after a short wait so a run of changes asks once.
    ///
    /// It reads once at the start, not again for each item that arrives while the copy fills, and once more when the
    /// fill completes and whenever the complete copy changes in size.
    private static func keepTypeCounts(
        _ counts: TypeCountModel, of overview: any ItemListing, from backend: any ItemCounting
    ) async {
        guard let query = unnarrowedCountQuery else { return }
        var last: Int?
        for await key in Observations({ @MainActor in overview.completeness == .complete ? overview.count : -1 }) {
            guard key != last else { continue }
            let first = last == nil
            last = key
            guard first || key >= 0 else { continue }
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            await counts.load(query, from: backend)
        }
    }

    // MARK: Favourites

    /// Whether the item is a favourite, which a menu reads to offer Add to Favourites or Remove from Favourites.
    ///
    /// Favourites are the items tagged `favorite`. This asks about the one item, so it reads no part of the list of
    /// favourites and stays right while that list is still filling. Every window asks the same few listings. After
    /// ``stop()`` it makes and keeps no listing, and answers `false`.
    func isFavourite(_ id: String) -> Bool {
        guard !hasStopped else { return false }
        if let probe = favouriteProbes[id] { return probe.count > 0 }
        guard let query = PlaceQuery.favourite(id: id, tag: ItemDetail.favouriteTag) else { return false }
        let probe = services.listings.listing(for: query)
        favouriteProbes[id] = probe
        probeOrder.append(id)
        if probeOrder.count > Self.mostProbes {
            favouriteProbes[probeOrder.removeFirst()] = nil
        }
        return probe.count > 0
    }

    /// The most items a menu has asked about that are kept current at once.
    static let mostProbes = 20
}
