import BrowserCore
import Foundation
import Marfa
import MarfaAPI
import UniformTypeIdentifiers

/// The calls that the package's fake copy cannot make: a purge, a delete with its preview, and what the adapter asks
/// only the server, such as which of some items are in the Bin, counts by type, which items hold a file's bytes, how long
/// the Bin keeps an item and when it deletes one for good.
///
/// The adapter reaches them through this protocol so that a test scripts them.
@MainActor
protocol ServerItems {
    func purge(_ id: String, version: Int64?) async throws
    func previewTrash(ids: [String]) async throws -> DeletePlan
    func trash(_ plan: DeletePlan) async throws
    /// Waits until the copy is whole, or `limit` passes, and says whether it is.
    ///
    /// A copy that is filling, is filling again, or has not begun to fill, as just after sign-in, refuses a trash with
    /// `hydrationIncomplete`. Cancelling the task ends the wait. A copy that nothing fills, as one that has ended, ends
    /// it at once, saying it is not whole. A copy that cannot say, such as one closed meanwhile, throws.
    func untilWhole(within limit: Duration) async throws -> Bool
    /// The version the server holds each of `ids` in the Bin at, with no entry for one it does not hold there.
    ///
    /// The server answers for the items named, so the Bin is not paged through and a copy that lags does not matter.
    func binVersions(of ids: [String]) async throws -> [String: Int64]
    /// How many items the server holds that `filters` select, for each type they have, in one request.
    func typeStats(_ filters: ItemStatsFilters) async throws -> [ItemStatsGroup]
    /// The items the server holds with each file's bytes, in the order of `files`.
    func itemsHoldingBytes(of files: [URL]) async throws -> [FileMatch]
    /// How many days the server keeps an item in the Bin, from its `trash_retention_days` setting.
    func trashRetentionDays() async throws -> Int
    /// The date from which the server may delete each of `ids` for good, with no entry for one it gives no date.
    ///
    /// The server answers for the items named, as in ``binVersions(of:)``.
    func deletionDates(of ids: [String]) async throws -> [String: Date]
}

/// The server-only calls of a working copy.
struct CopyServerItems: ServerItems {
    let copy: WorkingCopy
    let server: Server?

    private var items: Items { copy.items }

    /// How often a wait for the copy to fill looks at it.
    static let looksEvery = Duration.milliseconds(250)

    /// The most values the server's filter takes in one `in` condition.
    static let mostNamed = 50

    func purge(_ id: String, version: Int64?) async throws {
        try await items.purge(id, version: version)
    }

    func previewTrash(ids: [String]) async throws -> DeletePlan {
        DeletePlan(try await items.previewTrash(ids: ids))
    }

    func trash(_ plan: DeletePlan) async throws {
        guard let preview = plan.preview else {
            throw MarfaError.invalid(message: Words.shellTrashInvalid.string)
        }
        _ = try await items.trash(preview)
    }

    func untilWhole(within limit: Duration) async throws -> Bool {
        try await Self.waiting(within: limit, looking: Self.looksEvery) { [copy] in
            Self.fill(of: try await copy.status().hydration)
        }
    }

    /// What a copy is doing about being whole.
    enum Fill: Equatable {
        case whole
        /// A fill is under way, or is about to begin, or the copy fills itself again.
        case filling
        /// Nothing fills it: it has ended.
        case idle
    }

    nonisolated static func fill(of hydration: Hydration) -> Fill {
        switch hydration {
        case .complete: .whole
        case .never, .inProgress, .stale: .filling
        case .expired: .idle
        }
    }

