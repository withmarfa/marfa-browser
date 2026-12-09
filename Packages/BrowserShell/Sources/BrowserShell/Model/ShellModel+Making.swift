import BrowserCore
import Foundation

import enum Marfa.Tier

extension ShellModel {
    // MARK: Making an item

    /// The type a new item is made as: the type of the place shown, or a note, or the first the person may make.
    var newItemType: String {
        if case .type(let id) = place, types.first(where: { $0.id == id })?.creatable != false { return id }
        if let type = narrowing.types.first, narrowing.types.count == 1,
            types.first(where: { $0.id == type })?.creatable == true
        {
            return type
        }
        return types.first { $0.id == MarfaTypes.note && $0.creatable }?.id ?? types.first { $0.creatable }?.id
            ?? MarfaTypes.note
    }

    /// The types made most recently in this Marfa.
    var recentTypes: RecentTypes { RecentTypes(defaults: defaults, instanceID: instanceID) }

    /// What the New menu offers now.
    var newMenu: NewMenu { NewMenu(types: types, shown: newItemType, recent: recentTypes.types) }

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
            type: type ?? newItemType, tier: place == .feed ? .feed : .library, types: types, tags: tags,
            recent: recentTypes, offers: quickAddOffers, maker: backend, search: backend,
            unsaved: services.unsavedText,
            onAdded: { [weak self] made, draft, open in self?.added(made, from: draft, open: open) },
            onClose: { [weak self] in self?.closeQuickAdd(fading: true) },
            onAddText: quickAddText)
    }

    /// What `@` offers before anything is typed: the collection shown and the item open.
    private var quickAddOffers: [QuickAddModel.Offer] {
        var offers: [QuickAddModel.Offer] = []
        if case .collection(let id) = place, !collectionName.isEmpty {
            offers.append(.init(id: id, type: MarfaTypes.collection, title: collectionName))
        }
        if case .present(let row)? = watcher?.status, !offers.contains(where: { $0.id == row.id }) {
            offers.append(.init(id: row.id, type: row.type, title: RowText.name(row)))
        }
        return offers
    }

    /// Takes Quick Add away at once without cancelling it, after it let go of what was typed.
    func dropQuickAdd() {
        quickAddFadesOut = false
        quickAdd = nil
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

    // MARK: Adding files

    /// Add Files… (⌘O): the Mac's file chooser, which hands what is chosen to ``addFiles(_:)``.
    func chooseFilesToAdd() {
        isChoosingFiles = true
    }

    /// Whether files dropped now would be taken: not while the dialog is adding files, so a drop then is refused.
    var takesDroppedFiles: Bool { addingFiles?.isAdding != true }

    /// Shows the dialog that adds `files`: chosen in the file chooser, or dropped on the window or a list.
    ///
    /// Files dropped while the dialog shows join its list, except while it is adding files.
    ///
    /// - Returns: Whether the files were taken.
    @discardableResult
    func addFiles(_ files: [URL]) async -> Bool {
        let files = files.filter(\.isFileURL)
        guard !files.isEmpty else { return false }
        if let addingFiles {
            return addingFiles.append(files)
        }
        var destination: AddFilesModel.Destination?
        if case .collection(let id) = place { destination = .init(id: id, name: collectionName) }
        addingFiles = AddFilesModel(
            files: files, destination: destination, maker: backend,
            afterTry: { [weak self] result in self?.addedFiles(result) })
        return true
    }

    /// What the file chooser gave: the files are opened for this app until the dialog is done with them.
    func filesChosen(_ files: [URL]) async {
        let scoped = files.filter { $0.startAccessingSecurityScopedResource() }
        await addFiles(files)
        if let addingFiles {
            addingFiles.holdAccess(to: scoped)
        } else {
            for file in scoped { file.stopAccessingSecurityScopedResource() }
        }
    }

    /// Cancel on the dialog: nothing more is added.
    ///
    /// While files are being added, the dialog stays until they all are. Files that were added before a try failed are
    /// still told.
    func cancelAddingFiles() {
        guard let dialog = addingFiles, !dialog.isAdding else { return }
        dialog.stop()
        addingFiles = nil
        if !dialog.result.added.isEmpty { tellFilesAdded(dialog.result) }
    }

    /// A try at adding ended: the dialog goes when no file failed, and otherwise stays and names each one.
    private func addedFiles(_ result: AddFilesResult) {
        guard result.failures.isEmpty else { return }
        addingFiles = nil
        tellFilesAdded(result)
    }

    /// One notice says how adding went, with how many files were skipped.
    private func tellFilesAdded(_ result: AddFilesResult) {
        let tried = result.added.count + result.failures.count
        let skipped = result.skipped > 0 ? " " + Words.filesSkipped(result.skipped) : ""
        if !result.failures.isEmpty {
            showProblem(Words.filesNotAdded(failed: result.failures.count, of: tried) + skipped)
        } else if let destination = result.destination, result.notJoined > 0 {
            showProblem(Words.filesNotJoined(result.notJoined, collection: destination.name) + skipped)
        } else if let destination = result.destination {
            showNotice(Words.filesAddedTo(result.added.count, collection: destination.name) + skipped)
        } else {
            showNotice(Words.filesAdded(result.added.count) + skipped)
        }
    }
}
