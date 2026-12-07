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
        PlaceQuery.query(for: place, narrowing: narrowing, view: viewID.flatMap { viewQueries[$0] })
    }

    /// The name of the collection the page shows, or an empty string while it is read.
    var collectionName: String {
        placeItem?.row(at: 0).map(RowText.name) ?? ""
    }

    /// Whether the list can be saved as a view: a list of items, never the Bin.
    var canSaveAsView: Bool { place != .bin && shownQuery != nil }

    // MARK: Writes the sheets make

    /// Saves the list as a view and opens it, or gives the reason it could not.
    func saveAsView(titled title: String) async -> String? {
        guard let query = shownQuery else { return Words.nothingToSaveAsView }
        do {
            let view = try await backend.saveView(titled: title, as: query)
            savedViews = await backend.views()
            go(to: .view(view.id))
            return nil
        } catch {
            return Words.reason(error)
        }
    }

    func createCollection(titled title: String) async -> String? {
        do {
            let id = try await backend.createCollection(titled: title)
            go(to: .collection(id))
            return nil
        } catch {
            return Words.reason(error)
        }
    }

    func renameCollection(to title: String) async -> String? {
        guard let id = collectionID else { return Words.nothingToRename }
        do {
            try await backend.renameCollection(id, to: title)
            return nil
        } catch {
            return Words.reason(error)
        }
    }

    /// Saves the address as a bookmark and opens it, or gives the reason it could not.
    func addWebAddress(_ text: String) async -> String? {
        guard let address = URL(string: text) else { return Words.notAWebAddress }
        do {
            let id = try await backend.addWebAddress(address)
            open(id, as: services.preferences.itemOpening == .besideList ? .besideList : .fullPane)
            return nil
        } catch {
            return Words.reason(error)
        }
    }

    // MARK: Change Type

    /// The model of the Change Type sheet for the item, with every type the person may make.
    func changeTypeModel(for target: ChangeTypeTarget) -> ChangeTypeModel {
        let itemID = target.itemID
        return ChangeTypeModel(
            types: types.filter(\.creatable), unsaved: services.unsavedText,
            read: { [backend] type in try await backend.fieldsNeeded(by: type, for: itemID) },
            save: { [weak self] type, fields in await self?.changeType(of: itemID, to: type, supplying: fields) },
            close: { [weak self] in self?.changeTypeTarget = nil })
    }

    private func changeType(of itemID: String, to type: String, supplying fields: [String: String]) async -> String? {
        do {
            try await backend.changeType(of: itemID, to: type, supplying: fields)
            showNotice(Words.typeChanged(to: TypeNames(types).label(type)))
            return nil
        } catch {
            return Words.reason(error)
        }
    }

    // MARK: Deleting a view or a collection

    /// Asks before a view is deleted for every app.
    func requestDeleteView() {
        guard let id = viewID else { return }
        let name = savedViews.first { $0.id == id }?.title ?? ""
        ask(Confirmation(kind: .deleteView, ids: [id], name: name))
    }

    /// Asks before a collection goes to the Bin, saying what stays and what goes with it.
    func requestDeleteCollection() async {
        guard let id = collectionID else { return }
        let contents = await backend.contents(ofCollection: id)
        ask(Confirmation(kind: .deleteCollection, ids: [id], name: collectionName, contents: contents))
    }

    func deleteView(_ id: String) async {
        do {
            try await backend.deleteView(id)
            savedViews = await backend.views()
            if viewID == id { go(to: .home) }
            showNotice(Words.viewDeleted)
        } catch {
            showProblem(Words.couldNotDeleteView(Words.reason(error)))
        }
    }

    /// Moves the collection to the Bin with the collections nested in it, as the server reads it now.
    ///
    /// Its items stay. Where the server cannot be asked, the collection alone is moved and the server decides the rest.
    func deleteCollection(_ id: String) async {
        isDeleting = true
        defer { isDeleting = false }
        if link.canAskServer, let preview = try? await backend.deletePreview(of: [id], progress: { _ in }) {
            await delete(preview)
        } else {
            await apply(.moveToBin, to: [id])
        }
        if notice?.kind != .problem, collectionID == id { go(to: .home) }
    }
}