    /// Looks at the copy until the wait ends, and says whether the copy is whole.
    ///
    /// The wait ends when the copy is whole, `limit` passes, nothing is filling the copy or the task is cancelled. A
    /// look that throws ends it with that error. It looks once even when `limit` has passed.
    static func waiting(
        within limit: Duration, looking interval: Duration, until look: () async throws -> Fill
    ) async throws -> Bool {
        let deadline = ContinuousClock.now + limit
        while true {
            switch try await look() {
            case .whole: return true
            case .idle: return false
            case .filling: break
            }
            let left = deadline - .now
            guard left > .zero, !Task.isCancelled else { return false }
            do { try await Task.sleep(for: min(interval, left)) } catch { return false }
        }
    }

    func binVersions(of ids: [String]) async throws -> [String: Int64] {
        guard let server else { throw MarfaError.noServer(message: Words.shellNoServer.string) }
        var versions: [String: Int64] = [:]
        for start in stride(from: 0, to: ids.count, by: Self.mostNamed) {
            let named = ids[start..<min(start + Self.mostNamed, ids.count)]
            let list = named.map { "\"\(Self.escaped($0))\"" }.joined(separator: ", ")
            let filters = ListFilters(states: [.trashed], filter: "id in [\(list)]", limit: UInt32(Self.mostNamed))
            var cursor: String?
            repeat {
                let page = try await server.listItems(filters, after: cursor, includeHidden: true)
                for item in page.items { versions[item.id] = item.version }
                cursor = page.next
            } while cursor != nil
        }
        return versions
    }

    func typeStats(_ filters: ItemStatsFilters) async throws -> [ItemStatsGroup] {
        guard let server else { throw MarfaError.noServer(message: Words.shellNoServer.string) }
        return try await server.itemStats(by: .type, filters: filters)
    }

    func itemsHoldingBytes(of files: [URL]) async throws -> [FileMatch] {
        guard let server else { throw MarfaError.noServer(message: Words.shellNoServer.string) }
        return try await server.itemsHoldingBytes(of: files)
    }

    func trashRetentionDays() async throws -> Int {
        guard let server else { throw MarfaError.noServer(message: Words.shellNoServer.string) }
        let listing = try await server.settings()
        guard let days = Self.retentionDays(in: listing.settings.map { ($0.key, $0.value) }) else {
            throw MarfaError.invalid(message: "The server's settings hold no trash_retention_days.")
        }
        return days
    }

    func deletionDates(of ids: [String]) async throws -> [String: Date] {
        guard let server else { throw MarfaError.noServer(message: Words.shellNoServer.string) }
        let dates = try await server.trashDates(ofItems: ids)
        return dates.reduce(into: [:]) { $0[$1.id] = $1.eligibleForDeletionAt }
    }

    /// The `trash_retention_days` setting among `settings`, as the instance runs on it now, or `nil` where it is
    /// missing or not a whole number of days.
    static func retentionDays(in settings: [(key: String, value: JSONValue)]) -> Int? {
        guard let value = settings.first(where: { $0.key == "trash_retention_days" })?.value else { return nil }
        let days: Int?
        switch value {
        case .integer(let whole): days = Int(exactly: whole)
        case .number(let number): days = Int(exactly: number)
        default: days = nil
        }
        guard let days, days >= 0 else { return nil }
        return days
    }

    private static func escaped(_ text: String) -> String {
        text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    }
}

/// What the browser window asks of one open Marfa beyond listings, answered by its working copy.
///
/// Every write it makes goes through the data layer's keeper, as the editor's do, which sends it a moment later, so a
/// change made in the browser reaches the Marfa without waiting for a save, a sign-out or Sync Now.
@MainActor
public final class MarfaShellBackend: ShellBackend {
    /// The most items one preview names, which Marfa allows.
    static let mostPreviewed = 20

    /// Removes the file copies that earlier runs of the app handed to Quick Look, drags and the Share menu.
    ///
    /// Only a new run can say an earlier run's copies are done with, so the app calls this once at launch.
    public nonisolated static func removeLeftoverFiles() {
        QuickLookFile.removeLeftovers()
    }

