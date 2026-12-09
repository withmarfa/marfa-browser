import BrowserCore
import BrowserDesign
import Foundation
import Marfa

extension ShellModel {
    /// The command's words where the browser is now.
    ///
    /// In the Bin, Move to Bin deletes the chosen items permanently, so it says Delete there.
    func title(of command: BrowserCommand) -> String {
        command.id == BrowserCommand.moveToBin.id && place == .bin && windowItem == nil
            ? DesignWords.delete.string : command.title
    }

    /// Whether the command can run now.
    ///
    /// A menu item that cannot run is dimmed. The palette's list with no words leaves such a command out.
    func isEnabled(_ command: BrowserCommand) -> Bool {
        if let windowItem { return isEnabled(command, inWindowOf: windowItem) }
        let hasTargets = targetCount > 0
        let single = targetCount == 1
        switch command {
        case .back: return canGoBack
        case .forward: return navigation.canGoForward
        case .openItem: return single
        case .openInNewWindow: return singleTarget.map(canOpenInWindow) == true
        case .quickLook: return single
        case .copyLink: return single
        case .keepInLibrary, .moveToFeed, .addTag: return hasTargets && place != .bin
        case .archive: return hasTargets && place != .bin
        case .unarchive: return hasTargets && place != .bin
        case .moveToBin: return hasTargets && (place != .bin || link.canAskServer)
        case .restore: return hasTargets && place == .bin
        case .emptyBin: return place == .bin && link.canAskServer && (listing?.count ?? 0) > 0
        case .showAsList, .showAsGallery: return listing != nil
        case .toggleArchived: return listing != nil && place != .bin
        case .toggleInfo: return navigation.openItemID != nil
        case .closeItem: return navigation.openItemID != nil || newItem != nil
        case .newItem, .quickAdd, .addFiles, .newCollection, .addWebAddress: return true
        case .saveAsView: return canSaveAsView
        case .deleteView: return viewID != nil && link.canAskServer
        case .renameCollection: return collectionID != nil
        case .deleteCollection: return collectionID != nil
        case .changeType: return single && place != .bin
        default: return true
        }
    }

    /// Runs the command, if it can run now.
    func perform(_ command: BrowserCommand) {
        guard isEnabled(command) else { return }
        if handOverFromItemWindow(command) { return }
        switch command {
        case .back: back()
        case .forward: forward()
        case .searchItems: openPalette(.items)
        case .newItem: newItem()
        case .quickAdd: showQuickAdd()
        case .addFiles: chooseFilesToAdd()
        case .searchCommands: openPalette(.commands)
        case .goHome: go(to: .home)
        case .goAllItems: go(to: .allItems)
        case .goLibrary: go(to: .library)
        case .goFeed: go(to: .feed)
        case .goBin: go(to: .bin)
        case .showAsList: display = .list
        case .showAsGallery: display = .gallery
        case .toggleArchived:
            var changed = narrowing
            changed.archived = narrowing.archived == .show ? .hide : .show
            setNarrowing(changed)
        case .openItem:
            if let id = singleTarget { if selection.isEmpty { open(id) } else { openListed(id) } }
        case .openInNewWindow:
            if let id = singleTarget { open(id, as: .ownWindow) }
        case .quickLook:
            if let id = singleTarget { Task { await quickLook(id) } }
        case .copyLink: copyLink()
        case .keepInLibrary: applyToTargets(.setTier(.library))
        case .moveToFeed: applyToTargets(.setTier(.feed))
        case .archive: applyToTargets(.archive)
        case .unarchive: applyToTargets(.unarchive)
        case .addTag: openTagPicker()
        case .moveToBin: requestDelete(targets)
        case .restore: applyToTargets(.restore)
        case .toggleInfo: infoPanelShown.toggle()
        case .emptyBin: requestEmptyBin()
        case .closeItem: closeItem()
        case .saveAsView: nameSheet = .saveAsView
        case .deleteView: requestDeleteView()
        case .newCollection: nameSheet = .newCollection
        case .renameCollection: Task { await openRenameCollection() }
        case .deleteCollection: requestDeleteCollection()
        case .changeType:
            if let id = singleTarget { changeTypeTarget = ChangeTypeTarget(itemID: id) }
        case .addWebAddress: nameSheet = .addWebAddress
        default: break
        }
    }

    /// Applies `action` to the items chosen now, which are fixed before the task starts.
    private func applyToTargets(_ action: ItemAction) {
        let ids = targets
        Task { await apply(action, to: ids) }
    }

