import BrowserCore
import Foundation
import Marfa
import Observation

/// The names of the sources that write items, read from the Marfa that holds them.
///
/// A working copy holds no source names. Until the Marfa has answered, or when it cannot be reached, a source is shown
/// by its code, which is what Marfa itself falls back to. A read that failed is made again by ``reload()`` when the
/// copy's connection becomes reachable.
@MainActor
@Observable
public final class SourceNames {
    public typealias Load = @Sendable () async throws -> [ItemSource]

    /// Source code to the name to show.
    public private(set) var names: [String: String] = [:]

    private let load: Load?
    @ObservationIgnored private var asked = false
    @ObservationIgnored private(set) var failed = false

    public init(load: Load?) {
        self.load = load
    }

    /// The name of the source `code`, or the code when no name is known.
    public func name(of code: String) -> String { names[code] ?? code }

    /// Reads the names once.
    ///
    /// A failed read is not repeated until ``reload()``.
    func loadOnce() {
        guard !asked, let load else { return }
        asked = true
        Task { [weak self] in
            guard let sources = try? await load() else {
                self?.failed = true
                return
            }
            self?.failed = false
            self?.names = Dictionary(sources.map { ($0.code, $0.name) }, uniquingKeysWith: { first, _ in first })
        }
    }

    /// Reads the names again when the last read failed, for when the Marfa has become reachable.
    ///
    /// A read that answered, or is still under way, is not repeated.
    func reload() {
        guard failed else { return }
        failed = false
        asked = false
        loadOnce()
    }
}

/// What a list row needs beyond the item itself: its name and preview as Marfa gives them, whether it has a thumbnail
/// and how many children it has.
///
/// The copy answers these asynchronously and cheaply, for the rows a view asks for and no others. A row is drawn at
/// once from the item, and this fills in what the copy adds, so a list never waits for it.
@MainActor
@Observable
final class RowDetails {
    /// What decides whether an item has changed since its details were read.
    // periphery:ignore - Hashable compares each field, which tells a changed item from the one read.
    struct Stamp: Hashable {
        var version: Int64
        var updatedAt: String
        var title: String?
        var bodySize: Int
        var type: String
        var state: ItemState

        init(_ item: Item) {
            version = item.version
            updatedAt = item.updatedAt
            title = item.title
            bodySize = item.body?.utf8.count ?? 0
            type = item.type
            state = item.state
        }
    }

    struct Detail {
        var stamp: Stamp
        var epoch: Int
        var name: String?
        var hasThumbnail: Bool
        var childCount: Int?
        var preview: String?
    }

    static let batch = 100
    static let collectionType = "core.collection"
    static let held = 2_000

    let copy: WorkingCopy
    let sources: SourceNames

    private var details: [String: Detail] = [:]
    private var epoch = 0
    @ObservationIgnored private var pending: [String: Item] = [:]
    @ObservationIgnored private var working = false
    @ObservationIgnored private var types: [String: ItemType?] = [:]
    @ObservationIgnored private var catalogRead: Set<ItemType>?
    /// How many items have had their details read, for a test to see that a row is not read again for nothing.
    @ObservationIgnored private(set) var itemsRead = 0

    @ObservationIgnored private var follow: Task<Void, Never>?
    // A failing read of the names is made again only when the copy becomes reachable, not on every update.
    @ObservationIgnored private var wasReachable = false

    init(copy: WorkingCopy, sources: SourceNames) {
        self.copy = copy
        self.sources = sources
        let updates = copy.updates()
        follow = Task { [weak self] in
            for await update in updates {
                guard let details = self else { return }
                details.heard(update)
            }
        }
    }

    isolated deinit {
        follow?.cancel()
    }