    public let instanceID: String
    private let address: URL
    let copy: WorkingCopy
    let keeper: any CopyKeeping
    private let details: RowDetails
    let server: any ServerItems
    let reads: any CopyReads
    /// The longest a delete waits, in all, for a copy that is filling to be whole.
    var fillPatience = Duration.seconds(30)
    /// Reads the pages people save as bookmarks, with no cookies and no cache.
    let pages: URLSession
    /// Makes and keeps the maps and file pictures cards show.
    let cardPictures: CardPictureMaker

    /// - Parameters:
    ///   - address: The Marfa's address, which an item's web address is made from.
    ///   - data: The open Marfa's data layer, whose copy, keeper and rows this uses.
    public convenience init(instanceID: String, address: URL, data: MarfaData) {
        self.init(
            instanceID: instanceID, address: address, data: data, server: nil,
            cardPictureFolder: CardPictureMaker.cachesFolder(forInstance: instanceID))
    }

    /// - Parameters:
    ///   - server: The server-only calls. The copy's own by default.
    ///   - reads: The reads the package's fake copy cannot make. The copy's own by default.
    ///   - cardPictureFolder: Where the maps and file pictures cards show are kept; none are kept where `nil`.
    init(
        instanceID: String, address: URL, data: MarfaData, server: (any ServerItems)?, reads: (any CopyReads)? = nil,
        cardPictureFolder: URL? = nil
    ) {
        self.instanceID = instanceID
        self.address = address
        copy = data.copy
        keeper = data.keeper
        details = data.details
        self.server = server ?? CopyServerItems(copy: data.copy, server: data.server)
        self.reads = reads ?? CopyReadCalls(copy: data.copy)
        cardPictures = CardPictureMaker(folder: cardPictureFolder)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = Self.pagePatience
        configuration.httpCookieAcceptPolicy = .never
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        pages = URLSession(configuration: configuration)
    }

    deinit {
        pages.invalidateAndCancel()
    }

    /// The longest a page's title is waited for, in seconds; the sheet waits less.
    static let pagePatience: TimeInterval = 5

    // MARK: ItemCatalog

    public func types() async throws -> [TypeEntry] {
        try await copy.catalog.itemTypes().map { type in
            TypeEntry(
                id: type.id, label: type.label ?? type.plural, plural: type.plural, parent: type.parent,
                icon: type.icon, isFile: type.fields.contains { $0.name == Self.fileField }, creatable: type.creatable,
                unsettable: Self.unsettable(in: type),
                properties: type.fields.filter { $0.name != type.titleField && $0.name != type.bodyField }
                    .compactMap(TypeProperty.init))
        }
    }

    public func views() async throws -> SavedViews {
        let read = try await copy.items.views()
        return SavedViews(
            read.rows.filter { $0.state == .active }.map { NamedItem(id: $0.id, title: $0.settings.title) },
            isWhole: read.completeness == .complete)
    }

    public func query(forView id: String) async -> SavedViewQuery? {
        guard let view = try? await copy.items.view(id) else { return nil }
        let settings = view.settings
        // A view that names no states lists active and archived items. A list filter that names none lists only the
        // active ones, so the view's meaning is spelled out here.
        var filters = ListFilters(
            types: settings.query.types.isEmpty ? nil : Set(settings.query.types),
            states: Set(settings.query.states ?? [.active, .archived]), filter: settings.query.filter,
            beneath: settings.query.beneath)
        switch settings.query.tier {
        case .library: filters.tier = .library
        case .feed: filters.tier = .feed
        case .all, nil: break
        }
        let sort = settings.sort.first.flatMap { Self.sort(by: $0.by, direction: $0.direction) }
        return SavedViewQuery(
            query: ItemQuery(filters: filters, sort: sort), orderApplied: settings.sort.isEmpty || sort != nil)
    }

