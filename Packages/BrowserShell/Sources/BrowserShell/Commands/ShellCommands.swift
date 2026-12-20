import BrowserCore
import BrowserDesign
import Foundation

extension BrowserCommand {
    /// The down arrow as a menu's key equivalent names it.
    static let downArrow: Character = "\u{F701}"

    /// Opens the palette on commands, or switches the open palette to commands.
    public static let searchCommands = BrowserCommand(
        id: "search.commands", title: Words.commandSearchCommands.string,
        defaultShortcut: CommandShortcut("k"), menu: .go)

    /// Shows Quick Add, which makes an item in one line.
    public static let quickAdd = BrowserCommand(
        id: "item.quick-add", title: DesignWords.quickAdd.string,
        defaultShortcut: CommandShortcut("n", [.command, .shift]), menu: .file)
    /// Shows the Mac's file chooser, then the dialog that adds the chosen files.
    public static let addFiles = BrowserCommand(
        id: "item.add-files", title: DesignWords.addFilesCommand.string, defaultShortcut: CommandShortcut("o"),
        menu: .file)

    public static let goHome = BrowserCommand(
        id: "go.home", title: Words.home.string, defaultShortcut: CommandShortcut("1"),
        menu: .go)
    public static let goAllItems = BrowserCommand(
        id: "go.all-items", title: Words.allItems.string,
        defaultShortcut: CommandShortcut("2"), menu: .go)
    public static let goLibrary = BrowserCommand(
        id: "go.library", title: Words.library.string, defaultShortcut: CommandShortcut("3"),
        menu: .go)
    public static let goFeed = BrowserCommand(
        id: "go.feed", title: Words.feed.string, defaultShortcut: CommandShortcut("4"),
        menu: .go)
    public static let goBin = BrowserCommand(
        id: "go.bin", title: Words.bin.string, defaultShortcut: CommandShortcut("5"),
        menu: .go)
    /// Goes to the first saved view, or to Views while there is none, as the bar's Views does.
    public static let goViews = BrowserCommand(
        id: "go.views", title: DesignWords.views.string, defaultShortcut: CommandShortcut("6"), menu: .go)
    public static let goCollections = BrowserCommand(
        id: "go.collections", title: DesignWords.collections.string, defaultShortcut: CommandShortcut("7"),
        menu: .go)

    public static let showAsList = BrowserCommand(
        id: "view.list", title: Words.commandAsList.string,
        defaultShortcut: CommandShortcut("1", [.command, .option]), menu: .view)
    public static let showAsGallery = BrowserCommand(
        id: "view.gallery", title: Words.commandAsGallery.string,
        defaultShortcut: CommandShortcut("2", [.command, .option]), menu: .view)
    public static let toggleArchived = BrowserCommand(
        id: "view.archived", title: Words.commandShowArchivedItems.string,
        defaultShortcut: CommandShortcut(".", [.command, .shift]), menu: .view)

