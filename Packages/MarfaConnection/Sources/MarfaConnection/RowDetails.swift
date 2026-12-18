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

/// What a list row needs beyond the item itself: its name and preview as Marfa gives them, whether it has a thumbnail,
/// how many children it has and what its card shows.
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
        var card: CardContent
        /// Whether `card.text` was read from the item as `stamp` describes it, rather than kept from an earlier read.
        var textIsCurrent: Bool
    }

    static let batch = 100
    static let collectionType = "core.collection"

    let copy: WorkingCopy
    let sources: SourceNames
    /// The most items whose details are kept; past it, those asked for least recently go first.
    let held: Int

    private var details: [String: Detail] = [:]
    private var epoch = 0
    @ObservationIgnored private var pending: [String: (item: Item, text: Bool)] = [:]
    @ObservationIgnored private var working = false
    /// Items whose card text is being cleaned, so a row drawn meanwhile does not ask for it again.
    @ObservationIgnored private var cleaning: Set<String> = []
    /// When each item's row was last asked for, counted in asks.
    @ObservationIgnored private var asked: [String: Int] = [:]
    @ObservationIgnored private var asks = 0
    @ObservationIgnored private var types: [String: ItemType?] = [:]
    @ObservationIgnored private var catalogRead: Set<ItemType>?
    /// How many items have had their details read, for a test to see that a row is not read again for nothing.
    @ObservationIgnored private(set) var itemsRead = 0

    @ObservationIgnored private var follow: Task<Void, Never>?
    // A failing read of the names is made again only when the copy becomes reachable, not on every update.
    @ObservationIgnored private var wasReachable = false

    init(copy: WorkingCopy, sources: SourceNames, held: Int = 2_000) {
        self.copy = copy
        self.sources = sources
        self.held = held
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
    ///
    /// A row that is never drawn as a card, such as a hit in the palette, passes `card: false`, and its card's text is
    /// not cleaned for it.
    func row(for item: Item, card wantsCard: Bool = true) -> ItemRow {
        sources.loadOnce()
        let stamp = Stamp(item)
        let detail = details[item.id]
        asks += 1
        asked[item.id] = asks
        let stale = detail?.stamp != stamp || detail?.epoch != epoch
        let needsText = wantsCard && detail?.textIsCurrent != true && !cleaning.contains(item.id)
        if stale || needsText { want(item, text: wantsCard) }
        let current = detail?.stamp == stamp ? detail : nil
        let created = item.createdDate ?? .distantPast
        return ItemRow(
            id: item.id, title: current?.name ?? item.title, type: item.type, tier: item.tier, state: item.state,
            sourceName: sources.name(of: item.source), created: created, updated: item.updatedDate ?? created,
            occurred: item.occurredDate ?? created, hasThumbnail: detail?.hasThumbnail ?? false,
            childCount: detail?.childCount, tags: item.tags, preview: current?.preview, card: detail?.card,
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
    ///
    /// Each row keeps what it shows until its new details land, so a card does not go blank in between.
    func catalogChanged() {
        catalogRead = nil
        types = [:]
        epoch += 1
    }

    private func want(_ item: Item, text: Bool) {
        pending[item.id] = (item, text || pending[item.id]?.text == true)
        guard !working else { return }
        working = true
        Task { await self.work() }
    }

    private func work() async {
        defer { working = false }
        while !pending.isEmpty {
            let wanted = Array(pending.values.prefix(Self.batch))
            for entry in wanted { pending[entry.item.id] = nil }
            await read(wanted)
        }
    }

    /// Reads a batch's details and keeps them, then cleans the text of the cards that need it and keeps that too, so a
    /// row's name, counts and picture do not wait for its card's text.
    private func read(_ wanted: [(item: Item, text: Bool)]) async {
        let items = wanted.map(\.item)
        let readEpoch = epoch
        let names = try? await copy.items.displays(of: items)
        let counts = try? await copy.counts(
            of: items.filter { $0.type != Self.collectionType }.map(\.id), .backref(edgeType: "parent-of"))
        // A collection holds its items through links to it, not as children.
        let members = try? await copy.counts(
            of: items.filter { $0.type == Self.collectionType }.map(\.id), .edge(edgeType: "in-collection"))
        let totals = Dictionary(
            ((counts ?? []) + (members ?? [])).map { ($0.id, $0.total) }, uniquingKeysWith: { first, _ in first })
        var itemTypes: [ItemType?] = []
        for item in items { itemTypes.append(await itemType(item.type)) }
        itemsRead += items.count

        var kept = details
        var toClean: [(id: String, stamp: Stamp, body: String)] = []
        for (index, entry) in wanted.enumerated() where pending[entry.item.id] == nil {
            let item = entry.item
            let stamp = Stamp(item)
            let thumbnails = itemTypes[index]?.fields.filter { $0.type == "thumbnail" }.map(\.name) ?? []
            let hasThumbnail = thumbnails.contains { field in
                guard let value = item.properties[field] else { return false }
                return value != .null
            }
            var card = Self.card(of: item, type: itemTypes[index])
            let before = kept[item.id]
            var textIsCurrent = true
            if let body = item.body, !body.isEmpty {
                if let before, before.textIsCurrent, before.stamp == stamp {
                    card.text = before.card.text
                } else {
                    // The text read for an earlier version stays on the card until this version's is cleaned.
                    card.text = before?.card.text
                    textIsCurrent = false
                    if entry.text {
                        toClean.append((item.id, stamp, body))
                        cleaning.insert(item.id)
                    }
                }
            }
            kept[item.id] = Detail(
                stamp: stamp, epoch: readEpoch, name: names?[index].name ?? item.title, hasThumbnail: hasThumbnail,
                childCount: totals[item.id], preview: names?[index].preview, card: card, textIsCurrent: textIsCurrent)
        }
        details = evicting(kept)

        guard !toClean.isEmpty else { return }
        let texts = await Self.texts(of: toClean.map(\.body))
        kept = details
        for (index, entry) in toClean.enumerated() {
            cleaning.remove(entry.id)
            guard kept[entry.id]?.stamp == entry.stamp else { continue }
            kept[entry.id]?.card.text = texts[index]
            kept[entry.id]?.textIsCurrent = true
        }
        details = kept
    }

    /// `kept` with the items asked for least recently taken out, once it holds more than ``held``.
    private func evicting(_ kept: [String: Detail]) -> [String: Detail] {
        guard kept.count > held else { return kept }
        var kept = kept
        let oldest = kept.keys.sorted { asked[$0, default: 0] < asked[$1, default: 0] }.prefix(kept.count - held)
        for id in oldest { kept[id] = nil }
        asked = asked.filter { kept[$0.key] != nil }
        return kept
    }

    private func itemType(_ id: String) async -> ItemType? {
        if let known = types[id] { return known }
        let found = try? await copy.catalog.itemType(id)
        types[id] = .some(found)
        return found
    }

    /// Each text cleaned for a card, away from the main actor, with one set of patterns for the batch.
    @concurrent nonisolated private static func texts(of bodies: [String]) async -> [[CardBlock]] {
        let patterns = CardText.Patterns()
        return bodies.map { CardText.blocks(of: $0, patterns: patterns) }
    }

    /// What an item's card shows, from the fields its type, `core.event` and `core.file` define, apart from its text,
    /// which is `[]` for an item with none and otherwise `nil` until it is cleaned.
    nonisolated static func card(of item: Item, type: ItemType?, calendar: Calendar = .current) -> CardContent {
        let properties = item.properties
        var status: CardStatus?
        if let type, let field = type.statusField, let word = properties[field]?.string,
            let group = type.statusGroup(of: word)
        {
            status = CardStatus(
                word: word, group: group, due: due(of: item, calendar: calendar),
                completed: item.date(forProperty: "completed_at", calendar: calendar))
        }
        return CardContent(
            text: item.body?.isEmpty == false ? nil : [], status: status, start: start(of: item, calendar: calendar),
            duration: properties["duration"]?.number, mimeType: properties["mime_type"]?.string)
    }

    /// When an event starts, where its `precision` is the day or finer.
    ///
    /// An event known only to the day starts on the day its `starts_at` falls on in its `timezone`, whatever zone this
    /// Mac keeps.
    nonisolated static func start(of item: Item, calendar: Calendar) -> CardStart? {
        let precision = item.properties["precision"]?.string
        guard precision == nil || precision == "day" || precision == "time",
            let dates = item.eventDates(calendar: calendar)
        else { return nil }
        guard precision == "day", dates.start.hasTime else {
            return CardStart(date: dates.start.date, hasTime: dates.start.hasTime)
        }
        guard let day = day(of: dates.start, in: item), let start = ItemDate.parse(day.text, calendar: calendar)
        else { return nil }
        return CardStart(date: start.date, hasTime: false)
    }

    /// When a task is due, as precisely as its `precision` says.
    ///
    /// A date known to the day, month or year is the day `due_at` falls on in the item's `timezone`, and the start of
    /// that day, month or year on this Mac.
    nonisolated static func due(of item: Item, calendar: Calendar) -> CardDue? {
        guard let value = item.date(forProperty: "due_at", calendar: calendar) else { return nil }
        let precision: CardDue.Precision =
            switch item.properties["precision"]?.string {
            case "year": .year
            case "month": .month
            case "day": .day
            default: value.hasTime ? .time : .day
            }
        if precision == .time { return CardDue(date: value.date, precision: .time) }
        guard let day = day(of: value, in: item) else { return nil }
        let first =
            switch precision {
            case .year: ItemDate.Day(year: day.year, month: 1, day: 1)
            case .month: ItemDate.Day(year: day.year, month: day.month, day: 1)
            case .day, .time: day
            }
        return ItemDate.parse(first.text, calendar: calendar).map { CardDue(date: $0.date, precision: precision) }
    }

    /// The day `value` names, or for an instant the day it falls on in the item's `timezone`, or in UTC where it names
    /// none, as the contract reads a date; `nil` for a zone this Mac does not know.
    private nonisolated static func day(of value: ItemDate, in item: Item) -> ItemDate.Day? {
        if let day = value.day { return day }
        var zoned = Calendar(identifier: .gregorian)
        if let name = item.properties["timezone"]?.string {
            guard let zone = TimeZone(identifier: name) else { return nil }
            zoned.timeZone = zone
        } else {
            zoned.timeZone = .gmt
        }
        let parts = zoned.dateComponents([.year, .month, .day], from: value.date)
        guard let year = parts.year, let month = parts.month, let day = parts.day else { return nil }
        return ItemDate.Day(year: year, month: month, day: day)
    }
}