    /// The sort a view's key names: a time field or `properties.<name>`, or `nil` for a key this app cannot apply.
    static func sort(by key: String, direction: SortDirection) -> Sort? {
        let field: SortField
        switch key {
        case "created_at": field = .createdAt
        case "updated_at": field = .updatedAt
        case "last_activity_at": field = .lastActivityAt
        case "occurred_at": field = .occurredAt
        case let key where key.hasPrefix("properties.") && key.count > "properties.".count:
            field = .property(name: String(key.dropFirst("properties.".count)))
        default: return nil
        }
        return Sort(field: field, direction: direction)
    }

    public func tags() async throws -> [TagUse] {
        try await tagReading().tags
    }

    public func catalogChanges() -> AsyncStream<CatalogChange> {
        Self.catalogChanges(following: copy.updates())
    }

    /// The changes `updates` tell, which end with `updates` and stop the following of `updates` when dropped.
    static func catalogChanges(following updates: some AsyncSequence<CopyUpdate, Never> & Sendable)
        -> AsyncStream<CatalogChange>
    {
        let (stream, continuation) = AsyncStream.makeStream(of: CatalogChange.self)
        let following = Task {
            for await update in updates {
                let change = Self.catalogChange(of: update.reread)
                if !change.isEmpty { continuation.yield(change) }
            }
            continuation.finish()
        }
        continuation.onTermination = { _ in following.cancel() }
        return stream
    }

    /// What a copy's update changes in the catalog.
    ///
    /// A tag changes with an item. A view this copy writes is `views`, and a view another device writes arrives as an
    /// item, which a view is. A changed edge or table changes neither.
    static func catalogChange(of reread: Reread) -> CatalogChange {
        switch reread {
        case .everything: return .all
        case .parts(let parts):
            var change: CatalogChange = []
            if parts.catalog { change.insert(.types) }
            if parts.views { change.insert(.views) }
            if !parts.rows.items.isEmpty || !parts.rows.removedItems.isEmpty { change.formUnion([.tags, .views]) }
            return change
        }
    }

    public func webURL(of itemID: String) -> URL? {
        ItemWebLink(origin: address.absoluteString, itemID: itemID)?.url
    }

    // MARK: BinSettings

    /// Reads the setting each time the Bin shows, so a change the owner made elsewhere shows the next time.
    public func binRetentionDays() async -> Int? {
        try? await server.trashRetentionDays()
    }

    public func binDeletionDates(of itemIDs: [String]) async throws -> [String: Date] {
        try await server.deletionDates(of: itemIDs)
    }

    // MARK: ItemActions

    /// Applies `action` to every item in one write, so the keeper takes or refuses the batch as a whole.
    ///
    /// An item already as the action asks, such as one another device archived, is left as it is and named in
    /// `unchanged`.
    public func apply(_ action: ItemAction, to ids: [String]) async -> BatchResult {
        do {
            return try await keeper.write { copy in
                var result = BatchResult()
                for id in ids {
                    do {
                        if try await !Self.apply(action, to: id, in: copy) { result.unchanged.append(id) }
                    } catch {
                        result.failures.append(.init(id: id, reason: Self.reason(error)))
                    }
                }
                return result
            }
        } catch {
            let reason = Self.reason(error)
            return BatchResult(failures: ids.map { .init(id: $0, reason: reason) })
        }
    }

    /// Whether the item changed: the copy refuses to move an item to the state it is in, so one already there is left
    /// as it is.
    private nonisolated static func apply(
        _ action: ItemAction, to id: String, in copy: WorkingCopy
    ) async throws -> Bool {
        switch action {
        case .setTier(let tier):
            let item = try await held(id, in: copy)
            guard item.tier != tier else { return false }
            _ = try await copy.items.update(id, Edit(baseVersion: item.version, tier: tier))
        case .archive:
            guard try await held(id, in: copy).state != .archived else { return false }
            _ = try await copy.items.transition(id, to: .archived)
        case .unarchive:
            guard try await held(id, in: copy).state != .active else { return false }
            _ = try await copy.items.transition(id, to: .active)
        case .moveToBin:
            guard try await !MarfaDocument.isInBin(copy: copy, id: id) else { return false }
            _ = try await copy.items.delete(id)
        case .restore: _ = try await copy.items.restore(id)
        case .addTag(let name): _ = try await copy.tags.add(name, to: held(id, in: copy).id)
        case .removeTag(let name): _ = try await copy.tags.remove(name, from: held(id, in: copy).id)
        }
        return true
    }