    public static let openItem = BrowserCommand(
        id: "item.open", title: Words.commandOpen.string,
        defaultShortcut: CommandShortcut(Self.downArrow), menu: .file)
    public static let quickLook = BrowserCommand(
        id: "item.quick-look", title: Words.commandQuickLook.string,
        defaultShortcut: CommandShortcut("y"), menu: .file)
    /// Opens a copy of the open item's file in another app.
    ///
    /// In a menu it lists the apps; from the palette or a shortcut it asks which.
    public static let openWith = BrowserCommand(id: "item.open-with", title: Words.openWith.string, menu: .file)
    public static let saveCopy = BrowserCommand(
        id: "item.save-copy", title: Words.saveCopy.string, defaultShortcut: CommandShortcut("s", [.command, .shift]),
        menu: .file)
    public static let print = BrowserCommand(
        id: "item.print", title: Words.print.string, defaultShortcut: CommandShortcut("p"), menu: .file)
    public static let copyLink = BrowserCommand(
        id: "item.copy-link", title: DesignWords.copyLink.string,
        defaultShortcut: CommandShortcut("c", [.command, .option, .shift]), menu: .file)
    public static let keepInLibrary = BrowserCommand(
        id: "item.keep", title: Words.commandMoveToLibrary.string,
        defaultShortcut: CommandShortcut("l", [.command, .option]), menu: .file)
    public static let moveToFeed = BrowserCommand(
        id: "item.move-to-feed", title: Words.commandMoveToFeed.string,
        defaultShortcut: CommandShortcut("f", [.command, .option, .shift]), menu: .file)
    public static let archive = BrowserCommand(
        id: "item.archive", title: Words.commandArchive.string,
        defaultShortcut: CommandShortcut("e"), menu: .file)
    public static let unarchive = BrowserCommand(
        id: "item.unarchive", title: Words.commandUnarchive.string,
        defaultShortcut: CommandShortcut("e", [.command, .shift]), menu: .file)
    public static let addTag = BrowserCommand(
        id: "item.add-tag", title: DesignWords.addTagCommand.string,
        defaultShortcut: CommandShortcut("t", [.command, .shift]), menu: .file)
    public static let moveToBin = BrowserCommand(
        id: "item.delete", title: DesignWords.moveToBin.string,
        defaultShortcut: CommandShortcut("\u{7F}"), menu: .file)
    public static let restore = BrowserCommand(
        id: "item.put-back", title: DesignWords.restore.string,
        defaultShortcut: CommandShortcut("\u{7F}", [.command, .option]), menu: .file)
    public static let toggleInfo = BrowserCommand(
        id: "item.info", title: Words.commandShowProperties.string,
        defaultShortcut: CommandShortcut("i"), menu: .view)
    public static let emptyBin = BrowserCommand(
        id: "bin.empty", title: Words.commandEmptyBin.string, menu: .file)
    public static let newView = BrowserCommand(
        id: "view.new", title: DesignWords.newViewCommand.string, menu: .view)
    public static let saveAsView = BrowserCommand(
        id: "view.save", title: DesignWords.saveAsViewCommand.string, menu: .view)
    public static let deleteView = BrowserCommand(
        id: "view.delete", title: DesignWords.deleteViewCommand.string, menu: .view)
    public static let newCollection = BrowserCommand(
        id: "collection.new", title: DesignWords.newCollectionCommand.string, menu: .file)
    public static let renameCollection = BrowserCommand(
        id: "collection.rename", title: Words.commandRenameCollection.string, menu: .file)
    public static let deleteCollection = BrowserCommand(
        id: "collection.delete", title: Words.commandDeleteCollection.string, menu: .file)
    public static let changeType = BrowserCommand(
        id: "item.change-type", title: DesignWords.changeTypeCommand.string, menu: .file)
    public static let addWebAddress = BrowserCommand(
        id: "item.add-web-address", title: Words.commandAddWebAddress.string, menu: .file)
    public static let closeItem = BrowserCommand(
        id: "item.close", title: Words.commandCloseItem.string,
        defaultShortcut: CommandShortcut("w", [.command, .shift]), menu: .go)

    /// Shows the find bar of the page that shows, in a note or a PDF.
    public static let find = BrowserCommand(
        id: "find", title: Words.commandFind.string, defaultShortcut: CommandShortcut("f"),
        menu: .edit)
    public static let findNext = BrowserCommand(
        id: "find.next", title: Words.commandFindNext.string, defaultShortcut: CommandShortcut("g"),
        menu: .edit)
    public static let findPrevious = BrowserCommand(
        id: "find.previous", title: Words.commandFindPrevious.string,
        defaultShortcut: CommandShortcut("g", [.command, .shift]), menu: .edit)
}

extension BrowserShell {
    /// The commands the shell adds to the foundation's.
    ///
    /// The app lists them with every package's commands, and the menus and the palette read them from there.
    public static let commands: [BrowserCommand] = [
        .searchCommands, .quickAdd, .addFiles, .goHome, .goAllItems, .goLibrary, .goFeed, .goBin, .goViews,
        .goCollections, .showAsList, .showAsGallery,
        .toggleArchived, .openItem, .quickLook, .openWith, .saveCopy, .print, .copyLink, .keepInLibrary, .moveToFeed,
        .archive, .unarchive, .addTag,
        .moveToBin, .restore, .toggleInfo, .emptyBin, .closeItem, .newView, .saveAsView,
        .deleteView, .newCollection, .renameCollection, .deleteCollection, .changeType, .addWebAddress, .find,
        .findNext,
        .findPrevious,
    ]

    /// Whether the command's shortcut is live only while the list has focus.
    ///
    /// It holds, whatever shortcut the person gave them, for the commands that delete and for Open, whose ⌘↓ moves to
    /// the end of the text in a text field.
    static func needsListFocus(_ command: BrowserCommand) -> Bool {
        [BrowserCommand.moveToBin.id, BrowserCommand.restore.id, BrowserCommand.openItem.id].contains(command.id)
    }

    /// The commands that change items.
    static let itemChanges: [BrowserCommand] = [
        .keepInLibrary, .moveToFeed, .archive, .unarchive, .addTag, .moveToBin, .restore, .emptyBin, .newItem,
        .newView, .deleteView, .deleteCollection, .changeType, .addWebAddress, .newCollection,
    ]

    /// Whether a shortcut held down runs the command once, and not again for each repeat of the key.
    ///
    /// A command that changes items acts on what is selected when it runs, and the selection moves on after a delete, so
    /// a repeat would change an item the person never chose.
    static func runsOncePerPress(_ command: BrowserCommand) -> Bool {
        itemChanges.contains { $0.id == command.id }
    }
}
