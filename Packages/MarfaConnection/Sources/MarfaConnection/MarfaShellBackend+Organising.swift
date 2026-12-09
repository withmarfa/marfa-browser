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
    public func saveView(titled title: String, as query: ItemQuery, idempotencyKey: String) async throws -> NamedItem {
        let settings = try Self.viewSettings(titled: title, from: query)
        let view = try await keeper.write { try await $0.createView(settings, idempotencyKey: idempotencyKey) }
        return NamedItem(id: view.id, title: view.settings.title)
    }

    public func deleteView(_ id: String) async throws {
        try await keeper.write { try await $0.deleteView(id) }
    }

    /// The view a list's filters and sort make.
    ///
    /// A list narrowed to no state shows active items, where a view that names none shows active and archived, so the
    /// states are always spelled out. Tags go into the filter, which a view has no other place for
    /// (``viewFilter(_:tags:)``).
    nonisolated static func viewSettings(titled title: String, from query: ItemQuery) throws -> ViewSettings {
        let filters = query.filters
        var states: [ItemState] = []
        let named = filters.allStates ? [.active, .archived] : (filters.states ?? [.active])
        for state in [ItemState.active, .archived] where named.contains(state) { states.append(state) }

        let filter = try viewFilter(filters.filter.flatMap { $0.isEmpty ? nil : $0 }, tags: filters.tags)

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
                case .lastActivityAt: "last_activity_at"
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

    /// The list's filter with a condition for each tag, all joined by `AND`.
    ///
    /// A filter joined by `AND`, or one group, takes the tags beside its own conditions; a filter joined by `OR` becomes
    /// one group. A filter can hold no group inside a group, so one joined by `OR` that already holds a group is refused.
    nonisolated static func viewFilter(_ filter: String?, tags: [String]) throws -> String? {
        guard !tags.isEmpty else { return filter }
        var expression = FilterExpression(join: .all, conditions: [])
        do {
            if let filter {
                let own = try FilterExpression(decoding: filter)
                switch own.join {
                case .all:
                    expression.conditions = own.conditions
                case .any:
                    if own.conditions.contains(where: { if case .group = $0 { true } else { false } }) {
                        throw OrganiseRefusal(reason: Words.organiseFilterGroups.string)
                    }
                    expression.conditions = [.group(own)]
                }
            }
            expression.conditions += tags.map {
                .condition(FilterCondition(field: .tags, operator: .contains, value: .text($0)))
            }
            return try expression.encoded()
        } catch let refusal as OrganiseRefusal {
            throw refusal
        } catch {
            throw OrganiseRefusal(reason: Connection.reason(for: error))
        }
    }

    // MARK: Collections

    public func createCollection(titled title: String, id: String) async throws {
        try await createOnce(id, Draft(type: Self.collectionType, properties: ["title": .string(title)], id: id))
    }

    public func basis(of itemID: String) async throws -> ItemBasis {
        guard let item = try await copy.items.get(itemID) else { throw ItemMissing() }
        return ItemBasis(type: item.type, title: item.title ?? "", version: item.version)
    }

    /// Renames the collection only at the version the person saw, so a name given elsewhere since is never overwritten.
    public func renameCollection(_ id: String, to title: String, at version: Int64) async throws {
        do {
            try await keeper.write { copy in
                _ = try await copy.items.update(
                    id, Edit(properties: ["title": .string(title)], baseVersion: version, exact: true))
            }
        } catch MarfaError.versionConflict {
            throw OrganiseRefusal(reason: Words.organiseRenamedElsewhere.string)
        }
    }

    // MARK: Web addresses

    public func addWebAddress(_ address: URL, titled title: String, id: String) async throws {
        guard let scheme = address.scheme?.lowercased(), scheme == "http" || scheme == "https",
            address.host()?.isEmpty == false
        else { throw OrganiseRefusal(reason: Words.organiseAddressInvalid.string) }
        let draft = Draft(
            type: Self.bookmarkType,
            properties: [Self.bookmarkAddress: .string(address.absoluteString), Self.bookmarkTitle: .string(title)],
            tier: .library, id: id)
        try await createOnce(id, draft)
    }

    /// The first bookmark outside the Bin that holds any spelling of the address, asked of the copy for one row.
    public func bookmark(holding address: WebAddress) async throws -> NamedItem? {
        let held = FilterCondition(
            field: .property(Self.bookmarkAddress), operator: .in, value: .list(address.spellings.map { .text($0) }))
        let filters = ListFilters(
            types: [Self.bookmarkType], states: [.active, .archived],
            filter: try FilterExpression(conditions: [.condition(held)]).encoded(), limit: 1)
        guard let item = try await reads.firstItem(filters) else { return nil }
        let name = item.properties[Self.bookmarkAddress]?.string.flatMap(WebAddress.init(typed:))?.name
        return NamedItem(id: item.id, title: item.title.flatMap { $0.isEmpty ? nil : $0 } ?? name ?? "")
    }

    public func pageTitle(of address: URL) async -> String? {
        await PageTitle.read(address, session: pages)
    }

    /// Queues `draft` unless the copy already holds the item `id`, which an earlier send of the same draft made.
    ///
    /// A copy still filling cannot say whether it holds an item it has not reached, but an item this Mac queued is in
    /// it already, so the create goes ahead.
    private func createOnce(_ id: String, _ draft: Draft) async throws {
        try await keeper.write { copy in
            do {
                if try await copy.items.get(id) != nil { return }
            } catch MarfaError.hydrationIncomplete {}
            _ = try await copy.items.create(draft)
        }
    }

    // MARK: Types

    public func fieldsNeeded(by type: String, for itemID: String) async throws -> [RequiredField] {
        guard let target = try await copy.catalog.itemTypes().first(where: { $0.id == type }) else {
            throw OrganiseRefusal(reason: Words.organiseTypeUnknown.string)
        }
        guard let item = try await copy.items.get(itemID) else { throw ItemMissing() }
        return target.fields.filter { $0.required && !Self.holds(item, $0.name) }.map {
            RequiredField(name: $0.name, label: $0.label, isText: Self.textKinds.contains($0.type))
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

    /// The kinds of field a line of text fills.
    nonisolated static let textKinds: Set<String> = ["string", "url", "email"]

    static let collectionType = "core.collection"
    static let bookmarkType = "core.bookmark"
    /// The bookmark's fields for its address and its title, as Marfa's catalog names them.
    static let bookmarkAddress = "url"
    static let bookmarkTitle = "title"
}