    private func heard(_ update: CopyUpdate) {
        let reachable = MarfaAccount.reach(update.connection) == .reachable
        if reachable && !wasReachable { sources.reload() }
        wasReachable = reachable
        switch update.reread {
        case .everything:
            Task { await self.checkCatalog() }
        case .parts(let parts):
            if parts.catalog { catalogChanged() }
            if !parts.rows.edges.isEmpty || !parts.rows.removedEdges.isEmpty { edgesChanged() }
        }
    }

    /// The row to draw for `item`, and a read of what the copy adds when it has not been read for this item as it is.
    func row(for item: Item) -> ItemRow {
        sources.loadOnce()
        let stamp = Stamp(item)
        let detail = details[item.id]
        if detail?.stamp != stamp || detail?.epoch != epoch { want(item) }
        let current = detail?.stamp == stamp ? detail : nil
        let created = item.createdDate ?? .distantPast
        return ItemRow(
            id: item.id, title: current?.name ?? item.title, type: item.type, tier: item.tier, state: item.state,
            sourceName: sources.name(of: item.source), created: created, updated: item.updatedDate ?? created,
            occurred: item.occurredDate ?? created, hasThumbnail: detail?.hasThumbnail ?? false,
            childCount: detail?.childCount, tags: item.tags, preview: current?.preview,
            lastActivity: ItemDate.parse(item.lastActivityAt)?.date)
    }

    /// Finds out whether an update that asks to read everything changed the catalog.
    ///
    /// A name or a thumbnail read under the old catalog would be wrong. The catalog is compared with the one the details
    /// were read under, so a write that touched no type leaves every row as it is.
    private func checkCatalog() async {
        guard let found = try? await copy.catalog.itemTypes() else { return }
        let now = Set(found)
        if let before = catalogRead, before != now { catalogChanged() }
        catalogRead = now
    }

    /// Some edge changed, so each child count is read again the next time its row is asked for.
    func edgesChanged() {
        epoch += 1
    }

    /// A type changed, so names and thumbnails are read again.
    func catalogChanged() {
        catalogRead = nil
        types = [:]
        details = [:]
        epoch += 1
    }

    private func want(_ item: Item) {
        pending[item.id] = item
        guard !working else { return }
        working = true
        Task { await self.work() }
    }

    private func work() async {
        defer { working = false }
        while !pending.isEmpty {
            let items = Array(pending.values.prefix(Self.batch))
            for item in items { pending[item.id] = nil }
            await read(items)
        }
    }

    private func read(_ items: [Item]) async {
        let asked = epoch
        let names = try? await copy.items.displays(of: items)
        let counts = try? await copy.counts(
            of: items.filter { $0.type != Self.collectionType }.map(\.id), .backref(edgeType: "parent-of"))
        // A collection holds its items through links to it, not as children.
        let members = try? await copy.counts(
            of: items.filter { $0.type == Self.collectionType }.map(\.id), .edge(edgeType: "in-collection"))
        let totals = Dictionary(
            ((counts ?? []) + (members ?? [])).map { ($0.id, $0.total) }, uniquingKeysWith: { first, _ in first })
        var read: [String: Detail] = [:]
        for (index, item) in items.enumerated() {
            let thumbnails = await thumbnailFields(of: item.type)
            let hasThumbnail = thumbnails.contains { field in
                guard let value = item.properties[field] else { return false }
                return value != .null
            }
            read[item.id] = Detail(
                stamp: Stamp(item), epoch: asked, name: names?[index].name ?? item.title, hasThumbnail: hasThumbnail,
                childCount: totals[item.id], preview: names?[index].preview)
        }
        itemsRead += items.count
        if details.count + read.count > Self.held { details = [:] }
        for (id, detail) in read where pending[id] == nil { details[id] = detail }
    }

    private func thumbnailFields(of type: String) async -> [String] {
        if let known = types[type] { return known?.fields.filter { $0.type == "thumbnail" }.map(\.name) ?? [] }
        let found = try? await copy.catalog.itemType(type)
        types[type] = .some(found)
        return found?.fields.filter { $0.type == "thumbnail" }.map(\.name) ?? []
    }
}
