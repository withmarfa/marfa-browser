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
///
/// A card that shows more than its item, a table's first rows, a conversation's last messages, a collection's first
/// member or the cover an album lends, reads it after the item's details, in a queue of its own that reads the cards
/// asked for last first.
///
/// A change is read again only for the items an update names and what holds them, at once and then about once a second
/// while updates keep naming them, because an item's count may have to be asked of the Marfa. A count that fails leaves
/// the last one shown and is asked for again.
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
        /// Whether an edge at the item or the catalog changed since the details were read.
        var isStale: Bool
        var name: String?
        var hasThumbnail: Bool
        /// The last count the item was given.
        var childCount: Int?
        /// How many times in a row counting the item has failed since.
        var failedCounts: Int
        var preview: String?
        var card: CardContent
        /// Whether `card.text` was read from the item as `stamp` describes it, rather than kept from an earlier read.
        var textIsCurrent: Bool
        /// What the card reads beyond the item, if anything.
        var more: MoreToRead?
        /// The ``RowDetails/moreGeneration`` that `card.rows`, `member` or `card.cover` was read in, or `nil` until it
        /// is read for the item as it is.
        var moreRead: Int?
        /// A collection's first member, as last read.
        var member: Item?
        /// Whether a collection's first member has been read at least once, so `member` being `nil` means it has none.
        var memberRead: Bool
        /// The items the links that decided `card.cover` lead to, so a change to any of them reads it again.
        var coverFrom: Set<String> = []
    }

    /// What a card reads beyond its item.
    enum MoreToRead {
        /// A table's first rows.
        case table
        /// A conversation's last messages.
        case messages
        /// A collection's first member.
        case member
        /// The cover an album lends an item of media with no picture of its own.
        case cover
    }

    static let batch = 100
    /// The least time between two reads of an item that updates keep naming.
    static let restLength = Duration.seconds(1)
    /// The most items named within a ``restLength`` whose links are read to find what holds each.
    static let mostLookedUp = 100
    nonisolated static let collectionType = "core.collection"
    /// What borrows a cover, and what lends one: only an album, never a playlist, a series or a channel.
    nonisolated static let mediaType = "core.media"
    nonisolated static let albumType = "core.media.album"
    /// The most cards whose rows, member or cover are read together.
    static let moreBatch = 12
    /// The most cards waiting for their rows, member or cover; past it, those asked for longest ago wait to be asked
    /// again.
    static let moreWaiting = 48
    /// How many rows a table's card reads, and of how many columns: more than a card shows.
    static let tableRows = 12
    static let tableColumns = 8
    /// How many messages a conversation's card reads, from the newest.
    static let messageCount = 6
    /// How many links to a collection are read at a time to find when its newest member was made.
    static let memberLinks = 50
    /// How many of an item's links to collections are read at a time to find the album that lends it a cover.
    static let coverLinks = 50

    let copy: WorkingCopy
    let sources: SourceNames
    /// The most items whose details are kept; past it, those asked for least recently go first.
    let held: Int

    private var details: [String: Detail] = [:]
    @ObservationIgnored private var pending: [String: (item: Item, text: Bool)] = [:]
    /// The reads under way: each item's stamp, whether what is read is already stale and whether its text is cleaned
    /// with it.
    @ObservationIgnored private var reading: [String: (stamp: Stamp, isStale: Bool, text: Bool)] = [:]
    @ObservationIgnored private var working = false
    /// Items whose card text is being cleaned, so a row drawn meanwhile does not ask for it again.
    @ObservationIgnored private var cleaning: Set<String> = []
    /// When each item's row was last asked for, counted in asks.
    @ObservationIgnored private var asked: [String: Int] = [:]
    @ObservationIgnored private var asks = 0
    @ObservationIgnored private var types: [String: ItemType?] = [:]
    @ObservationIgnored private var lineages: [String: [String]] = [:]
    /// Moves on when every card's rows, member and cover must be read again, as when the copy reads everything again.
    private var moreGeneration = 0
    /// The items heard of less than a ``restLength`` ago, and how each has changed since.
    @ObservationIgnored private var resting: [String: Change] = [:]
    @ObservationIgnored private var recount: Task<Void, Never>?
    /// Waits before a read that is not made at once.
    @ObservationIgnored private let rest: @MainActor @Sendable (Duration) async -> Void
    /// Counts what each item's edges lead to, which the copy may ask of the Marfa.
    @ObservationIgnored private let counts: @Sendable ([String], Counted) async throws -> [ItemCount]
    @ObservationIgnored private var moreWanted: [String: (more: MoreToRead, asked: Int)] = [:]
    @ObservationIgnored private var readingMore: Set<String> = []
    /// The items that changed, and the cards whose items were read as changed, while the batch in `readingMore` was
    /// read; a card whose read used one of them is read once more.
    @ObservationIgnored private var changedWhileReadingMore: Set<String> = []
    @ObservationIgnored private var workingMore = false
    @ObservationIgnored private var catalogRead: Set<ItemType>?
    /// How many items have had their details read, for a test to see that a row is not read again for nothing.
    @ObservationIgnored private(set) var itemsRead = 0
    /// Waited on after a batch of rows, members and covers is read and before it is kept, so a test can change the
    /// copy in between.
    @ObservationIgnored var beforeKeepingMore: (@MainActor () async -> Void)?

    @ObservationIgnored private var follow: Task<Void, Never>?
    // A failing read of the names is made again only when the copy becomes reachable, not on every update.
    @ObservationIgnored private var wasReachable = false

    /// - Parameters:
    ///   - updates: What the details follow in place of the copy's own updates, for a test that changes the copy with
    ///     no update of its own.
    ///   - rest: Waits before a read that is not made at once, for a test to end the wait itself.
    ///   - counts: What counts the items' edges in place of the copy, for a test of what is asked.
    init(
        copy: WorkingCopy, sources: SourceNames, held: Int = 2_000,
        updates: (any AsyncSequence<CopyUpdate, Never> & Sendable)? = nil,
        rest: @escaping @MainActor @Sendable (Duration) async -> Void = { try? await Task.sleep(for: $0) },
        counts: (@Sendable ([String], Counted) async throws -> [ItemCount])? = nil
    ) {
        self.copy = copy
        self.sources = sources
        self.held = held
        self.rest = rest
        self.counts = counts ?? { try await copy.counts(of: $0, $1) }
        let updates = updates ?? copy.updates()
        follow = Task { [weak self] in
            for await update in updates {
                guard let details = self else { return }
                details.heard(update)
            }
        }
    }

    isolated deinit {
        follow?.cancel()
        recount?.cancel()
    }

    private func heard(_ update: CopyUpdate) {
        let reachable = MarfaAccount.reach(update.connection) == .reachable
        if reachable && !wasReachable {
            sources.reload()
            countFailedAgain()
        }
        wasReachable = reachable
        switch update.reread {
        case .everything:
            moreGeneration += 1
            Task { await self.checkCatalog() }
            countAgain()
        case .parts(let parts):
            if parts.catalog { catalogChanged() }
            let rows = parts.rows
            // An update names the items at both ends of an edge that changed.
            let linked = !rows.edges.isEmpty || !rows.removedEdges.isEmpty
            heard(
                linked ? [.item, .links] : .item,
                at: Set(rows.items + rows.removedItems + rows.tables.map(\.itemId)))
        }
    }

    /// Reads the details held now again once updates that name nothing, or too much to look up, have stopped for a
    /// while.
    ///
    /// Edges may be among the changes they do not name, and a copy sends one after another while it fills.
    private func countAgain() {
        recount?.cancel()
        let held = Set(details.keys).union(reading.keys)
        recount = Task { [weak self, rest] in
            await rest(Self.restLength)
            if !Task.isCancelled { self?.readAgain(held, for: .links) }
        }
    }

    /// How an item changed.
    private struct Change: OptionSet, Hashable {
        let rawValue: Int
        /// The item itself, which what holds it may count no longer, or count again.
        static let item = Change(rawValue: 1)
        /// What its links lead to, which it counts.
        static let links = Change(rawValue: 2)
    }

    /// Reads again what `change` changed at `ids`: now for an item that is not resting, which starts its rest, and as
    /// its rest ends for one that is.
    private func heard(_ change: Change, at ids: Set<String>) {
        let rested = ids.filter { resting[$0] == nil }
        for id in ids.subtracting(rested) { resting[id]?.formUnion(change) }
        guard !rested.isEmpty else { return }
        for id in rested { resting[id] = [] }
        readAgain(rested, for: change)
        Task { [weak self, rest, rested] in
            await rest(Self.restLength)
            self?.endRest(of: rested)
        }
    }

    private func endRest(of ids: Set<String>) {
        var again: [Change: Set<String>] = [:]
        for id in ids {
            if let change = resting.removeValue(forKey: id), !change.isEmpty { again[change, default: []].insert(id) }
        }
        for (change, ids) in again { heard(change, at: ids) }
    }

    /// Reads again each card that shows more of one of `ids`: its rows, its first member or the cover it is lent; the
    /// details of `ids` where their links changed; and those of what holds `ids` where the items themselves did.
    private func readAgain(_ ids: Set<String>, for change: Change) {
        if change.contains(.links) { markStale(ids) }
        if change.contains(.item) { holdersChanged(of: ids) }
        if !readingMore.isEmpty { changedWhileReadingMore.formUnion(ids) }
        let showing = details.filter { id, detail in
            detail.moreRead != nil
                && (ids.contains(id) || detail.member.map { ids.contains($0.id) } == true
                    || !detail.coverFrom.isDisjoint(with: ids))
        }
        for id in showing.keys { details[id]?.moreRead = nil }
    }

    /// Hears a change to the links of the items that hold `ids`, among those with details.
    ///
    /// An item sent to the Bin, archived or brought back keeps its links, so an update names it and not what holds it.
    private func holdersChanged(of ids: Set<String>) {
        guard !details.isEmpty || !reading.isEmpty else { return }
        guard resting.count <= Self.mostLookedUp else { return countAgain() }
        Task { [weak self, copy] in
            var holders: Set<String> = []
            do {
                for id in ids {
                    let parents = try await copy.edges.to(id, types: ["parent-of"]).edges
                    let collections = try await copy.edges.from(id, types: [MarfaShellBackend.inCollection]).edges
                    holders.formUnion(parents.map(\.fromId) + collections.map(\.toId))
                }
            } catch {
                self?.countAgain()
                return
            }
            guard let self else { return }
            heard(.links, at: holders.filter { self.details[$0] != nil || self.reading[$0] != nil })
        }
    }

    /// Counts again each item whose last count failed.
    private func countFailedAgain() {
        let failed = details.filter { $0.value.failedCounts > 0 }.keys
        for id in failed { details[id]?.failedCounts = 0 }
        markStale(failed)
    }

    /// Counts `ids` again after a wait that doubles with each count of them in a row that failed, from a second to about
    /// four minutes.
    ///
    /// While the Marfa cannot be reached they wait for ``countFailedAgain()`` instead.
    private func countAgain(_ ids: [String], afterFailing times: Int) {
        guard wasReachable else { return }
        Task { [weak self, rest] in
            await rest(.seconds(1 << min(times - 1, 8)))
            guard let self, wasReachable else { return }
            markStale(ids.filter { self.details[$0]?.failedCounts == times })
        }
    }

    /// Has the details of each of `ids` read again when its row is next asked for, and those a read under way brings.
    ///
    /// Each row keeps what it shows until its new details land, so a card does not go blank in between.
    private func markStale(_ ids: some Sequence<String>) {
        for id in ids {
            reading[id]?.isStale = true
            // A change to `details` draws every row again, so an item with none is left out.
            if details[id] != nil { details[id]?.isStale = true }
        }
    }

    /// The row to draw for `item`, and a read of what the copy adds when it has not been read for this item as it is.
    ///
    /// A row that is never drawn as a card, such as a hit in the palette, passes `card: false`, and its card's text is
    /// not cleaned for it. A collection's first member is drawn with `isMember` set, so its own member is never followed,
    /// whatever links the collections hold.
    func row(for item: Item, card wantsCard: Bool = true, isMember: Bool = false) -> ItemRow {
        sources.loadOnce()
        let stamp = Stamp(item)
        let detail = details[item.id]
        asks += 1
        asked[item.id] = asks
        let stale = detail?.stamp != stamp || detail?.isStale == true
        let needsText = wantsCard && detail?.textIsCurrent != true && !cleaning.contains(item.id)
        // A read already under way for this item as it is answers this ask too; asking again would throw it away.
        let inFlight = reading[item.id]
        let underWay =
            inFlight?.stamp == stamp && inFlight?.isStale == false && (inFlight?.text == true || !wantsCard)
        if (stale || needsText) && !underWay { want(item, text: wantsCard) }
        let current = detail?.stamp == stamp ? detail : nil
        if wantsCard, let current, let more = current.more, current.moreRead != moreGeneration,
            !readingMore.contains(item.id), moreWanted[item.id] == nil
        {
            wantMore(item.id, more)
        }
        var card = detail?.card
        if let detail, detail.more == .member, !isMember {
            card?.member =
                detail.member.map { .first(row(for: $0, isMember: true)) }
                ?? (detail.memberRead ? CardMember.none : .unread)
        }
        let created = item.createdDate ?? .distantPast
        return ItemRow(
            id: item.id, title: current?.name ?? item.title, type: item.type, tier: item.tier, state: item.state,
            sourceName: sources.name(of: item.source), created: created, updated: item.updatedDate ?? created,
            occurred: item.occurredDate ?? created, hasThumbnail: detail?.hasThumbnail ?? false,
            childCount: detail?.childCount, tags: item.tags, preview: current?.preview, card: card,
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

    /// A type changed, so names, thumbnails and what each card reads beyond its item are read again.
    func catalogChanged() {
        catalogRead = nil
        types = [:]
        lineages = [:]
        moreGeneration += 1
        markStale(Set(details.keys).union(reading.keys))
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
            for entry in wanted {
                pending[entry.item.id] = nil
                reading[entry.item.id] = (Stamp(entry.item), false, entry.text)
            }
            await read(wanted)
            for entry in wanted where reading[entry.item.id]?.stamp == Stamp(entry.item) {
                reading[entry.item.id] = nil
            }
        }
    }

    /// Reads a batch's details and keeps them, then cleans the text of the cards that need it and keeps that too, so a
    /// row's name, counts and picture do not wait for its card's text.
    private func read(_ wanted: [(item: Item, text: Bool)]) async {
        let items = wanted.map(\.item)
        var itemTypes: [ItemType?] = []
        var mores: [MoreToRead?] = []
        for item in items {
            itemTypes.append(await itemType(item.type))
            mores.append(Self.more(of: await lineage(of: item.type)))
        }
        let names = try? await copy.items.displays(of: items)
        // An item counts what its edges lead to, so a change to the item alone keeps its count.
        let toCount = zip(items, mores).filter { item, _ in
            guard let before = details[item.id] else { return true }
            return before.isStale || before.stamp.type != item.type
        }
        let counted = Self.counted(toCount.map(\.0.id), toCount.map(\.1))
        let children = try? await counts(counted.children, .backref(edgeType: "parent-of"))
        let members = try? await counts(counted.members, .edge(edgeType: MarfaShellBackend.inCollection))
        let totals = Dictionary(
            ((children ?? []) + (members ?? [])).map { ($0.id, $0.total) }, uniquingKeysWith: { first, _ in first })
        let failed = Set(toCount.map(\.0.id)).subtracting(totals.keys)
        itemsRead += items.count

        var kept = details
        var failures: [Int: [String]] = [:]
        var toClean: [(id: String, stamp: Stamp, body: String)] = []
        for (index, entry) in wanted.enumerated() where pending[entry.item.id] == nil {
            let item = entry.item
            let stamp = Stamp(item)
            let hasThumbnail = Self.hasThumbnail(item, type: itemTypes[index])
            var card = Self.card(of: item, type: itemTypes[index])
            let before = kept[item.id]
            // An item with a picture of its own borrows none.
            let more = mores[index] == .cover && hasThumbnail ? nil : mores[index]
            // The rows, member and cover read before stay on the card until they are read again.
            if more == .table || more == .messages { card.rows = before?.card.rows ?? .unread }
            if more == .cover { card.cover = before?.card.cover ?? .unread }
            let moreRead = before?.stamp == stamp && before?.more == more ? before?.moreRead : nil
            if readingMore.contains(item.id), before?.stamp != stamp { changedWhileReadingMore.insert(item.id) }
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
            let total = totals[item.id]
            let failedCounts = total == nil ? (before?.failedCounts ?? 0) + (failed.contains(item.id) ? 1 : 0) : 0
            if failed.contains(item.id) { failures[failedCounts, default: []].append(item.id) }
            kept[item.id] = Detail(
                stamp: stamp, isStale: reading[item.id]?.isStale == true, name: names?[index].name ?? item.title,
                hasThumbnail: hasThumbnail,
                childCount: total ?? (before?.stamp.type == stamp.type ? before?.childCount : nil),
                failedCounts: failedCounts, preview: names?[index].preview, card: card, textIsCurrent: textIsCurrent,
                more: more, moreRead: moreRead, member: more == .member ? before?.member : nil,
                memberRead: more == .member && before?.memberRead == true,
                coverFrom: more == .cover ? before?.coverFrom ?? [] : [])
        }
        details = evicting(kept)
        for (times, ids) in failures { countAgain(ids, afterFailing: times) }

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

    /// The type `id`, its parent, that type's parent, and so on.
    private func lineage(of id: String) async -> [String] {
        if let known = lineages[id] { return known }
        var lineage: [String] = []
        var next: String? = id
        while let current = next, !lineage.contains(current) {
            lineage.append(current)
            next = await itemType(current)?.parent
        }
        lineages[id] = lineage
        return lineage
    }

    /// The items whose children are counted, and the collections whose members are: a collection of any kind holds
    /// its items through links to it, not as children.
    nonisolated static func counted(_ ids: [String], _ mores: [MoreToRead?]) -> (children: [String], members: [String])
    {
        let pairs = zip(ids, mores)
        return (pairs.filter { $0.1 != .member }.map(\.0), pairs.filter { $0.1 == .member }.map(\.0))
    }

    nonisolated static func more(of lineage: [String]) -> MoreToRead? {
        if lineage.contains(collectionType) { return .member }
        if lineage.contains("core.conversation") { return .messages }
        if lineage.contains("core.table") { return .table }
        if lineage.contains(mediaType) { return .cover }
        return nil
    }

    /// Whether `item` holds a value in a field its type declares as a thumbnail.
    nonisolated static func hasThumbnail(_ item: Item, type: ItemType?) -> Bool {
        type?.fields.contains { field in
            guard field.type == "thumbnail", let value = item.properties[field.name] else { return false }
            return value != .null
        } == true
    }

    private func wantMore(_ id: String, _ more: MoreToRead) {
        moreWanted[id] = (more, asks)
        if moreWanted.count > Self.moreWaiting,
            let oldest = moreWanted.min(by: { $0.value.asked < $1.value.asked })?.key
        {
            moreWanted[oldest] = nil
        }
        guard !workingMore else { return }
        workingMore = true
        Task { await self.workMore() }
    }

    /// Reads the cards asked for last first, so a card scrolled past waits behind those on screen.
    private func workMore() async {
        defer { workingMore = false }
        while !moreWanted.isEmpty {
            let wanted = moreWanted.sorted { $0.value.asked > $1.value.asked }.prefix(Self.moreBatch)
                .map { (id: $0.key, more: $0.value.more) }
            for entry in wanted {
                moreWanted[entry.id] = nil
                readingMore.insert(entry.id)
            }
            await readMore(wanted)
            for entry in wanted { readingMore.remove(entry.id) }
        }
    }

    /// Reads a table's first rows, a conversation's last messages, a collection's first member or the cover an album
    /// lends for each card.
    ///
    /// A card whose rows cannot be read shows what it would without them. One whose links cannot be read, as while the
    /// copy downloads again, keeps the member or the cover it shows. Neither is read again until its item or its rows
    /// change, or everything is read again.
    private func readMore(_ wanted: [(id: String, more: MoreToRead)]) async {
        let generation = moreGeneration
        changedWhileReadingMore = []
        let items = (try? await copy.items.get(wanted.map(\.id)).rows) ?? []
        let held = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var rows: [String: CardRows] = [:]
        var members: [String: Item] = [:]
        var covers: [String: (cover: CardCover, from: Set<String>)] = [:]
        var unanswered: Set<String> = []
        var conversations: [(id: String, newestFirst: [TableRow])] = []
        for entry in wanted {
            guard let item = held[entry.id] else { continue }
            switch entry.more {
            case .table:
                if let table = await table(of: item) { rows[item.id] = .table(table) }
            case .messages:
                let query = RowsQuery(
                    limit: Self.messageCount, sort: .column("sent_at"), direction: .descending,
                    columns: ["author", "text"])
                if let page = try? await copy.tables.rows(of: item.id, in: MarfaShellBackend.messagesTable, query) {
                    conversations.append((item.id, page.value.rows))
                }
            case .member:
                do { members[item.id] = try await firstMember(of: item.id) } catch { unanswered.insert(item.id) }
            case .cover:
                do { covers[item.id] = try await cover(of: item.id) } catch { unanswered.insert(item.id) }
            }
        }
        let messages = await Self.messages(of: conversations.map(\.newestFirst))
        for (index, conversation) in conversations.enumerated() { rows[conversation.id] = .messages(messages[index]) }

        await beforeKeepingMore?()
        var kept = details
        for entry in wanted where kept[entry.id] != nil {
            let readFrom: Set<String> =
                switch entry.more {
                case .table, .messages: [entry.id]
                case .member: Set([entry.id, members[entry.id]?.id].compactMap(\.self))
                case .cover: (covers[entry.id]?.from ?? []).union([entry.id])
                }
            // Left unread, so a change heard during the read is read once more, never missed.
            kept[entry.id]?.moreRead = changedWhileReadingMore.isDisjoint(with: readFrom) ? generation : nil
            switch entry.more {
            case .table, .messages: kept[entry.id]?.card.rows = rows[entry.id]
            case .member:
                if !unanswered.contains(entry.id) { kept[entry.id]?.member = members[entry.id] }
                kept[entry.id]?.memberRead = true
            case .cover where unanswered.contains(entry.id):
                if kept[entry.id]?.card.cover == .unread { kept[entry.id]?.card.cover = CardCover.none }
            case .cover:
                kept[entry.id]?.card.cover = covers[entry.id]?.cover ?? CardCover.none
                kept[entry.id]?.coverFrom = covers[entry.id]?.from ?? []
            }
        }
        details = kept
    }

    /// A table's first rows under its first columns, with an item a cell names shown by its name.
    private func table(of item: Item) async -> CardTable? {
        guard let declared = item.properties["columns"]?.object?.members.prefix(Self.tableColumns), !declared.isEmpty
        else { return nil }
        let columns = Array(declared)
        let query = RowsQuery(limit: Self.tableRows, columns: columns.map(\.key))
        guard let page = try? await copy.tables.rows(of: item.id, in: Self.tableName, query) else { return nil }
        let linked = columns.filter { $0.value.object?["type"]?.string == "item" }.map(\.key)
        let ids = page.value.rows.flatMap { row in linked.compactMap { row.values[$0]?.string } }
        var titles: [String: String] = [:]
        if !ids.isEmpty, let found = try? await copy.items.get(ids).rows,
            let displays = try? await copy.items.displays(of: found)
        {
            for (index, item) in found.enumerated() { titles[item.id] = displays[index].name }
        }
        return Self.table(columns: columns, rows: page.value.rows, titles: titles)
    }

    /// The table a `core.table` item holds its rows in.
    static let tableName = "table"

    /// A table's columns and rows as its card shows them.
    ///
    /// - Parameter titles: The name of each item an `item` column names.
    nonisolated static func table(columns: [JSONMember], rows: [TableRow], titles: [String: String]) -> CardTable {
        let kinds = columns.map { $0.value.object?["type"]?.string }
        return CardTable(
            columns: zip(columns, kinds).map { column, kind in
                CardTable.Column(
                    column.value.object?["label"]?.string ?? label(of: column.key),
                    isNumber: kind == "number" || kind == "integer")
            },
            rows: rows.map { row in
                zip(columns, kinds).map { column, kind in cell(row.values[column.key], kind: kind, titles: titles) }
            })
    }

    /// A column's name made readable, as Marfa makes a label: `due_at` is `Due At`.
    nonisolated static func label(of name: String) -> String {
        name.split(whereSeparator: { $0 == "_" || $0 == "-" }).map { $0.prefix(1).uppercased() + $0.dropFirst() }
            .joined(separator: " ")
    }

    private nonisolated static func cell(_ value: JSONValue?, kind: String?, titles: [String: String]) -> CardCell {
        guard let value, value != .null else { return .empty }
        switch (kind, value) {
        case (_, .bool(let flag)): return .flag(flag)
        case ("item", .string(let id)): return titles[id].map(CardCell.text) ?? .empty
        case ("date", .string(let text)), ("datetime", .string(let text)):
            return ItemDate.parse(text).map(CardCell.date) ?? .text(text)
        case (_, .string(let text)): return text.isEmpty ? .empty : .text(text)
        default: return value.number.map(CardCell.number) ?? .empty
        }
    }

    /// Each conversation's messages, oldest first, cleaned away from the main actor with one set of patterns.
    @concurrent nonisolated private static func messages(of conversations: [[TableRow]]) async -> [[CardMessage]] {
        let patterns = CardText.Patterns()
        return conversations.map { messages($0, patterns: patterns) }
    }

    /// The messages of rows read newest first, oldest first, each on one line, leaving out a message with no text.
    nonisolated static func messages(_ newestFirst: [TableRow], patterns: CardText.Patterns) -> [CardMessage] {
        newestFirst.reversed().compactMap { row in
            let blocks = CardText.blocks(of: row.values["text"]?.string ?? "", patterns: patterns)
            let text = blocks.map { $0.text.replacing("\n", with: " ") }.joined(separator: " ")
            guard !text.isEmpty else { return nil }
            return CardMessage(author: row.values["author"]?.string ?? "", text: text)
        }
    }

    /// The first member the collection's page lists as it opens, read with the page's own query so the two agree.
    ///
    /// The copy answers that query by walking its items from the newest made until one is a member, which costs as
    /// much as the copy is large. So the query also asks for items made no later than the newest linked item in a
    /// state the page lists, which the first member is, and the walk starts there.
    private func firstMember(of id: String) async throws -> Item? {
        guard let page = ItemQuery.collectionPage(id), let members = page.filters.filter else { return nil }
        let listed = page.filters.states ?? [.active]
        var newest: String?
        var cursor: String?
        repeat {
            let links = try await copy.edges.to(
                id, types: [MarfaShellBackend.inCollection], limit: Self.memberLinks, after: cursor)
            let linked = try await copy.items.get(links.edges.map(\.fromId)).rows
            for item in linked where listed.contains(item.state) && newest.map({ item.createdAt > $0 }) ?? true {
                newest = item.createdAt
            }
            cursor = links.nextCursor
        } while cursor != nil
        guard let newest, var bounded = try? FilterExpression(decoding: members) else { return nil }
        bounded.conditions.append(
            .condition(FilterCondition(field: .system(.createdAt), operator: .lte, value: .text(newest))))
        guard let filter = try? bounded.encoded() else { return nil }
        var filters = page.filters
        filters.filter = filter
        filters.limit = 1
        return try await copy.items.list(filters, sort: page.sort).rows.first
    }

    /// The album that lends `id` its cover, and every item the links read lead to up to it.
    ///
    /// The album is the first, in the order the item's links to collections were made, that is an album or a type
    /// beneath one, is outside the Bin and has a picture. A change to any item named can change it.
    func cover(of id: String) async throws -> (cover: CardCover, from: Set<String>) {
        var from: Set<String> = []
        var cursor: String?
        repeat {
            let page = try await copy.edges.from(
                id, types: [MarfaShellBackend.inCollection], limit: Self.coverLinks, after: cursor)
            let targets = page.edges.map(\.toId).filter { $0 != id }
            let found = (try? await copy.items.get(targets).rows) ?? []
            let held = Dictionary(found.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            for target in targets {
                from.insert(target)
                guard let album = held[target], album.state != .trashed,
                    await lineage(of: album.type).contains(Self.albumType),
                    Self.hasThumbnail(album, type: await itemType(album.type))
                else { continue }
                let updated = album.updatedDate ?? album.createdDate ?? .distantPast
                return (.album(id: album.id, updated: updated), from)
            }
            cursor = page.nextCursor
        } while cursor != nil
        return (.none, from)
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
        let place = properties["latitude"]?.number.flatMap { latitude in
            properties["longitude"]?.number.flatMap { CardPlace(latitude: latitude, longitude: $0) }
        }
        let file = properties[MarfaShellBackend.fileField]?.string.map {
            CardFile(hash: $0, size: properties["size_bytes"]?.integer)
        }
        return CardContent(
            text: item.body?.isEmpty == false ? nil : [], status: status, start: start(of: item, calendar: calendar),
            duration: properties["duration"]?.number, mimeType: properties["mime_type"]?.string, file: file,
            place: place)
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
