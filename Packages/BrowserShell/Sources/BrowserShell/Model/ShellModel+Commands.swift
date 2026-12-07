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
        case .openInNewWindow: return single
        case .quickLook: return single
        case .copyLink: return single
        case .keepInLibrary, .moveToFeed, .addTag: return hasTargets && place != .bin
        case .archive: return hasTargets && place != .bin
        case .unarchive: return hasTargets && place != .bin
        case .moveToBin: return hasTargets && (place != .bin || link.canAskServer)
        case .putBack: return hasTargets && place == .bin
        case .emptyBin: return place == .bin && link.canAskServer && overview.completeness == .complete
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
        case .addTag: nameSheet = .addTag(count: targets.count)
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

    /// Puts the link of the one selected or open item on the pasteboard, as the app's link.
    func copyLink() {
        guard let id = targets.first, let url = appLink(of: id) else {
            showProblem(Words.noLink)
            return
        }
        Pasteboard.copy(url.absoluteString)
        showNotice(Words.linkCopied)
    }

    /// Adds a tag to the targets, then reads the tags again.
    ///
    /// When no item takes the tag, it gives the reason and says nothing else, for the sheet that asked to show. When some
    /// do, it says so in a notice.
    @discardableResult
    func addTag(_ name: String) async -> String? {
        let tag = NameSheetKind.cleaned(name)
        guard !tag.isEmpty else { return nil }
        let ids = targets
        guard !ids.isEmpty else { return Words.nothingSelected }
        let result = await backend.apply(.addTag(tag), to: ids)
        if let first = result.failures.first, result.failures.count == ids.count {
            return Words.failure(first.reason, count: ids.count, of: ids.count)
        }
        report(result, of: .addTag(tag), on: ids)
        await refreshTags()
        return nil
    }

    /// The model of a small sheet, with what saving it does.
    func nameSheetModel(for kind: NameSheetKind) -> NameSheetModel {
        let save: @MainActor (String, String) async -> String?
        switch kind {
        case .addTag: save = { [weak self] text, _ in await self?.addTag(text) }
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
