import BrowserCore
import BrowserShell
import Foundation
import Marfa
import MarfaConnection
import UniformTypeIdentifiers

/// What the browser window asks of one open Marfa beyond listings, answered by its working copy.
///
/// The shell defines `ShellBackend` itself, because a package may not depend on another, and the app connects it to the
/// package that owns the copy.
@MainActor
final class MarfaShellBackend: ShellBackend {
    let instanceID: String
    private let address: URL
    private let copy: WorkingCopy

    init(instance: Connection.Instance, copy: WorkingCopy) {
        instanceID = instance.id
        address = instance.address
        self.copy = copy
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
        var filters = ListFilters(
            types: settings.query.types.isEmpty ? nil : Set(settings.query.types),
            states: settings.query.states.map(Set.init), filter: settings.query.filter, beneath: settings.query.beneath)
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
        case .purge: try await copy.items.purge(id)
        case .addTag(let name): _ = try await copy.tags.add(name, to: id)
        case .removeTag(let name): _ = try await copy.tags.remove(name, from: id)
        }
    }

    func emptyBin() async -> BatchResult {
        var failures: [BatchResult.Failure] = []
        var cursor: String?
        repeat {
            let page: BinPage
            do {
                page = try await copy.items.bin(after: cursor, limit: 100)
            } catch {
                failures.append(.init(id: "", reason: Self.reason(error)))
                break
            }
            for item in page.items {
                do {
                    try await copy.items.purge(item.id)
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
            return FoundItem(row: row, snippet: hit.snippet.isEmpty ? nil : hit.snippet)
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