    /// The item as the copy holds it outside the Bin, or why it takes no change there.
    private nonisolated static func held(_ id: String, in copy: WorkingCopy) async throws -> Item {
        if let item = try await copy.items.get(id) { return item }
        if try await MarfaDocument.isInBin(copy: copy, id: id) { throw OrganiseRefusal(reason: SaveWords.inBin) }
        throw ItemMissing()
    }

    /// Reads what deleting `ids` takes, one group of at most 20 at a time.
    ///
    /// The server refuses a whole group for one item it cannot delete, such as one deleted elsewhere since the list was
    /// read. That group's items are then previewed one at a time, the ones that cannot be deleted are set apart with
    /// why, and the rest are previewed again together. A failure that is not about an item is thrown.
    public func deletePreview(of ids: [String], progress: (Int) -> Void) async throws -> DeletePreview {
        var plans: [DeletePlan] = []
        var refused: [BatchResult.Failure] = []
        var read = 0
        for chunk in Self.previewChunks(of: ids) {
            try Task.checkCancellation()
            var names = chunk
            for attempt in 1...Self.attempts where !names.isEmpty {
                do {
                    plans.append(try await server.previewTrash(ids: names))
                    break
                } catch let error where Self.refusesSomeItems(error) && attempt < Self.attempts {
                    let sorted = await stillHere(names, binIsDone: false)
                    refused += sorted.failures
                    names = sorted.here
                }
            }
            read += chunk.count
            progress(read)
        }
        return DeletePreview(named: plans.flatMap(\.named), plans: plans, refused: refused)
    }

    /// The IDs to preview, each once and in the order given, in groups one preview can name.
    static func previewChunks(of ids: [String]) -> [[String]] {
        var seen: Set<String> = []
        let named = ids.filter { seen.insert($0).inserted }
        return stride(from: 0, to: named.count, by: mostPreviewed).map {
            Array(named[$0..<min($0 + mostPreviewed, named.count)])
        }
    }

    /// Moves to the Bin what the person was shown, one group of at most 20 named items at a time.
    ///
    /// A group goes as the server previewed it while nothing has changed. When an earlier group took some of its items,
    /// or the server says it changed, the group is previewed again, and an item goes only while what it takes stays
    /// within what the person was shown. The package refuses a trash while a write to one of its items waits to be sent,
    /// such as an edit made a moment ago, so the keeper is asked once to send them and the group is previewed again. An
    /// item that fails never holds back the others. An item the Bin already holds when the delete comes to it, such as
    /// one another device moved there since the preview, is left as it is and named in `unchanged`.
    public func delete(_ preview: DeletePreview, progress: (DeleteStep) -> Void) async -> BatchResult {
        var run = DeleteRun(shown: preview)
        var done = 0
        for group in preview.plans {
            if Task.isCancelled {
                run.fail(group.named.filter { !run.binned.contains($0) }, Self.stoppedReason)
                continue
            }
            await trash(group, in: &run, progress: progress)
            done += group.entries.count
            progress(.dealtWith(done))
        }
        return BatchResult(failures: run.failures, unchanged: run.unchanged)
    }

