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

    // MARK: Deleting a view or a collection

    /// Asks before a view is deleted for every app.
    func requestDeleteView() {
        guard let id = viewID else { return }
        let name = marfa.catalog.savedViews.first { $0.id == id }?.title ?? ""
        ask(Confirmation(kind: .deleteView, ids: [id], name: name))
    }

    /// Starts Delete Collection, unless another delete is being read, asked about or made.
    func requestDeleteCollection() {
        guard let id = collectionID, !isDeleting, !isAsking else { return }
        isDeleting = true
        let task = Task { await prepareDeleteCollection(id) }
        stopDelete = { task.cancel() }
    }

    /// Reads what deleting the collection takes to the Bin, and asks the person with all of it named.
    ///
    /// Where the Marfa cannot be reached, the person is told that what goes cannot be shown, and asked. Where the server
    /// refuses to say for any other reason, the person is told why, and nothing is deleted.
    func prepareDeleteCollection(_ id: String) async {
        isDeleting = true
        defer {
            isDeleting = false
            deleteProgress = nil
        }
        let name = collectionName
        switch await readDelete(of: [id]) {
        case .read(let preview) where preview.named.isEmpty:
            await delete(preview)
        case .read(let preview):
            ask(Confirmation(kind: .deleteCollection, ids: [id], preview: preview, name: name))
        case .unreachable:
            ask(Confirmation(kind: .deleteCollection, ids: [id], name: name))
        case .stopped:
            break
        }
    }

    func deleteView(_ id: String) async {
        do {
            try await backend.deleteView(id)
            await marfa.catalog.read(.views)
            if viewID == id { go(to: .home) }
            showNotice(Words.viewDeleted)
        } catch {
            showProblem(Words.couldNotDeleteView(Words.reason(error)))
        }
    }

    /// Moves the collection to the Bin with what the person was shown would go with it, and leaves its page once all
    /// of it has gone.
    ///
    /// The server refuses the delete when more or less would go than the preview read. Where the Marfa could not be
    /// reached to read one, the collection alone is queued and the server takes the rest when it arrives. When any of
    /// it stays, the page stays, with why.
    func deleteCollection(_ id: String, as preview: DeletePreview?) async {
        isDeleting = true
        defer { isDeleting = false }
        let result: BatchResult
        if let preview {
            result = await deleteStoppably(preview)
        } else {
            result = await backend.apply(.moveToBin, to: [id])
            report(result, of: .moveToBin, on: [id])
        }
        if result.failures.isEmpty, collectionID == id { go(to: .home) }
    }
}
