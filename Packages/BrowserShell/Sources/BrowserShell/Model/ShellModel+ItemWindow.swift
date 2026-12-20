import BrowserCore
import Marfa

/// The item an item's own window is for, and what the window can do beyond its model.
struct WindowItem {
    let id: String
    /// Follows the item, so a command reads where it stands.
    let watcher: ItemWatcher
    /// Closes the window.
    var close: @MainActor () -> Void = {}
    /// Brings a browser window forward, opening one when there is none.
    var bringBrowserForward: @MainActor () -> Void = {}
}

extension ShellModel {
    /// The commands an item's own window hands to a browser window, which has the page, the lists and the places.
    private static let handedToBrowser: Set<BrowserCommand> = [
        .newItem, .quickAdd, .addFiles, .newCollection, .newView, .addWebAddress, .searchItems, .searchCommands,
        .goHome,
        .goAllItems, .goLibrary, .goFeed, .goBin, .goViews, .goCollections,
    ]

    /// Whether `command` can run in the item's own window, where the item commands act on the item it shows.
    func isEnabled(_ command: BrowserCommand, inWindowOf item: WindowItem) -> Bool {
        if Self.handedToBrowser.contains(command) { return true }
        guard let row = item.watcher.row else { return command == .closeItem }
        return Self.allows(command, for: row)
    }

    /// Whether `command` applies to the item `row` in the state it is in, wherever the item is shown.
    ///
    /// An item in the Bin can only be restored or deleted for good: the rest are not offered for it.
    static func allows(_ command: BrowserCommand, for row: ItemRow) -> Bool {
        let inBin = row.state == .trashed
        switch command {
        case .copyLink, .toggleInfo, .closeItem: return true
        case .keepInLibrary: return !inBin && row.tier != .library
        case .moveToFeed: return !inBin && row.tier != .feed
        case .archive: return row.state == .active
        case .unarchive: return row.state == .archived
        case .addTag, .changeType, .moveToBin: return !inBin
        case .restore: return inBin
        default: return false
        }
    }

    /// Hands `command` to a browser window and brings it forward, if the item's own window cannot run it.
    ///
    /// - Returns: Whether it was handed over.
    func handOverFromItemWindow(_ command: BrowserCommand) -> Bool {
        guard let windowItem, Self.handedToBrowser.contains(command) else { return false }
        navigation.askToRun(command)
        windowItem.bringBrowserForward()
        return true
    }

    /// Opens the item `id` from an item's own window, as `opening` or the person's setting says.
    ///
    /// In its own window it opens a window of its own. Beside the list or in the full pane, a browser window of this
    /// Marfa shows it and comes forward: this window never moves the navigation the browser windows share. The window's
    /// own item opens nowhere.
    func openFromItemWindow(_ id: String, as opening: ItemOpening?, in windowItem: WindowItem) {
        guard id != windowItem.id else { return }
        switch opening ?? services.preferences.itemOpening {
        case .ownWindow:
            marfa.recent.record(id)
            pendingWindow = ItemWindowValue(instanceID: instanceID, itemID: id)
        case let shown:
            navigation.open(id, as: shown)
            windowItem.bringBrowserForward()
        }
    }
}
