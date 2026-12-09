import BrowserCore
import Foundation

import enum Marfa.Tier

extension ShellModel {
    // MARK: Making an item

    /// The type a new item is made as: the type of the place shown, or a note, or the first the person may make.
    var newItemType: String {
        if case .type(let id) = place, marfa.catalog.types.first(where: { $0.id == id })?.creatable != false {
            return id
        }
        if let type = page.narrowing.types.first, page.narrowing.types.count == 1,
            marfa.catalog.types.first(where: { $0.id == type })?.creatable == true
        {
            return type
        }
        let types = marfa.catalog.types
        return types.first { $0.id == MarfaTypes.note && $0.creatable }?.id ?? types.first { $0.creatable }?.id
            ?? MarfaTypes.note
    }

    /// What the New menu offers now.
    var newMenu: NewMenu { NewMenu(types: marfa.catalog.types, shown: newItemType, recent: marfa.recentTypes.types) }

    /// Shows Quick Add (⇧⌘N) for a new item of `type`, or of the type shown.
    ///
    /// Quick Add already showing stays as it is, with what was typed. The palette closes at once, so only one shows.
    func showQuickAdd(type: String? = nil) {
        guard quickAdd == nil else { return }
        noteKeyboardBeforeOverlay()
        if palette.isShown { palette.hide(fading: false) }
        quickAddFadesOut = true
        let backend = backend
        quickAdd = QuickAddModel(
            type: type ?? newItemType, tier: place == .feed ? .feed : .library, types: marfa.catalog.types,
            tags: marfa.catalog.tags, recent: marfa.recentTypes, offers: quickAddOffers, maker: backend,
            search: backend,
            unsaved: services.unsavedText,
            onAdded: { [weak self] made, draft, open in self?.added(made, from: draft, open: open) },
            onClose: { [weak self] in self?.closeQuickAdd(fading: true) },
            onAddText: quickAddText)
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

    /// Quick Add goes: with a fade on Esc, and at once after Add, as the person moves on.
    func closeQuickAdd(fading: Bool) {
        quickAddFadesOut = fading
        quickAdd = nil
    }

    /// Takes Quick Add away at once without cancelling it, after it let go of what was typed.
    func dropQuickAdd() {
        quickAddFadesOut = false
        quickAdd = nil
    }

    /// Quick Add made an item: it opens when the person asked, and otherwise a notice says so with Open.
    private func added(_ made: MadeItem, from draft: NewItemDraft, open shouldOpen: Bool) {
        closeQuickAdd(fading: false)
        let name = RowText.name(title: draft.title)
        if let reason = made.parentRefusal {
            showProblem(Words.addedWithoutParent(name, reason: reason))
        } else if !shouldOpen {
            showNotice(Words.added(name), opens: made.id)
        }
        if shouldOpen { open(made.id, as: newItemOpening) }
    }

    /// How a new item opens: beside the list where items open there, and otherwise in the full pane.
    var newItemOpening: ItemOpening {
        services.preferences.itemOpening == .besideList ? .besideList : .fullPane
    }

    /// Open on a notice that names an item.
    func openFromNotice(_ itemID: String) {
        dismissNotice()
        open(itemID, as: newItemOpening)
    }
}
