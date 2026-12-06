import BrowserCore
import Foundation
import Marfa
import UniformTypeIdentifiers

/// The calls on items that the package's fake copy cannot make: the server's bin, a purge, a delete with its preview,
/// and reading an item in the Bin by its ID.
///
/// The adapter reaches them through this protocol so that a test scripts them.
@MainActor
protocol ServerItems {
    func bin(after cursor: String?, limit: Int) async throws -> BinPage
    func purge(_ id: String, version: Int64?) async throws
    func previewTrash(ids: [String]) async throws -> DeletePlan
    func trash(_ plan: DeletePlan) async throws
    /// The version the copy holds an item in the Bin at, or `nil` where it holds none.
    func heldBinVersion(of id: String) async -> Int64?
}

/// The server-only calls of a working copy.
struct CopyServerItems: ServerItems {
    let items: Items

    func bin(after cursor: String?, limit: Int) async throws -> BinPage {
        try await items.bin(after: cursor, limit: limit)
    }

    func purge(_ id: String, version: Int64?) async throws {
        try await items.purge(id, version: version)
    }

    func previewTrash(ids: [String]) async throws -> DeletePlan {
        DeletePlan(try await items.previewTrash(ids: ids))
    }

    func trash(_ plan: DeletePlan) async throws {
        guard let preview = plan.preview else {
            throw MarfaError.invalid(message: "A trash names a preview the server gave.")
        }
        _ = try await items.trash(preview)
    }

    func heldBinVersion(of id: String) async -> Int64? {
        var filters = ListFilters(states: [.trashed])
        filters.filter = "id eq \"\(id)\""
        return try? await items.list(filters).rows.first?.version
    }
}

/// What the browser window asks of one open Marfa beyond listings, answered by its working copy.
///
/// Every write it makes to the copy is sent through the data layer's keeper, as the editor's are, so a change made in the
/// browser reaches the Marfa without waiting for a save, a sign-out or Sync Now.
@MainActor
public final class MarfaShellBackend: ShellBackend {
    /// The most items one preview names, which Marfa allows.
    static let mostPreviewed = 20
    /// The most items one page of the bin holds, which Marfa allows.
    private static let binPage = 100

    /// Removes the file copies that earlier runs of the app handed to Quick Look, drags and the Share menu.
    ///
    /// Only a new run can say an earlier run's copies are done with, so the app calls this once at launch.
    public nonisolated static func removeLeftoverFiles() {
        QuickLookFile.removeLeftovers()
    }

    public let instanceID: String
    private let address: URL
    private let copy: WorkingCopy
    private let keeper: any CopyKeeping
    private let details: RowDetails
    private let server: any ServerItems

    /// - Parameters:
    ///   - address: The Marfa's address, which an item's web address is made from.
    ///   - data: The open Marfa's data layer, whose copy, keeper and rows this uses.
    public convenience init(instanceID: String, address: URL, data: MarfaData) {
        self.init(instanceID: instanceID, address: address, data: data, server: nil)
    }

    /// - Parameter server: The server-only calls. The copy's own by default.
    init(instanceID: String, address: URL, data: MarfaData, server: (any ServerItems)?) {
        self.instanceID = instanceID
        self.address = address
        copy = data.copy
        keeper = data.keeper
        details = data.details
        self.server = server ?? CopyServerItems(items: data.copy.items)
    }

    /// The send ``sendWrites()`` started, while it runs.
    private var sending: Task<Void, Never>?
    /// Whether a write came in while ``sending`` ran, so it sends once more when it ends.
    private var sendAgain = false

    /// Asks the keeper to send what was just written to the copy, without holding up the caller.
    ///
    /// At most one such send runs, and writes made meanwhile start one more when it ends. The core sends one queue at a
    /// time, and each send that waits for it holds a thread of the package's own, which reading the copy also needs.
    /// The write is already kept in the copy's queue, so a send that cannot reach the Marfa, or that does not happen
    /// because the adapter has gone, loses nothing.
    private func sendWrites() {
        guard sending == nil else {
            sendAgain = true
            return
        }
        let keeper = keeper
        sending = Task { [weak self] in
            repeat {
                self?.sendAgain = false
                await keeper.sendWrites()
            } while self?.sendAgain == true
            self?.sending = nil
        }
    }

    // MARK: ItemCatalog

    public func types() async -> [TypeEntry] {
        guard let types = try? await copy.catalog.itemTypes() else { return [] }
        return types.map { type in
            TypeEntry(
                id: type.id, label: type.label ?? type.plural, plural: type.plural, parent: type.parent,
                icon: type.icon, isFile: type.fields.contains { $0.name == Self.fileField }, creatable: type.creatable)
        }
    }

