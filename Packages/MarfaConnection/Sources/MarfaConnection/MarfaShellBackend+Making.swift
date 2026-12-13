import BrowserCore
import Foundation
import Marfa

extension MarfaShellBackend {
    // MARK: Making items

    public func form(for type: String) async throws -> NewItemForm {
        guard let target = try await copy.catalog.itemTypes().first(where: { $0.id == type }) else {
            throw OrganiseRefusal(reason: Words.organiseTypeUnknown.string)
        }
        guard target.creatable else { throw OrganiseRefusal(reason: Words.makingNotCreatable.string) }
        var fields: [NewItemField] = []
        for field in target.fields
        where field.name != target.titleField && field.name != target.bodyField && field.name != Self.fileField {
            if let kind = PropertyKind(field) {
                fields.append(NewItemField(name: field.name, label: field.label, kind: kind, required: field.required))
            }
        }
        let required = { (name: String?) in target.fields.first { $0.name == name }?.required ?? false }
        return NewItemForm(
            titleField: target.titleField, titleRequired: required(target.titleField),
            bodyField: target.bodyField, bodyRequired: required(target.bodyField), fields: fields,
            unsettable: Self.unsettable(in: target))
    }

    /// The labels of the fields `type` requires, besides its title and text, that the app has no control for.
    ///
    /// The file a file type holds is one: only Add Files gives an item its bytes.
    static func unsettable(in type: ItemType) -> [String] {
        type.fields.filter { field in
            field.required && field.name != type.titleField && field.name != type.bodyField
                && (field.name == fileField || PropertyKind(field) == nil)
        }.map(\.label)
    }

    /// Makes the item in one queued write, with its ID made here, its tags and its collections; then queues its
    /// parent's `parent-of` edge, which waits on the create.
    ///
    /// Nothing is written while the draft misses something its type requires, or names a collection the copy no
    /// longer holds: the whole create would be refused, and the person's text with it.
    public func make(_ draft: NewItemDraft) async throws -> MadeItem {
        let form = try await form(for: draft.type)
        let properties = try draft.properties(in: form)
        try await checkCollections(draft.collections)
        var tags: [String] = []
        for tag in draft.tags where !tags.contains(tag) { tags.append(tag) }
        let id = ItemID.make()
        let item = Draft(
            type: draft.type, properties: properties, tags: tags, tier: draft.tier, id: id,
            edges: draft.collections.isEmpty ? [:] : [Self.inCollection: draft.collections])
        _ = try await keeper.write { try await $0.items.create(item) }
        guard let parent = draft.parent else { return MadeItem(id: id) }
        do {
            _ = try await keeper.write { try await $0.edges.create(from: parent, to: id, type: Self.parentOf) }
            return MadeItem(id: id)
        } catch {
            return MadeItem(id: id, parentRefusal: Connection.reason(for: error))
        }
    }

    /// Throws when a collection the item is to join is not held, outside the Bin, as a collection.
    ///
    /// While the copy is still filling it cannot say, so the server judges the edge.
    private func checkCollections(_ ids: [String]) async throws {
        for id in ids {
            let item: Item?
            do {
                item = try await copy.items.get(id)
            } catch MarfaError.hydrationIncomplete {
                continue
            }
            guard let item, item.state != .trashed, item.type == Self.collectionType else {
                throw OrganiseRefusal(reason: Words.makingCollectionGone.string)
            }
        }
    }

    // MARK: Adding files

    /// Adds the file in the copy's own queued writes, then has its item join `collection` by `in-collection`.
    public func addFile(_ file: URL, to collection: String?) async throws -> AddedFile {
        let added = try await keeper.write { try await $0.items.addFile(file) }
        guard let id = added.item.itemId else { throw ItemMissing() }
        guard let collection else { return AddedFile(id: id) }
        do {
            _ = try await keeper.write {
                try await $0.edges.create(from: id, to: collection, type: Self.inCollection)
            }
            return AddedFile(id: id)
        } catch {
            return AddedFile(id: id, collectionRefusal: Connection.reason(for: error))
        }
    }

    public func copies(of files: [URL]) async throws -> [FileCopies] {
        try await server.itemsHoldingBytes(of: files).map { match in
            switch match {
            case .held(_, let items, _): items.isEmpty ? .notHeld : .held(count: items.count)
            case .unreadable: .unreadable
            case .notAFile: .notAFile
            }
        }
    }

    static let inCollection = "in-collection"
    static let parentOf = "parent-of"
}
