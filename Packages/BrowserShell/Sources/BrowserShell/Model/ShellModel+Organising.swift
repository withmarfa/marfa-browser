import BrowserCore
import Foundation

/// The small sheets that save a view, make or rename a collection, add a web address and change a type, and the two
/// alerts that delete a view or a collection.
extension ShellModel {
    /// The ID of the collection the page shows, or `nil` on any other page.
    var collectionID: String? {
        if case .collection(let id) = place { id } else { nil }
    }

    /// The ID of the saved view the page shows, or `nil` on any other page.
    var viewID: String? {
        if case .view(let id) = place { id } else { nil }
    }

    /// The query the list shows now, with the filters and the sort the person chose.
    var shownQuery: ItemQuery? {
        PlaceQuery.query(for: place, narrowing: narrowing, view: viewID.flatMap { viewQueries[$0]?.query })
    }

    /// The name of the collection the page shows, or an empty string while it is read.
    var collectionName: String {
        placeItem?.row(at: 0).map(RowText.name) ?? ""
    }

    /// Whether the list can be saved as a view: a list of items, never the Bin.
    var canSaveAsView: Bool { place != .bin && shownQuery != nil }

    // MARK: Writes the sheets make

    /// What saving a small sheet does: it writes the cleaned text under the idempotency key through the backend, and
    /// gives the reason when it could not.
    ///
    /// A sheet can save after its window and this model have gone, so the write holds the backend and the values it
    /// needs, and only what the window shows afterwards, such as the place it goes to, waits on this model.
    func nameSheetSave(for kind: NameSheetKind) -> @MainActor (String, String) async -> String? {
        let backend = backend
        let catalog = marfa.catalog
        switch kind {
        case .saveAsView:
            // A retry under the same key answers the view the first try made, if the first answer was lost.
            let query = shownQuery
            return { [weak self] title, key in
                guard let query else { return Words.nothingToSaveAsView }
                return await Self.attempt {
                    let view = try await backend.saveView(titled: title, as: query, idempotencyKey: key)
                    // The window's tabs and title read the view at once.
                    await catalog.read(.views)
                    self?.go(to: .view(view.id))
                }
            }
        case .newCollection:
            return { [weak self] title, _ in
                await Self.attempt {
                    let id = try await backend.createCollection(titled: title)
                    self?.go(to: .collection(id))
                }
            }
        case .newCollectionToJoin:
            // The new item joins it on the page it was made from, which stays where it is.
            let page = newItem
            return { title, _ in
                await Self.attempt {
                    let id = try await backend.createCollection(titled: title)
                    page?.join(collection: id, name: title)
                }
            }
        case .renameCollection(let id, _, let version):
            // The rename is made only if nothing renamed the collection since `version`.
            return { title, _ in
                await Self.attempt { try await backend.renameCollection(id, to: title, at: version) }
            }
        case .addWebAddress:
            return { [weak self] text, _ in
                guard let address = URL(string: text) else { return Words.notAWebAddress }
                return await Self.attempt {
                    let id = try await backend.addWebAddress(address)
                    guard let self else { return }
                    self.open(id, as: self.services.preferences.itemOpening == .besideList ? .besideList : .fullPane)
                }
            }
        }
    }

    /// Runs a write, and gives the reason it failed in words, or `nil` when it worked.
    private static func attempt(_ write: @MainActor () async throws -> Void) async -> String? {
        do {
            try await write()
            return nil
        } catch {
            return Words.reason(error)
        }
    }

    /// Opens Rename Collection with the name and version the copy holds now, which the rename is made against.
    func openRenameCollection() async {
        guard let id = collectionID else { return }
        do {
            let basis = try await backend.basis(of: id)
            guard collectionID == id else { return }
            nameSheet = .renameCollection(id: id, current: basis.title, version: basis.version)
        } catch {
            showProblem(Words.reason(error))
        }
    }

    // MARK: Change Type

    /// The model of the Change Type sheet for the item, with every type the person may make.
    func changeTypeModel(for target: ChangeTypeTarget) -> ChangeTypeModel {
        let itemID = target.itemID
        return ChangeTypeModel(
            types: marfa.catalog.types.filter(\.creatable), every: marfa.catalog.types, unsaved: services.unsavedText,
            current: { [backend] in try await backend.basis(of: itemID).type },
            read: { [backend] type in try await backend.fieldsNeeded(by: type, for: itemID) },
            // The sheet can change the type after its window has gone, so the write holds the backend.
            save: { [weak self, backend] type, fields in
                await Self.attempt {
                    try await backend.changeType(of: itemID, to: type, supplying: fields)
                    guard let self else { return }
                    self.showNotice(Words.typeChanged(to: self.marfa.catalog.typeNames.label(type)))
                }
            },
            close: { [weak self] in self?.changeTypeTarget = nil })
    }
}
