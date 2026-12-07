import BrowserCore
import Foundation
import Marfa

extension ShellModel {
    /// What the command list draws: the commands and places, each command with the shortcut it has now.
    var commandList: CommandListModel {
        CommandListModel(
            catalog: services.commands, types: types, views: savedViews, tags: tags,
            isEnabled: { isEnabled($0) }, shortcut: services.shortcut)
    }

    /// Whether the command can run now.
    ///
    /// A menu item or a command list entry that cannot run is dimmed, never hidden.
    func isEnabled(_ command: BrowserCommand) -> Bool {
        let hasTargets = !targets.isEmpty
        let single = targets.count == 1
        switch command {
        case .back: return navigation.canGoBack
        case .forward: return navigation.canGoForward
        case .openItem: return single
        case .openInNewWindow: return single && place != .bin
        case .quickLook: return single
        case .copyLink: return single
        case .keepInLibrary, .moveToFeed, .addTag: return hasTargets && place != .bin
        case .archive: return hasTargets && place != .bin
        case .unarchive: return hasTargets && place != .bin
        case .moveToBin: return hasTargets && (place != .bin || link.canAskServer)
        case .putBack: return hasTargets && place == .bin
        case .emptyBin: return place == .bin && link.canAskServer && (listing?.count ?? 0) > 0
        case .selectAllItems, .showAsList, .showAsGallery: return listing != nil
        case .toggleArchived: return listing != nil && place != .bin
        case .toggleInfo, .closeItem: return navigation.openItemID != nil
        case .newItem, .newCollection, .addWebAddress: return true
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
        switch command {
        case .back: back()
        case .forward: forward()
        case .search: go(to: .search(""))
        case .toggleSidebar: sidebarVisible.toggle()
        case .newItem: Task { await newItem() }
        case .commandList: commandListShown = true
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
            if let id = targets.first { open(id) }
        case .openInNewWindow:
            if let id = targets.first { open(id, as: .ownWindow) }
        case .quickLook: Task { await quickLook() }
        case .copyLink: copyLink()
        case .keepInLibrary: Task { await apply(.setTier(.library), to: targets) }
        case .moveToFeed: Task { await apply(.setTier(.feed), to: targets) }
        case .archive: Task { await apply(.archive, to: targets) }
        case .unarchive: Task { await apply(.unarchive, to: targets) }
        case .addTag: openTagPicker()
        case .moveToBin: requestDelete(targets)
        case .putBack: Task { await apply(.restore, to: targets) }
        case .selectAllItems: selectAll()
        case .toggleInfo: infoPanelShown.toggle()
        case .emptyBin: requestEmptyBin()
        case .closeItem: closeItem()
        case .saveAsView: nameSheet = .saveAsView
        case .deleteView: requestDeleteView()
        case .newCollection: nameSheet = .newCollection
        case .renameCollection: Task { await openRenameCollection() }
        case .deleteCollection: requestDeleteCollection()
        case .changeType:
            if let id = targets.first { changeTypeTarget = ChangeTypeTarget(itemID: id) }
        case .addWebAddress: nameSheet = .addWebAddress
        default: break
        }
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
        guard let id = targets.first, let url = appLink(of: id) else {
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
        if let open = navigation.openItemID, ids == [open] {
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
        return TagPickerModel(
            ids: ids, carriers: carriers, use: tags, unsaved: services.unsavedText,
            setTag: { [weak self] tag, on in
                guard let self else { return TagChange(kept: [], problem: nil) }
                return on ? await self.addTag(tag, to: ids) : await self.removeTag(tag, from: ids)
            })
    }

    /// Adds a tag to `ids`, or to the targets, then reads the tags again.
    ///
    /// A name Marfa would refuse is not sent. When some items do not take the tag, a notice says so as well.
    @discardableResult
    func addTag(_ name: String, to ids: [String]? = nil) async -> TagChange {
        let tag = TagName.cleaned(name)
        guard !tag.isEmpty else { return TagChange(kept: [], problem: nil) }
        if let problem = TagName.problem(with: tag) { return TagChange(kept: [], problem: Words.tagProblem(problem)) }
        return await changeTag(.addTag(tag), on: ids ?? targets)
    }

    /// Takes a tag off `ids`, then reads the tags again.
    @discardableResult
    func removeTag(_ name: String, from ids: [String]) async -> TagChange {
        await changeTag(.removeTag(name), on: ids)
    }

    private func changeTag(_ action: ItemAction, on ids: [String]) async -> TagChange {
        guard !ids.isEmpty else { return TagChange(kept: [], problem: Words.nothingSelected) }
        let result = await backend.apply(action, to: ids)
        let failed = Set(result.failures.map(\.id))
        let kept = ids.filter { !failed.contains($0) }
        let problem = result.failures.first.map {
            Words.failure($0.reason, count: result.failures.count, of: ids.count)
        }
        guard !kept.isEmpty else { return TagChange(kept: [], problem: problem) }
        report(result, of: action, on: ids)
        await refreshTags()
        return TagChange(kept: kept, problem: problem)
    }

    /// The model of a small sheet, with what saving it does.
    func nameSheetModel(for kind: NameSheetKind) -> NameSheetModel {
        let save: @MainActor (String, String) async -> String?
        switch kind {
        case .saveAsView: save = { [weak self] text, key in await self?.saveAsView(titled: text, key: key) }
        case .newCollection: save = { [weak self] text, _ in await self?.createCollection(titled: text) }
        case .renameCollection(let id, _, let version):
            save = { [weak self] text, _ in await self?.renameCollection(id, to: text, at: version) }
        case .addWebAddress: save = { [weak self] text, _ in await self?.addWebAddress(text) }
        }
        return NameSheetModel(kind, unsaved: services.unsavedText, save: save) { [weak self] in self?.nameSheet = nil }
    }

    /// Runs the command a command list entry stands for, or goes to the place it stands for.
    func run(_ entry: CommandListEntry) {
        commandListShown = false
        switch entry.kind {
        case .command(let command): perform(command)
        case .place(let place): go(to: place)
        }
    }
}
