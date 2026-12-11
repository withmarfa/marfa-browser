import BrowserCore
import BrowserDesign
import Foundation

extension BrowserCommand {
    /// The down arrow as a menu's key equivalent names it.
    static let downArrow: Character = "\u{F701}"

    /// Opens the palette on commands, or switches the open palette to commands.
    public static let searchCommands = BrowserCommand(
        id: "search.commands", title: String(localized: "Search Commands", bundle: .module),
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
        id: "go.home", title: String(localized: "Home", bundle: .module), defaultShortcut: CommandShortcut("1"),
        menu: .go)
    public static let goAllItems = BrowserCommand(
        id: "go.all-items", title: String(localized: "All Items", bundle: .module),
        defaultShortcut: CommandShortcut("2"), menu: .go)
    public static let goLibrary = BrowserCommand(
        id: "go.library", title: String(localized: "Library", bundle: .module), defaultShortcut: CommandShortcut("3"),
        menu: .go)
    public static let goFeed = BrowserCommand(
        id: "go.feed", title: String(localized: "Feed", bundle: .module), defaultShortcut: CommandShortcut("4"),
        menu: .go)
    public static let goBin = BrowserCommand(
        id: "go.bin", title: String(localized: "Bin", bundle: .module), defaultShortcut: CommandShortcut("5"),
        menu: .go)

    public static let showAsList = BrowserCommand(
        id: "view.list", title: String(localized: "as List", bundle: .module),
        defaultShortcut: CommandShortcut("1", [.command, .option]), menu: .view)
    public static let showAsGallery = BrowserCommand(
        id: "view.gallery", title: String(localized: "as Gallery", bundle: .module),
        defaultShortcut: CommandShortcut("2", [.command, .option]), menu: .view)
    public static let toggleArchived = BrowserCommand(
        id: "view.archived", title: String(localized: "Show Archived Items", bundle: .module),
        defaultShortcut: CommandShortcut(".", [.command, .shift]), menu: .view)

    public static let openItem = BrowserCommand(
        id: "item.open", title: String(localized: "Open", bundle: .module),
        defaultShortcut: CommandShortcut(Self.downArrow), menu: .file)
    public static let quickLook = BrowserCommand(
        id: "item.quick-look", title: String(localized: "Quick Look", bundle: .module),
        defaultShortcut: CommandShortcut("y"), menu: .file)
    /// Opens a copy of the open item's file in another app.
    ///
    /// In a menu it lists the apps; from the palette or a shortcut it asks which.
    public static let openWith = BrowserCommand(id: "item.open-with", title: ItemWords.openWith, menu: .file)
    public static let saveCopy = BrowserCommand(
        id: "item.save-copy", title: ItemWords.saveCopy, defaultShortcut: CommandShortcut("s", [.command, .shift]),
        menu: .file)
    public static let print = BrowserCommand(
        id: "item.print", title: ItemWords.print, defaultShortcut: CommandShortcut("p"), menu: .file)
    public static let copyLink = BrowserCommand(
        id: "item.copy-link", title: DesignWords.copyLink.string,
        defaultShortcut: CommandShortcut("c", [.command, .option, .shift]), menu: .file)
    public static let keepInLibrary = BrowserCommand(
        id: "item.keep", title: String(localized: "Move to Library", bundle: .module),
        defaultShortcut: CommandShortcut("l", [.command, .option]), menu: .file)
    public static let moveToFeed = BrowserCommand(
        id: "item.move-to-feed", title: String(localized: "Move to Feed", bundle: .module),
        defaultShortcut: CommandShortcut("f", [.command, .option, .shift]), menu: .file)
    public static let archive = BrowserCommand(
        id: "item.archive", title: String(localized: "Archive", bundle: .module),
        defaultShortcut: CommandShortcut("e"), menu: .file)
    public static let unarchive = BrowserCommand(
        id: "item.unarchive", title: String(localized: "Unarchive", bundle: .module),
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
        id: "item.info", title: String(localized: "Show Properties", bundle: .module),
        defaultShortcut: CommandShortcut("i"), menu: .view)
    public static let emptyBin = BrowserCommand(
        id: "bin.empty", title: String(localized: "Empty Bin", bundle: .module), menu: .file)
    public static let saveAsView = BrowserCommand(
        id: "view.save", title: DesignWords.saveAsViewCommand.string, menu: .view)
    public static let deleteView = BrowserCommand(
        id: "view.delete", title: DesignWords.deleteViewCommand.string, menu: .view)
    public static let newCollection = BrowserCommand(
        id: "collection.new", title: DesignWords.newCollectionCommand.string, menu: .file)
    public static let renameCollection = BrowserCommand(
        id: "collection.rename", title: String(localized: "Rename Collection…", bundle: .module), menu: .file)
    public static let deleteCollection = BrowserCommand(
        id: "collection.delete", title: String(localized: "Delete Collection…", bundle: .module), menu: .file)
    public static let changeType = BrowserCommand(
        id: "item.change-type", title: DesignWords.changeTypeCommand.string, menu: .file)
    public static let addWebAddress = BrowserCommand(
        id: "item.add-web-address", title: String(localized: "Add Web Address…", bundle: .module), menu: .file)
    public static let closeItem = BrowserCommand(
        id: "item.close", title: String(localized: "Close Item", bundle: .module),
        defaultShortcut: CommandShortcut("w", [.command, .shift]), menu: .go)

    /// Shows the find bar of the page that shows, in a note or a PDF.
    public static let find = BrowserCommand(
        id: "find", title: String(localized: "Find…", bundle: .module), defaultShortcut: CommandShortcut("f"),
        menu: .edit)
    public static let findNext = BrowserCommand(
        id: "find.next", title: String(localized: "Find Next", bundle: .module), defaultShortcut: CommandShortcut("g"),
        menu: .edit)
    public static let findPrevious = BrowserCommand(
        id: "find.previous", title: String(localized: "Find Previous", bundle: .module),
        defaultShortcut: CommandShortcut("g", [.command, .shift]), menu: .edit)
}

extension BrowserShell {
    /// The commands the shell adds to the foundation's.
    ///
    /// The app lists them with every package's commands, and the menus and the palette read them from there.
    public static let commands: [BrowserCommand] = [
        .searchCommands, .quickAdd, .addFiles, .goHome, .goAllItems, .goLibrary, .goFeed, .goBin, .showAsList,
        .showAsGallery,
        .toggleArchived, .openItem, .quickLook, .openWith, .saveCopy, .print, .copyLink, .keepInLibrary, .moveToFeed,
        .archive, .unarchive, .addTag,
        .moveToBin, .restore, .toggleInfo, .emptyBin, .closeItem, .saveAsView, .deleteView,
        .newCollection, .renameCollection, .deleteCollection, .changeType, .addWebAddress, .find, .findNext,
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
        .deleteView, .deleteCollection, .changeType, .addWebAddress, .newCollection,
    ]

    /// Whether a shortcut held down runs the command once, and not again for each repeat of the key.
    ///
    /// A command that changes items acts on what is selected when it runs, and the selection moves on after a delete, so
    /// a repeat would change an item the person never chose.
    static func runsOncePerPress(_ command: BrowserCommand) -> Bool {
        itemChanges.contains { $0.id == command.id }
    }
}
