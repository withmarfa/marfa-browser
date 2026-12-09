import BrowserCore
import Foundation

extension ShellModel {
    // MARK: Making an item

    /// The type a new item is made as: the type of the place shown, or a note, or the first that can be made here.
    var newItemType: String { quickAddHost.typeShown }

    /// What the New menu offers now.
    var newMenu: NewMenu { NewMenu(types: marfa.catalog.types, shown: newItemType, recent: marfa.recentTypes.types) }

    /// Shows Quick Add (⇧⌘N) for a new item of `type`, or of the type shown.
    func showQuickAdd(type: String? = nil) {
        quickAddHost.show(type: type)
    }

    /// What Quick Add needs of this window, held weakly so Quick Add, which the model owns, keeps no cycle.
    static func quickAddWindow(_ reference: ModelReference) -> QuickAddHost.Window {
        QuickAddHost.Window(
            open: { id, opening in reference.model?.open(id, as: opening) },
            tell: { reference.model?.showProblem($0) },
            say: { text, id in reference.model?.showNotice(text, opens: id) },
            addText: { draft, names in reference.model?.newItem(from: draft, names: names) },
            offers: { reference.model?.quickAddOffers ?? [] },
            narrowedTypes: { reference.model?.page.narrowing.types ?? [] },
            noteKeyboard: { reference.model?.noteKeyboardBeforeOverlay() })
    }

    /// What `@` offers before anything is typed: the collection shown and the item open.
    private var quickAddOffers: [QuickAddModel.Offer] {
        var offers: [QuickAddModel.Offer] = []
        if case .collection(let id) = place, !page.collectionName.isEmpty {
            offers.append(.init(id: id, type: MarfaTypes.collection, title: page.collectionName))
        }
        if case .present(let row)? = page.watcher?.status, !offers.contains(where: { $0.id == row.id }) {
            offers.append(.init(id: row.id, type: row.type, title: RowText.name(row)))
        }
        return offers
    }

    /// How a new item opens: beside the list where items open there, and otherwise in the full pane.
    var newItemOpening: ItemOpening {
        ItemOpening.afterMaking(services.preferences.itemOpening)
    }

    /// Open on a notice that names an item.
    func openFromNotice(_ itemID: String) {
        dismissNotice()
        open(itemID, as: newItemOpening)
    }
}
