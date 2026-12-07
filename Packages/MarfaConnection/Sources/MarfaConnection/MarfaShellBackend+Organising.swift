import BrowserCore
import Foundation
import Marfa

/// A write refused before it was made, with the reason to show.
struct OrganiseRefusal: LocalizedError {
    let reason: String
    var errorDescription: String? { reason }
}

extension MarfaShellBackend {
    // MARK: Views

    /// Saves the list as a view through the copy's view door, which the package sends at once and never queues.
    public func saveView(titled title: String, as query: ItemQuery) async throws -> NamedItem {
        let settings = try Self.viewSettings(titled: title, from: query)
        let view = try await keeper.write { try await $0.createView(settings) }
        return NamedItem(id: view.id, title: view.settings.title)
    }

    public func deleteView(_ id: String) async throws {
        try await keeper.write { try await $0.deleteView(id) }
    }

    /// The view a list's filters and sort make.
    ///
    /// A list narrowed to no state shows active items, where a view that names none shows active and archived, so the
    /// states are always spelled out. Tags go into the filter, which a view has no other place for.
    nonisolated static func viewSettings(titled title: String, from query: ItemQuery) throws -> ViewSettings {
        let filters = query.filters
        var states: [ItemState] = []
        let named = filters.allStates ? [.active, .archived] : (filters.states ?? [.active])
        for state in [ItemState.active, .archived] where named.contains(state) { states.append(state) }

        var conditions: [String] = []
        for tag in filters.tags {
            guard !tag.contains(where: { $0 == "\"" || $0 == "\\" || $0.isNewline }) else {
                throw OrganiseRefusal(reason: Words.organiseTagInView.string)
            }
            conditions.append("tags contains \"\(tag)\"")
        }
        var filter = filters.filter.flatMap { $0.isEmpty ? nil : $0 }
        if !conditions.isEmpty {
            filter = ([filter.map { "(\($0))" }].compactMap { $0 } + conditions).joined(separator: " AND ")
        }

        let tier: SliceTier? =
            switch filters.tier {
            case .library: .library
            case .feed: .feed
            case nil: nil
            }
        var sort: [ViewSort] = []
        if let field = query.sort?.field {
            let by: String =
                switch field {
                case .createdAt: "created_at"
                case .updatedAt: "updated_at"
                case .occurredAt: "occurred_at"
                case .property(let name): "properties.\(name)"
                }
            sort = [ViewSort(by: by, direction: query.sort?.direction ?? .descending)]
        }
        return ViewSettings(
            title: title,
            query: ViewQuery(
                types: (filters.types ?? []).sorted(), tier: tier, states: states, filter: filter,
                beneath: filters.beneath),
            sort: sort)
    }

    // MARK: Collections

    public func createCollection(titled title: String) async throws -> String {
        let write = try await keeper.write {
            try await $0.items.create(Draft(type: Self.collectionType, properties: ["title": .string(title)]))
        }
        guard let id = write.itemId else { throw ItemMissing() }
        return id
    }

    public func renameCollection(_ id: String, to title: String) async throws {
        try await keeper.write { copy in
            guard let item = try await copy.items.get(id) else { throw ItemMissing() }
            _ = try await copy.items.update(
                id, Edit(properties: ["title": .string(title)], baseVersion: item.version))
        }
    }

    /// Counts the members from the copy's list of IDs, which reads no row, and the nested collections from the
    /// collection's own `parent-of` edges, which the copy holds whatever edge types it hydrated whole.
    public func contents(ofCollection id: String) async -> CollectionContents? {
        guard !id.contains(where: { $0 == "\"" || $0 == "\\" }) else { return nil }
        let members = ListFilters(states: [.active, .archived], filter: "edge[in-collection] eq \"\(id)\"")
        guard let items = try? await copy.items.listIDs(members), let edges = try? await copy.edges.from(id) else {
            return nil
        }
        let nested = edges.filter { $0.edgeType == "parent-of" }.count
        return CollectionContents(items: items.rows.count, collections: nested)
    }

    // MARK: Web addresses

    public func addWebAddress(_ address: URL) async throws -> String {
        guard let scheme = address.scheme?.lowercased(), scheme == "http" || scheme == "https",
            address.host()?.isEmpty == false
        else { throw OrganiseRefusal(reason: Words.organiseAddressInvalid.string) }
        let text = address.absoluteString
        let write = try await keeper.write {
            try await $0.items.create(
                Draft(type: Self.bookmarkType, properties: ["url": .string(text)], tier: .library))
        }
        guard let id = write.itemId else { throw ItemMissing() }
        return id
    }

    // MARK: Types

    public func fieldsNeeded(by type: String, for itemID: String) async throws -> [RequiredField] {
        guard let target = try await copy.catalog.itemTypes().first(where: { $0.id == type }) else {
            throw OrganiseRefusal(reason: Words.organiseTypeUnknown.string)
        }
        guard let item = try await copy.items.get(itemID) else { throw ItemMissing() }
        return target.fields.filter { $0.required && !Self.holds(item, $0.name) }.map {
            RequiredField(name: $0.name, label: $0.label, isText: $0.type == "string")
        }
    }

    public func changeType(of itemID: String, to type: String, supplying fields: [String: String]) async throws {
        var properties: JSONObject = [:]
        for field in try await fieldsNeeded(by: type, for: itemID) {
            guard field.isText else { throw OrganiseRefusal(reason: Words.organiseFieldNotText(field.label)) }
            guard let text = fields[field.name], !text.isEmpty else {
                throw OrganiseRefusal(reason: Words.organiseNeedsField(field.label))
            }
            properties[field.name] = .string(text)
        }
        try await keeper.write { [properties] copy in
            guard let item = try await copy.items.get(itemID) else { throw ItemMissing() }
            _ = try await copy.items.update(itemID, Edit(properties: properties, baseVersion: item.version, type: type))
        }
    }

    /// Whether the item holds a value for the field: a title counts where the type names it so.
    private nonisolated static func holds(_ item: Item, _ name: String) -> Bool {
        switch item.properties[name] {
        case .string(let text)?: !text.isEmpty
        case nil, .null?: false
        default: true
        }
    }

    static let collectionType = "core.collection"
    static let bookmarkType = "core.bookmark"
}