    public func views() async -> [NamedItem] {
        guard let views = try? await copy.items.views() else { return [] }
        return views.rows.filter { $0.state == .active }.map { NamedItem(id: $0.id, title: $0.settings.title) }
    }

    public func query(forView id: String) async -> ItemQuery? {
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
        let sort = settings.sort.first.flatMap { sort -> Sort? in
            let field: SortField
            switch sort.by {
            case "created_at": field = .createdAt
            case "updated_at": field = .updatedAt
            case "occurred_at": field = .occurredAt
            default: return nil
            }
            return Sort(field: field, direction: sort.direction)
        }
        return ItemQuery(filters: filters, sort: sort)
    }

    public func tags() async -> [TagUse] {
        guard let counted = try? await copy.tags.counts() else { return [] }
        return counted.rows.map { TagUse(name: $0.tag, count: $0.count) }
    }

    public func webURL(of itemID: String) -> URL? {
        ItemWebLink(origin: address.absoluteString, itemID: itemID)?.url
    }

    // MARK: ItemActions

    public func apply(_ action: ItemAction, to ids: [String]) async -> BatchResult {
        var failures: [BatchResult.Failure] = []
        for id in ids {
            do {
                try await apply(action, to: id)
            } catch {
                failures.append(.init(id: id, reason: Self.reason(error)))
            }
        }
        if failures.count < ids.count { sendWrites() }
        return BatchResult(failures: failures)
    }

