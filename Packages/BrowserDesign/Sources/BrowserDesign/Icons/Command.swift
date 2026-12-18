import SwiftUI

/// Every command the app shows in more than one place, with its one name, symbol and role.
///
/// A menu, the selection bar and any other part that draws a command takes its symbol and role from here, so the
/// command looks the same everywhere. A destructive command takes the system's destructive role, which each part draws; it is
/// never a color of the part's own. A destructive command's symbol is the bin's.
public enum Command: CaseIterable, Sendable {
    case open, openBesideTheList, openInNewWindow
    case addToFavorites, removeFromFavorites
    case moveToLibrary, moveToFeed
    case addTag, addLink, copyLink, addToCollection, changeType
    case showVersions, archive, unarchive, restore
    case moveToBin, delete, deleteView, remove, emptyBin
    case newItem, quickAdd, newCollection, addFiles
    case home, items, views, collections, bin, yourMarfa
    case syncNow, editView, rename, newView, saveAsView, editHome

    /// The command's words.
    public var words: Words {
        switch self {
        case .open: .open
        case .openBesideTheList: .openBesideTheList
        case .openInNewWindow: .openInNewWindow
        case .addToFavorites: .addToFavorites
        case .removeFromFavorites: .removeFromFavorites
        case .moveToLibrary: .moveToLibrary
        case .moveToFeed: .moveToFeed
        case .addTag: .addTagCommand
        case .addLink: .addLinkCommand
        case .copyLink: .copyLink
        case .addToCollection: .addToCollection
        case .changeType: .changeTypeCommand
        case .showVersions: .showVersions
        case .archive: .archive
        case .unarchive: .unarchive
        case .restore: .restore
        case .moveToBin: .moveToBin
        case .delete: .delete
        case .deleteView: .deleteViewCommand
        case .remove: .remove
        case .emptyBin: .emptyBin
        case .newItem: .newItem
        case .quickAdd: .quickAdd
        case .newCollection: .newCollectionCommand
        case .addFiles: .addFilesCommand
        case .home: .home
        case .items: .items
        case .views: .views
        case .collections: .collections
        case .bin: .bin
        case .yourMarfa: .yourMarfa
        case .syncNow: .syncNow
        case .editView: .editViewCommand
        case .rename: .renameCommand
        case .newView: .newViewCommand
        case .saveAsView: .saveAsViewCommand
        case .editHome: .editHome
        }
    }

    /// The command's symbol.
    public var symbol: Symbol {
        switch self {
        case .open: .external
        case .openBesideTheList: .sidebarTrailing
        case .openInNewWindow: .newWindow
        case .addToFavorites, .removeFromFavorites: .star
        case .moveToLibrary: .library
        case .moveToFeed: .feed
        case .addTag: .tag
        case .addLink, .copyLink: .link
        case .addToCollection, .newCollection, .collections: .collection
        case .changeType: .types
        case .showVersions: .history
        case .archive, .unarchive: .archive
        case .restore: .undo
        case .moveToBin, .delete, .deleteView, .remove, .emptyBin, .bin: .bin
        case .newItem: .plus
        case .quickAdd: .bolt
        case .addFiles: .upload
        case .home: .home
        case .items: .list
        case .views, .newView, .saveAsView: .view
        case .yourMarfa: .gear
        case .syncNow: .sync
        case .editView, .editHome: .edit
        case .rename: .rename
        }
    }

    /// Whether the command deletes or removes, and so takes the destructive role.
    public var isDestructive: Bool {
        switch self {
        case .moveToBin, .delete, .deleteView, .remove, .emptyBin: true
        default: false
        }
    }

    /// The button role the system draws the command in.
    public var role: ButtonRole? { isDestructive ? .destructive : nil }
}

/// A command as an item of a menu: its words and its symbol, in the system's destructive role when it is one.
public struct CommandItem: View {
    private let command: Command
    private let action: @MainActor () -> Void

    /// Creates a menu item.
    ///
    /// - Parameters:
    ///   - command: The command.
    ///   - action: What the command does.
    public init(_ command: Command, action: @escaping @MainActor () -> Void) {
        self.command = command
        self.action = action
    }

    public var body: some View {
        Button(role: command.role, action: action) {
            Label(command.words, symbol: command.symbol)
        }
    }
}
