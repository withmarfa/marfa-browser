import BrowserCore
import BrowserShell
import Foundation
import Marfa
import UniformTypeIdentifiers

/// The calls on items that only the server answers: the bin, a purge, and a delete with its preview.
///
/// The adapter reaches them through this protocol because the package's fake copy makes none of them, so a test scripts
/// them.
@MainActor
protocol ServerItems {
    func bin(after cursor: String?, limit: Int) async throws -> BinPage
    func purge(_ id: String, version: Int64?) async throws
    func previewTrash(ids: [String]) async throws -> TrashPreview
    func trash(_ preview: TrashPreview) async throws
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

    func previewTrash(ids: [String]) async throws -> TrashPreview {
        try await items.previewTrash(ids: ids)
    }

    func trash(_ preview: TrashPreview) async throws {
        _ = try await items.trash(preview)
    }
}

/// What the browser window asks of one open Marfa beyond listings, answered by its working copy.
///
/// The shell defines `ShellBackend` itself, because a package may not depend on another, and the app connects it to the
/// package that owns the copy.
@MainActor
final class MarfaShellBackend: ShellBackend {
    /// The most items one preview names, which Marfa allows.
    static let mostPreviewed = 20
    /// The most items one page of the bin holds, which Marfa allows.
    private static let binPage = 100

    let instanceID: String
    private let address: URL
    private let copy: WorkingCopy
    private let server: any ServerItems

    /// - Parameters:
    ///   - address: The Marfa's address, which an item's web address is made from.
    ///   - server: The server-only calls. The copy's own by default.
    init(instanceID: String, address: URL, copy: WorkingCopy, server: (any ServerItems)? = nil) {
        self.instanceID = instanceID
        self.address = address
        self.copy = copy
        self.server = server ?? CopyServerItems(items: copy.items)
    }

    // MARK: ItemCatalog

    func types() async -> [TypeEntry] {
        guard let types = try? await copy.catalog.itemTypes() else { return [] }
        return types.map { type in
            TypeEntry(
                id: type.id, label: type.label ?? type.plural, plural: type.plural, parent: type.parent,
                icon: type.icon, isFile: type.fields.contains { $0.name == Self.fileField }, creatable: type.creatable)
        }
    }

    func views() async -> [NamedItem] {
        guard let views = try? await copy.items.views() else { return [] }
        return views.rows.filter { $0.state == .active }.map { NamedItem(id: $0.id, title: $0.settings.title) }
    }

    func query(forView id: String) async -> ItemQuery? {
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

    func tags() async -> [TagUse] {
        guard let counted = try? await copy.tags.counts() else { return [] }
        return counted.rows.map { TagUse(name: $0.tag, count: $0.count) }
    }

    func webURL(of itemID: String) -> URL? {
        ItemWebLink(origin: address.absoluteString, itemID: itemID)?.url
    }

    // MARK: ItemActions

    func apply(_ action: ItemAction, to ids: [String]) async -> BatchResult {
        if action == .purge { return await purge(ids) }
        var failures: [BatchResult.Failure] = []
        for id in ids {
            do {
                try await apply(action, to: id)
            } catch {
                failures.append(.init(id: id, reason: Self.reason(error)))
            }
        }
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
        case .purge: try await server.purge(id, version: nil)
        case .addTag(let name): _ = try await copy.tags.add(name, to: id)
        case .removeTag(let name): _ = try await copy.tags.remove(name, from: id)
        }
    }

    func deletePreview(of ids: [String]) async throws -> DeletePreview {
        let chunks = Self.previewChunks(of: ids)
        var plans: [TrashPreview] = []
        for chunk in chunks { plans.append(try await server.previewTrash(ids: chunk)) }
        return DeletePreview(named: chunks.flatMap { $0 }, plans: plans)
    }

    /// The IDs to preview, each once and in the order given, in groups one preview can name.
    static func previewChunks(of ids: [String]) -> [[String]] {
        var seen: Set<String> = []
        let named = ids.filter { seen.insert($0).inserted }
        return stride(from: 0, to: named.count, by: mostPreviewed).map {
            Array(named[$0..<min($0 + mostPreviewed, named.count)])
        }
    }