    /// What a delete has done so far.
    struct DeleteRun {
        /// Every item the person was shown going, or `nil` where the server cut the list short and they were shown a
        /// count.
        let shownIDs: Set<String>?
        /// What the delete has moved to the Bin, as far as the server listed it.
        var binned: Set<String> = []
        var failures: [BatchResult.Failure] = []
        /// The items the Bin already held when the delete came to them.
        ///
        /// Another device may have moved them there since the preview. They are not failures, and the delete did not
        /// move them.
        var unchanged: [String] = []
        /// When the delete stops waiting for the copy to fill, once a trash has been refused for it.
        var fillDeadline: ContinuousClock.Instant?

        init(shown: DeletePreview) {
            shownIDs = shown.takenIsWhole ? shown.shownIDs : nil
        }

        mutating func fail(_ ids: [String], _ reason: String) {
            failures += ids.map { .init(id: $0, reason: reason) }
        }
    }

    /// How many times a group is previewed again before its items are said to have changed.
    private static let attempts = 4
    /// How many times a group waits for a copy that fills again before it is told to try again.
    private static let mostFills = 5

    /// Waits for the copy to be whole, within the delete's one bound, and says whether it is.
    ///
    /// It tells `progress` the delete is waiting, so the person can see it and stop it, and when the wait is over.
    private func copyIsWhole(_ run: inout DeleteRun, progress: (DeleteStep) -> Void) async throws -> Bool {
        let deadline = run.fillDeadline ?? ContinuousClock.now + fillPatience
        run.fillDeadline = deadline
        progress(.waitingForCopy)
        defer { progress(.copyReady) }
        return try await server.untilWhole(within: max(deadline - .now, .zero))
    }

    private func trash(_ group: DeletePlan, in run: inout DeleteRun, progress: (DeleteStep) -> Void) async {
        var names = group.named.filter { !run.binned.contains($0) }
        let untouched = names.count == group.entries.count && !group.takes.contains { run.binned.contains($0.id) }
        var plan = untouched ? group : nil
        var sent = false
        var tries = 0
        var fills = 0
        while tries < Self.attempts {
            tries += 1
            guard !names.isEmpty else { return }
            // Each request below is one the person can still stop, so Cancel is read before every one of them.
            if Task.isCancelled {
                run.fail(names, Self.stoppedReason)
                return
            }
            var current = plan
            do {
                if current == nil {
                    let fresh = try await server.previewTrash(ids: names)
                    current = fresh
                    let changed = fresh.entries.filter { !Self.isShown($0, in: run, group: group) }.map(\.id)
                    if !changed.isEmpty {
                        run.fail(changed, Self.changedReason)
                        names.removeAll { changed.contains($0) }
                        continue
                    }
                }
                guard let current else { continue }
                if Task.isCancelled {
                    run.fail(names, Self.stoppedReason)
                    return
                }
                try await server.trash(current)
                run.binned.formUnion(current.named + current.takes.map(\.id))
                return
            } catch MarfaError.trashPlanChanged {
                plan = nil
            } catch MarfaError.hydrationIncomplete {
                // The copy is filling, or fills again. The refusal is no change in the items, so it costs no try.
                fills += 1
                do {
                    guard fills <= Self.mostFills, try await copyIsWhole(&run, progress: progress) else {
                        run.fail(names, Task.isCancelled ? Self.stoppedReason : Self.updatingReason)
                        return
                    }
                } catch {
                    // A copy that cannot say how it is, such as one closed meanwhile, ends the wait with why.
                    run.fail(names, Task.isCancelled ? Self.stoppedReason : Self.reason(error))
                    return
                }
                plan = current
                tries -= 1
            } catch MarfaError.validation(code: "writes_waiting", _, _, _) where !sent {
                sent = true
                plan = nil
                // A write the keeper could not send stays waiting, and the next refusal names the items it holds.
                await keeper.sendNow()
            } catch MarfaError.validation(code: "writes_waiting", _, let details, _) {
                let held = current.map { Self.waitedOn($0, details: details) } ?? []
                guard !held.isEmpty else {
                    run.fail(names, Self.waitingReason)
                    return
                }
                run.fail(held, Self.waitingReason)
                names.removeAll { held.contains($0) }
                plan = nil
            } catch let error where Self.refusesSomeItems(error) {
                plan = nil
                let sorted = await stillHere(names, binIsDone: true)
                run.failures += sorted.failures
                run.unchanged += sorted.inBin
                names = sorted.here
            } catch {
                run.fail(names, Self.reason(error))
                return
            }
        }
        run.fail(names, Self.changedReason)
    }