    /// Does what the person chose from the More menu of a change set aside, which the row `rowID` stands for.
    func act(on rowID: String, choice: String) async {
        guard let id = StatusRows.setAsideID(of: rowID) else { return }
        switch choice {
        case StatusRows.Choice.tryAgain: await setAside.retry(id)
        case StatusRows.Choice.copyValue:
            if let text = setAside.copyText(of: id) { Pasteboard.copy(text) }
        case StatusRows.Choice.discard: setAside.discard(id)
        case StatusRows.Choice.open:
            if let item = setAside.items.first(where: { $0.id == id }) { open(item.draft.itemID) }
        default: break
        }
    }

    /// Puts the link of the one selected or open item on the pasteboard, as the app's link.
    func copyLink() {
        copyLink(of: singleTarget)
    }

    /// Puts the link of the item `id` on the pasteboard, as the app's link.
    func copyLink(of id: String?) {
        guard let id, let url = appLink(of: id) else {
            showProblem(Words.noLink)
            return
        }
        Pasteboard.copy(url.absoluteString)
        showNotice(Words.linkCopied)
    }

    /// Opens the tag picker: in the open item's panel where the open item is what the command changes, else in a sheet
    /// for the selected items.
    func openTagPicker() {
        let ids = targets
        if let open = windowItem?.id ?? navigation.openItemID, ids == [open] {
            infoPanelShown = true
            panelTagPickerShown = true
        } else if !ids.isEmpty {
            tagSheet = TagSheetTarget(ids: ids)
        }
    }

    /// The most items whose tags are read to mark which tags they carry; for more, no tag is marked.
    static let mostItemsReadForTags = 200

    /// The tag picker for the items of the Add Tag sheet, with the tags each of them carries.
    ///
    /// The tags of up to ``mostItemsReadForTags`` items are read together; for more, none is read or marked.
    func tagPickerModel(for target: TagSheetTarget) async -> TagPickerModel {
        let ids = target.ids
        var carriers: [String: Set<String>] = [:]
        if ids.count <= Self.mostItemsReadForTags, let read = try? await backend.tags(of: ids) {
            for (id, tags) in read {
                for tag in tags { carriers[tag, default: []].insert(id) }
            }
        }
        // A write the person chose can answer after the window has gone, so it holds the backend, not this model.
        let backend = backend
        return TagPickerModel(
            ids: ids, carriers: carriers, use: tags, unsaved: services.unsavedText,
            setTag: { [weak self] tag, on in
                await Self.changeTag(on ? .addTag(tag) : .removeTag(tag), on: ids, through: backend) { result, action in
                    await self?.tagChanged(result, of: action, on: ids)
                }
            })
    }

    /// Adds a tag to `ids`, or to the targets, then reads the tags again.
    ///
    /// A name Marfa would refuse is not sent. When some items do not take the tag, a notice says so as well.
    @discardableResult
    func addTag(_ name: String, to ids: [String]? = nil) async -> TagChange {
        let ids = ids ?? targets
        return await Self.changeTag(.addTag(name), on: ids, through: backend) { [weak self] result, action in
            await self?.tagChanged(result, of: action, on: ids)
        }
    }

    /// Adds or takes off a tag on `ids` through `backend`, and runs `changed` when some items took it.
    ///
    /// A tag name Marfa would refuse is not sent.
    private static func changeTag(
        _ action: ItemAction, on ids: [String], through backend: any ShellBackend,
        changed: @MainActor (BatchResult, ItemAction) async -> Void
    ) async -> TagChange {
        var action = action
        if case .addTag(let name) = action {
            let tag = TagName.cleaned(name)
            guard !tag.isEmpty else { return TagChange(kept: [], problem: nil) }
            if let problem = TagName.problem(with: tag) {
                return TagChange(kept: [], problem: Words.tagProblem(problem))
            }
            action = .addTag(tag)
        }
        guard !ids.isEmpty else { return TagChange(kept: [], problem: Words.nothingSelected) }
        let result = await backend.apply(action, to: ids)
        let failed = Set(result.failures.map(\.id))
        let kept = ids.filter { !failed.contains($0) }
        let problem = result.failures.first.map {
            Words.failure($0.reason, count: result.failures.count, of: ids.count)
        }
        guard !kept.isEmpty else { return TagChange(kept: [], problem: problem) }
        await changed(result, action)
        return TagChange(kept: kept, problem: problem)
    }

    /// Says what became of a tag change some items took, then reads the tags again.
    private func tagChanged(_ result: BatchResult, of action: ItemAction, on ids: [String]) async {
        report(result, of: action, on: ids)
        await refreshTags()
    }

    /// The model of a small sheet, with what saving it does.
    func nameSheetModel(for kind: NameSheetKind) -> NameSheetModel {
        NameSheetModel(kind, unsaved: services.unsavedText, save: nameSheetSave(for: kind)) { [weak self] in
            self?.nameSheet = nil
        }
    }
}
