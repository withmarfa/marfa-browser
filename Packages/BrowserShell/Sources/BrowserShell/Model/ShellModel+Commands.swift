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
        if Self.findCommands.contains(command) { return findTarget.page != nil }
        if let enabled = fileCommands.isEnabled(command) { return enabled }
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
        case .moveToBin: return hasTargets && (place != .bin || marfa.link.canAskServer)
        case .restore: return hasTargets && place == .bin
        case .emptyBin: return place == .bin && marfa.link.canAskServer && (page.listing?.count ?? 0) > 0
        case .showAsList, .showAsGallery: return page.listing != nil
        case .toggleArchived: return page.listing != nil && place != .bin
        case .toggleInfo: return navigation.openItemID != nil
        case .closeItem: return navigation.openItemID != nil || sheets.newItem != nil
        case .newItem, .quickAdd, .addFiles, .newCollection, .newView, .addWebAddress: return true
        case .saveAsView: return page.canSaveAsView
        case .deleteView: return page.viewID != nil && marfa.link.canAskServer
        case .renameCollection: return page.collectionID != nil
        case .deleteCollection: return page.collectionID != nil
        case .changeType: return single && place != .bin
        default: return true
        }
    }

    /// Runs the command, if it can run now.
    func perform(_ command: BrowserCommand) {
        guard isEnabled(command) else { return }
        if handOverFromItemWindow(command) || fileCommands.perform(command) { return }
        switch command {
        case .back: back()
        case .forward: forward()
        case .searchItems: openPalette(.items)
        case .newItem: newItem()
        case .quickAdd: showQuickAdd()
        case .addFiles: sheets.chooseFilesToAdd()
        case .searchCommands: openPalette(.commands)
        case .goHome: go(to: .home)
        case .goAllItems: go(to: .allItems)
        case .goLibrary: go(to: .library)
        case .goFeed: go(to: .feed)
        case .goBin: go(to: .bin)
        case .goViews: choose(.views)
        case .goCollections: choose(.collections)
        case .showAsList: page.display = .list
        case .showAsGallery: page.display = .gallery
        case .toggleArchived:
            var changed = page.narrowing
            changed.archived = page.narrowing.archived == .show ? .hide : .show
            page.setNarrowing(changed)
        case .openItem:
            if let id = singleTarget { if page.selection.isEmpty { open(id) } else { openListed(id) } }
        case .openInNewWindow:
            if let id = singleTarget { open(id, as: .ownWindow) }
        case .quickLook:
            if let id = singleTarget { Task { await quickLook(id) } }
        case .copyLink: copyLink()
        case .keepInLibrary: applyToTargets(.setTier(.library))
        case .moveToFeed: applyToTargets(.setTier(.feed))
        case .archive: applyToTargets(.archive)
        case .unarchive: applyToTargets(.unarchive)
        case .addTag: sheets.openTagPicker()
        case .moveToBin: requestDelete(targets)
        case .restore: applyToTargets(.restore)
        case .toggleInfo: sheets.infoPanelShown.toggle()
        case .emptyBin: deletes.requestEmptyBin()
        case .closeItem: closeItem()
        case .saveAsView: sheets.nameSheet = .saveAsView
        case .newView: sheets.nameSheet = .newView
        case .deleteView: requestDeleteView()
        case .newCollection: sheets.nameSheet = .newCollection
        case .renameCollection: Task { await sheets.openRenameCollection() }
        case .deleteCollection: requestDeleteCollection()
        case .changeType:
            if let id = singleTarget { sheets.changeTypeTarget = ChangeTypeTarget(itemID: id) }
        case .addWebAddress: sheets.nameSheet = .addWebAddress
        case .find: findTarget.page?.showFind()
        case .findNext: findTarget.page?.findNext()
        case .findPrevious: findTarget.page?.findPrevious()
        default: break
        }
    }

    /// The commands that act on the page that shows in this window, whatever window it is.
    private static let findCommands: Set<BrowserCommand> = [.find, .findNext, .findPrevious]

    /// Applies `action` to the items chosen now, which are fixed before the task starts.
    private func applyToTargets(_ action: ItemAction) {
        let ids = targets
        Task { await apply(action, to: ids) }
    }

    /// Does what the person chose from the More menu of a change set aside, which the row `rowID` stands for.
    func act(on rowID: String, choice: String) async {
        guard let id = StatusRows.setAsideID(of: rowID) else { return }
        switch choice {
        case StatusRows.Choice.tryAgain: await marfa.setAside.retry(id)
        case StatusRows.Choice.copyValue:
            if let text = marfa.setAside.copyText(of: id) { Pasteboard.copy(text) }
        case StatusRows.Choice.discard: marfa.setAside.discard(id)
        case StatusRows.Choice.open:
            if let item = marfa.setAside.items.first(where: { $0.id == id }) { open(item.draft.itemID) }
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
            showProblem(Words.noLink.string)
            return
        }
        Pasteboard.copy(url.absoluteString)
        showNotice(Words.linkCopied.string)
    }
}