    private func apply(_ action: ItemAction, to id: String) async throws {
        switch action {
        case .setTier(let tier):
            guard let item = try await copy.items.get(id) else { throw ItemMissing() }
            _ = try await copy.items.update(id, Edit(baseVersion: item.version, tier: tier))
        case .archive: _ = try await copy.items.transition(id, to: .archived)
        case .unarchive: _ = try await copy.items.transition(id, to: .active)
        case .moveToBin: _ = try await copy.items.delete(id)
        case .restore: _ = try await copy.items.restore(id)
        case .addTag(let name): _ = try await copy.tags.add(name, to: id)
        case .removeTag(let name): _ = try await copy.tags.remove(name, from: id)
        }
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
    /// item that fails never holds back the others.
    public func delete(_ preview: DeletePreview, progress: (Int) -> Void) async -> BatchResult {
        var run = DeleteRun(shown: preview)
        var done = 0
        for group in preview.plans {
            if Task.isCancelled {
                run.fail(group.named.filter { !run.binned.contains($0) }, Self.stoppedReason)
                continue
            }
            await trash(group, in: &run)
            done += group.entries.count
            progress(done)
        }
        return BatchResult(failures: run.failures)
    }

    /// What a delete has done so far.
    struct DeleteRun {
        let shown: DeletePreview
        /// Every item the person was shown going, or `nil` where the server cut the list short and they were shown a
        /// count.
        let shownIDs: Set<String>?
        /// What the delete has moved to the Bin, as far as the server listed it.
        var binned: Set<String> = []
        var failures: [BatchResult.Failure] = []

        init(shown: DeletePreview) {
            self.shown = shown
            shownIDs = shown.takenIsWhole ? shown.shownIDs : nil
        }

        mutating func fail(_ ids: [String], _ reason: String) {
            failures += ids.map { .init(id: $0, reason: reason) }
        }
    }

    /// How many times a group is previewed again before its items are said to have changed.
    private static let attempts = 4

    private func trash(_ group: DeletePlan, in run: inout DeleteRun) async {
        var names = group.named.filter { !run.binned.contains($0) }
        let untouched = names.count == group.entries.count && !group.takes.contains { run.binned.contains($0.id) }
        var plan = untouched ? group : nil
        var sent = false
        for _ in 0..<Self.attempts {
            guard !names.isEmpty else { return }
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
                try await server.trash(current)
                run.binned.formUnion(current.named + current.takes.map(\.id))
                return
            } catch MarfaError.trashPlanChanged {
                plan = nil
            } catch MarfaError.validation(code: "writes_waiting", _, _, _) where !sent {
                sent = true
                plan = nil
                // A write the keeper could not send stays waiting, and the next refusal names the items it holds.
                await keeper.sendWrites()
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

    /// The items of `ids` that can still be deleted, each previewed alone, and why each of the others cannot.
    ///
    /// - Parameter binIsDone: Whether an item the Bin already holds is where the delete would put it, as when an earlier
    ///   group took it, rather than a failure.
    private func stillHere(_ ids: [String], binIsDone: Bool) async -> (here: [String], failures: [BatchResult.Failure])
    {
        var here: [String] = []
        var failures: [BatchResult.Failure] = []
        for id in ids {
            do {
                _ = try await server.previewTrash(ids: [id])
                here.append(id)
            } catch MarfaError.notFound {
                if await isInBin(id) {
                    if !binIsDone { failures.append(.init(id: id, reason: Self.inBinReason)) }
                } else {
                    failures.append(.init(id: id, reason: Self.goneReason))
                }
            } catch {
                failures.append(.init(id: id, reason: Self.reason(error)))
            }
        }
        return (here, failures)
    }

    private func isInBin(_ id: String) async -> Bool { await server.heldBinVersion(of: id) != nil }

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

    private static var waitingReason: String {
        String(localized: "A change to this item is still waiting to be sent. Delete it again once it has been sent.")
    }

    private static var changedReason: String {
        String(localized: "This item changed since you chose to delete it. Delete it again to see what goes now.")
    }

    private static var stoppedReason: String {
        String(localized: "You stopped the delete before it reached this item.")
    }

    private static var goneReason: String { String(localized: "The item is no longer here.") }

    private static var inBinReason: String { String(localized: "The item is already in the Bin.") }

    /// Reads the version of each item as the Bin shows it now: the copy's for an item it holds, else the server's.
    ///
    /// The Bin is the server's, and can hold an item the copy does not. Those are looked for in the server's bin, a page
    /// at a time, and the reading stops when each is found.
    public func purgePlan(of ids: [String]) async -> PurgePlan {
        var seen: Set<String> = []
        let asked = ids.filter { seen.insert($0).inserted }
        var versions: [String: Int64] = [:]
        var failed: [String: String] = [:]
        var notHeld: Set<String> = []
        for id in asked {
            if let version = await server.heldBinVersion(of: id) { versions[id] = version } else { notHeld.insert(id) }
        }

        var cursor: String?
        while !notHeld.isEmpty {
            let page: BinPage
            do {
                page = try await server.bin(after: cursor, limit: Self.binPage)
            } catch {
                for id in notHeld { failed[id] = Self.reason(error) }
                notHeld = []
                break
            }
            for item in page.items where notHeld.remove(item.id) != nil { versions[item.id] = item.version }
            guard let next = page.nextCursor else { break }
            cursor = next
        }
        for id in notHeld { failed[id] = Self.notInBinReason }
        return PurgePlan(
            items: asked.compactMap { id in versions[id].map { .init(id: id, version: $0) } },
            refused: asked.compactMap { id in failed[id].map { .init(id: id, reason: $0) } })
    }

    /// Deletes for good each item `plan` names, at the version the person was shown.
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

    private static var notInBinReason: String { String(localized: "The item is no longer in the Bin.") }

    private static var purgeChangedReason: String {
        String(
            localized: "This item changed since you chose to delete it for good, so it was kept. Look at it in the Bin."
        )
    }

    /// Deletes everything in the server's bin for good, at the version the server gives for each item.
    ///
    /// The copy's own version would do only for the items the copy holds, and the Bin holds every item that was deleted,
    /// whatever part of the Marfa the copy keeps.
    public func emptyBin() async -> BatchResult {
        var failures: [BatchResult.Failure] = []
        var cursor: String?
        repeat {
            let page: BinPage
            do {
                page = try await server.bin(after: cursor, limit: Self.binPage)
            } catch {
                failures.append(.init(id: "", reason: Self.reason(error)))
                break
            }
            for item in page.items {
                do {
                    try await server.purge(item.id, version: item.version)
                } catch {
                    failures.append(.init(id: item.id, reason: Self.reason(error)))
                }
            }
            cursor = page.nextCursor
        } while cursor != nil
        return BatchResult(failures: failures)
    }

    public func createItem(type: String, tier: Tier) async throws -> String {
        let write = try await copy.items.create(Draft(type: type, tier: tier))
        sendWrites()
        guard let id = write.itemId else { throw ItemMissing() }
        return id
    }

    public func addFile(_ file: URL) async throws -> String {
        let added = try await copy.items.addFile(file)
        sendWrites()
        guard let id = added.item.itemId else { throw ItemMissing() }
        return id
    }

    // MARK: ItemSearch

    public func search(_ text: String, limit: Int) async throws -> [FoundItem] {
        let hits = try await copy.search(text, limit: limit)
        return hits.rows.map { hit in
            FoundItem(row: details.row(for: hit.item), excerpt: hit.snippet.isEmpty ? nil : hit.excerpt)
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
            QuickLookFile.copy(of: file, titled: title, as: type)?.url
        }
    }

    // MARK: Helpers

    /// The property of a file item that names the bytes it holds.
    private static let fileField = "blob_ref"

    private struct ItemMissing: LocalizedError {
        var errorDescription: String? { String(localized: "The item is no longer here.") }
    }

    private static func reason(_ error: any Error) -> String {
        (error as? any LocalizedError)?.errorDescription ?? String(describing: error)
    }
}