    /// Whether what a fresh preview says goes with an item stays within what the person was shown.
    ///
    /// Where they were shown every item that goes, each must be among them. Where they were shown a count, the item
    /// must take no more than it did.
    static func isShown(_ entry: DeletePlan.Entry, in run: DeleteRun, group: DeletePlan) -> Bool {
        if let shown = run.shownIDs {
            return !entry.isCut && entry.takes.allSatisfy { shown.contains($0.id) }
        }
        guard let before = group.entries.first(where: { $0.id == entry.id }) else { return false }
        return entry.count <= before.count
    }

    /// The items of `ids` that can still be deleted, each previewed alone, those the Bin already holds, and why each of
    /// the others cannot.
    ///
    /// - Parameters:
    ///   - binIsDone: Whether an item the Bin already holds is where the delete would put it, so it is named in
    ///     `inBin`, rather than a failure.
    func stillHere(_ ids: [String], binIsDone: Bool) async -> (
        here: [String], inBin: [String], failures: [BatchResult.Failure]
    ) {
        var here: [String] = []
        var inBin: [String] = []
        var failures: [BatchResult.Failure] = []
        for id in ids {
            do {
                _ = try await server.previewTrash(ids: [id])
                here.append(id)
            } catch MarfaError.notFound {
                do {
                    if try await isInBin(id) {
                        if binIsDone {
                            inBin.append(id)
                        } else {
                            failures.append(.init(id: id, reason: Self.inBinReason))
                        }
                    } else {
                        failures.append(.init(id: id, reason: Self.goneReason))
                    }
                } catch {
                    failures.append(.init(id: id, reason: Self.reason(error)))
                }
            } catch {
                failures.append(.init(id: id, reason: Self.reason(error)))
            }
        }
        return (here, inBin, failures)
    }

    private func isInBin(_ id: String) async throws -> Bool {
        try await server.binVersions(of: [id])[id] != nil
    }

    /// Whether the server refused a group for something about one of its items, such as one deleted elsewhere, rather
    /// than for the whole request.
    private static func refusesSomeItems(_ error: any Error) -> Bool {
        switch error as? MarfaError {
        case .notFound, .forbidden, .itemBeingRemoved: true
        case .validation(let code, _, _, _): code != "writes_waiting"
        default: false
        }
    }

    /// The named items of `plan` a waiting write holds back: those it names or takes, as the refusal's details list
    /// them, or none where it cannot tell.
    private static func waitedOn(_ plan: DeletePlan, details: JSONValue?) -> [String] {
        guard !plan.isCut, case .object(let object)? = details, case .array(let writes)? = object["writes"] else {
            return []
        }
        let items = Set(
            writes.compactMap { write -> String? in
                guard case .object(let fields) = write, case .string(let item)? = fields["item"] else { return nil }
                return item
            })
        return plan.entries.filter { entry in
            items.contains(entry.id) || entry.takes.contains { items.contains($0.id) }
        }.map(\.id)
    }

    private static var updatingReason: String {
        ErrorWords.copyUpdating
    }

    private static var waitingReason: String {
        Words.deleteWaiting.string
    }

    private static var changedReason: String {
        Words.deleteChanged.string
    }

    private static var stoppedReason: String {
        Words.deleteStopped.string
    }

    private static var goneReason: String { Words.deleteGone.string }

    private static var inBinReason: String { Words.deleteInBin.string }

