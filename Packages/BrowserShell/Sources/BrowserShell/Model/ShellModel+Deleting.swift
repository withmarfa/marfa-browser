import BrowserCore
import Foundation

/// The window's model as its ``DeleteFlow`` reaches it, held weakly so the flow, which the model owns, keeps no cycle.
@MainActor
final class ModelReference {
    weak var model: ShellModel?
}

extension ShellModel {
    /// Starts a delete: for good from the Bin, which always asks first, and to the Bin from anywhere else.
    ///
    /// A request made while another is being read, asked about or made does nothing, so a key held down deletes once.
    func requestDelete(_ ids: [String]) {
        deletes.requestDelete(ids, permanently: windowItem == nil && place == .bin)
    }

    /// Asks before the view the page shows is deleted for every app.
    func requestDeleteView() {
        guard let id = page.viewID else { return }
        let name = marfa.catalog.savedViews.first { $0.id == id }?.title ?? ""
        deletes.requestDeleteView(id, named: name)
    }

    /// Takes a view this app deleted off the catalog, and shows Views' place in its place, as no step of history.
    func viewDeleted(_ id: String) async {
        marfa.catalog.viewDeleted(id)
        settleViews()
        await marfa.catalog.read(.views)
        settleViews()
    }

    /// Starts Delete Collection for the collection the page shows.
    func requestDeleteCollection() {
        guard let id = page.collectionID else { return }
        deletes.requestDeleteCollection(id, named: page.collectionName)
    }

    /// What the window of `reference` gives its deletes.
    static func deleteWindow(_ reference: ModelReference) -> DeleteFlow.Window {
        DeleteFlow.Window(
            owner: { reference.model },
            binListing: { reference.model?.page.binListing },
            openItem: {
                guard let model = reference.model else { return nil }
                return model.windowItem?.watcher ?? model.page.watcher
            },
            canAskServer: { reference.model?.marfa.link.canAskServer ?? false },
            unsavedBeforeBinning: { ids in
                guard let model = reference.model else { return Words.windowGoneBeforeSaving.string }
                return await model.unsavedBeforeBinning(ids)
            },
            report: { result, action, ids in reference.model?.report(result, of: action, on: ids) },
            purged: { deleted in
                guard let model = reference.model else { return false }
                model.page.selection.remove(deleted)
                model.closeOpenItem(ifAmong: deleted)
                guard let windowItem = model.windowItem, deleted.contains(windowItem.id) else { return false }
                windowItem.close()
                return true
            },
            emptiedBin: { deleted in
                guard let model = reference.model else { return }
                model.page.selection.clear()
                model.closeOpenItem(ifAmong: deleted)
            },
            tell: { notice in
                switch notice.kind {
                case .info: reference.model?.showNotice(notice.text, undo: notice.undo, opens: notice.opens)
                case .problem: reference.model?.showProblem(notice.text)
                }
            },
            viewDeleted: { id in
                await reference.model?.viewDeleted(id)
            },
            collectionGone: { id in
                guard let model = reference.model, model.page.collectionID == id else { return }
                model.go(to: .home)
            })
    }
}