    /// Moves to the Bin what each of the package's previews showed, all of a preview or none of it.
    ///
    /// The server refuses a previewed trash while a write to one of its items still waits to be sent, such as an edit
    /// made a moment ago. Those items are deleted one at a time through the queue instead, which sends each delete after
    /// the write it waits on.
    func delete(_ preview: DeletePreview) async -> BatchResult {
        var failures: [BatchResult.Failure] = []
        for plan in preview.plans {
            let ids = plan.items.map(\.id)
            do {
                try await server.trash(plan)
            } catch MarfaError.validation(code: "writes_waiting", _, _, _) {
                failures += await apply(.moveToBin, to: ids).failures
            } catch MarfaError.trashPlanChanged {
                let reason = String(localized: "These items changed. Delete them again to see what goes now.")
                failures += ids.map { .init(id: $0, reason: reason) }
            } catch {
                failures += ids.map { .init(id: $0, reason: Self.reason(error)) }
            }
        }
        return BatchResult(failures: failures)
    }

    /// Deletes items in the Bin for good.
    ///
    /// The copy purges an item it holds at the version it holds. The Bin is the server's, and can hold an item the copy
    /// does not, which can only be purged at the version the server gives. Those are looked for in the server's bin, a
    /// page at a time, and the reading stops when each is found.
    private func purge(_ ids: [String]) async -> BatchResult {
        var failed: [String: String] = [:]
        var notHeld: Set<String> = []
        for id in ids {
            do {
                try await server.purge(id, version: nil)
            } catch MarfaError.notFound(code: "not_held", _, _) {
                notHeld.insert(id)
            } catch {
                failed[id] = Self.reason(error)
            }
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
            for item in page.items where notHeld.remove(item.id) != nil {
                do {
                    try await server.purge(item.id, version: item.version)
                } catch {
                    failed[item.id] = Self.reason(error)
                }
            }
            guard let next = page.nextCursor else { break }
            cursor = next
        }
        for id in notHeld { failed[id] = String(localized: "The item is no longer in the Bin.") }
        return BatchResult(failures: ids.compactMap { id in failed[id].map { .init(id: id, reason: $0) } })
    }

    /// Deletes everything in the server's bin for good, at the version the server gives for each item.
    ///
    /// The copy's own version would do only for the items the copy holds, and the Bin holds every item that was deleted,
    /// whatever part of the Marfa the copy keeps.
    func emptyBin() async -> BatchResult {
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

    func createItem(type: String, tier: Tier) async throws -> String {
        let write = try await copy.items.create(Draft(type: type, tier: tier))
        guard let id = write.itemId else { throw ItemMissing() }
        return id
    }

    func addFile(_ file: URL) async throws -> String {
        let added = try await copy.items.addFile(file)
        guard let id = added.item.itemId else { throw ItemMissing() }
        return id
    }

    // MARK: ItemSearch

    func search(_ text: String, limit: Int) async throws -> [FoundItem] {
        let hits = try await copy.search(text, limit: limit)
        return hits.rows.map { hit in
            let item = hit.item
            let created = item.createdDate ?? .distantPast
            let row = ItemRow(
                id: item.id, title: item.title, type: item.type, tier: item.tier, state: item.state,
                sourceName: item.source, created: created, updated: item.updatedDate ?? created,
                occurred: item.occurredDate ?? created)
            return FoundItem(row: row, excerpt: hit.snippet.isEmpty ? nil : hit.excerpt)
        }
    }

    // MARK: ItemFileAccess

    func fileCopy(of itemID: String) async throws -> URL? {
        guard let item = try await copy.items.get(itemID), let hash = item.properties[Self.fileField]?.string else {
            return nil
        }
        let mime = item.properties["mime_type"]?.string
        let type = mime.flatMap { UTType(mimeType: $0) } ?? .data
        let title = item.title ?? ""
        let copy = copy
        return try await copy.blobs.withFile(hash) { file in
            QuickLookFile.copy(of: file, titled: title, as: type, key: itemID)?.url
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