    /// Checks each item the person was shown against the version the server's Bin holds it at now, asking the server
    /// for the chosen items.
    ///
    /// The server answers for the items named, so the Bin is never paged through, whatever its size. An item keeps the
    /// version it was shown at, and one the Bin holds at another version is refused, so nothing changed since is asked
    /// about.
    public func purgePlan(of shown: [PurgePlan.Item]) async -> PurgePlan {
        var seen: Set<String> = []
        let asked = shown.filter { seen.insert($0.id).inserted }
        let versions: [String: Int64]
        do {
            versions = try await server.binVersions(of: asked.map(\.id))
        } catch {
            let reason = Self.reason(error)
            return PurgePlan(items: [], refused: asked.map { .init(id: $0.id, reason: reason) })
        }
        var items: [PurgePlan.Item] = []
        var refused: [BatchResult.Failure] = []
        for item in asked {
            switch versions[item.id] {
            case item.version: items.append(item)
            case nil: refused.append(.init(id: item.id, reason: Self.notInBinReason))
            default: refused.append(.init(id: item.id, reason: Self.purgeChangedReason))
            }
        }
        return PurgePlan(items: items, refused: refused)
    }

    /// Deletes for good each item `plan` names, at the version the person was shown, and nothing else.
    ///
    /// The server refuses an item that changed since it was shown, which is set apart with why while the others go.
    public func purge(_ plan: PurgePlan) async -> BatchResult {
        var failures: [BatchResult.Failure] = []
        for item in plan.items {
            do {
                try await server.purge(item.id, version: item.version)
            } catch MarfaError.versionConflict {
                failures.append(.init(id: item.id, reason: Self.purgeChangedReason))
            } catch MarfaError.notFound {
                failures.append(.init(id: item.id, reason: Self.notInBinReason))
            } catch {
                failures.append(.init(id: item.id, reason: Self.reason(error)))
            }
        }
        return BatchResult(failures: failures)
    }

    private static var notInBinReason: String { Words.deleteNotInBin.string }

    private static var purgeChangedReason: String {
        Words.deletePurgeChanged.string
    }

    // MARK: ItemSearch

    public func search(_ text: String, in tier: Tier?, limit: Int) async throws -> [FoundItem] {
        try await search(text, filters: SearchFilters(tier: tier), limit: limit)
    }

    public func search(_ text: String, types: Set<String>, limit: Int) async throws -> [FoundItem] {
        try await search(text, filters: SearchFilters(types: types), limit: limit)
    }

    private func search(_ text: String, filters: SearchFilters, limit: Int) async throws -> [FoundItem] {
        let hits = try await copy.search(text, filters: filters, limit: limit)
        return hits.rows.map { hit in
            FoundItem(row: details.row(for: hit.item, card: false), excerpt: hit.snippet.isEmpty ? nil : hit.excerpt)
        }
    }

    // MARK: ItemFileAccess

    public func fileCopy(of itemID: String) async throws -> URL? {
        guard let item = try await copy.items.get(itemID), let hash = item.properties[Self.fileField]?.string else {
            return nil
        }
        let mime = item.properties["mime_type"]?.string
        let type = mime.flatMap { UTType(mimeType: $0) } ?? .data
        let title = item.title ?? ""
        let copy = copy
        return try await copy.blobs.withFile(hash) { file in
            guard let made = await QuickLookFile.copy(of: file, titled: title, as: type) else { throw CopyFailed() }
            return made.url
        }
    }

    // MARK: Helpers

    /// The property of a file item that names the bytes it holds.
    nonisolated static let fileField = "blob_ref"

    /// A file's copy for another app could not be made, though its bytes are here.
    struct CopyFailed: Error {}

    struct ItemMissing: LocalizedError {
        var errorDescription: String? { Words.deleteGone.string }
    }

    private nonisolated static func reason(_ error: any Error) -> String {
        Connection.reason(for: error)
    }
}
