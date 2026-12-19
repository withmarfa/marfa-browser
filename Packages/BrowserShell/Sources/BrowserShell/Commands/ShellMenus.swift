import BrowserCore
import BrowserDesign
import SwiftUI

/// The window the menu bar acts on.
private struct ShellModelKey: FocusedValueKey {
    typealias Value = ShellModel
}

/// Whether the list of items has the keyboard focus.
///
/// A list publishes `true` with `focusedValue`, so the value is there only while the focus is in the list.
private struct ListFocusKey: FocusedValueKey {
    typealias Value = Bool
}

extension FocusedValues {
    var shell: ShellModel? {
        get { self[ShellModelKey.self] }
        set { self[ShellModelKey.self] = newValue }
    }

    var shellListHasFocus: Bool? {
        get { self[ListFocusKey.self] }
        set { self[ListFocusKey.self] = newValue }
    }
}

/// The menu bar's items for the shell's commands.
///
/// Every command a toolbar button or the palette offers is here too, because a person may hide either. Each item
/// reads its words and shortcut from the catalog, so the Shortcuts settings pane can change them later.
public struct ShellCommands: Commands {
    private let catalog: CommandCatalog
    private let bindings: ShortcutBindings
    private let closeMarfa: CloseMarfa?
    private let menuIcons: MenuIcons
    private let noWindow: NoWindowCommands?
    @FocusedValue(\.shell) private var shell
    @FocusedValue(\.shellListHasFocus) private var listHasFocus
    @State private var undoMenu = UndoMenu()

    /// The app's own command that closes the open Marfa, shown at the end of the File menu's group.
    public struct CloseMarfa {
        let isEnabled: Bool
        let action: @MainActor () -> Void

        public init(isEnabled: Bool, action: @escaping @MainActor () -> Void) {
            self.isEnabled = isEnabled
            self.action = action
        }
    }

    /// - Parameters:
    ///   - closeMarfa: The app's command that closes the open Marfa. It sits in the group this replaces, because a group
    ///     the app adds beside it does not show.
    ///   - menuIcons: Whether the items show their symbols, which Settings > Appearance > Menu style sets. The menu bar's
    ///     `Commands` have no window to read it from, so the app passes the choice the windows' menus follow.
    ///   - noWindow: What the commands do with no browser window to act on, and the Window menu's item that shows the
    ///     browser window.
    public init(
        catalog: CommandCatalog, bindings: ShortcutBindings = ShortcutBindings(), closeMarfa: CloseMarfa? = nil,
        menuIcons: MenuIcons = .shown, noWindow: NoWindowCommands? = nil
    ) {
        self.catalog = catalog
        self.bindings = bindings
        self.closeMarfa = closeMarfa
        self.menuIcons = menuIcons
        self.noWindow = noWindow
    }

    /// The File menu's commands, in the groups a divider sets apart.
    static let fileSections: [[BrowserCommand]] = [
        [.newItem, .quickAdd, .addFiles],
        [.openItem, .openInNewWindow, .openWith, .quickLook],
        [.copyLink, .keepInLibrary, .moveToFeed, .addTag, .changeType],
        [.newCollection, .renameCollection, .deleteCollection, .addWebAddress],
        [.archive, .unarchive, .moveToBin, .restore, .emptyBin],
        [.saveCopy, .print],
    ]

    /// The commands of the Edit menu's Find submenu, which act on the page that shows.
    static let editSections: [[BrowserCommand]] = [
        [.find, .findNext, .findPrevious]
    ]

    /// The commands the View menu adds, in the groups a divider sets apart, before Enter Full Screen.
    static let viewSections: [[BrowserCommand]] = [
        [.showAsList, .showAsGallery, .toggleArchived],
        [.newView, .saveAsView, .deleteView],
        [.toggleInfo],
    ]

    /// The Go menu's commands, in the groups a divider sets apart.
    static let goSections: [[BrowserCommand]] = [
        [.back, .forward, .closeItem],
        [.goHome, .goAllItems, .goLibrary, .goFeed, .goBin, .goViews, .goCollections],
        [.searchItems, .searchCommands],
    ]

    /// The symbol a menu bar item shows, or `nil` where the menus show names only.
    ///
    /// It follows the choice the context menus follow (`menuItemIcons(_:)`), and all the items of a menu have a symbol
    /// or none.
    static func symbol(of command: BrowserCommand, icons: MenuIcons) -> Symbol? {
        icons == .shown ? PaletteCommands.knownSymbol(of: command) : nil
    }

    /// The symbol of Close Marfa, which the app adds to the File menu, or `nil` where the menus show names only.
    static func closeMarfaSymbol(icons: MenuIcons) -> Symbol? {
        icons == .shown ? .close : nil
    }

    public var body: some Commands {
        CommandGroup(replacing: .undoRedo) {
            undoItems
        }
        CommandGroup(after: .pasteboard) {
            Divider()
            Menu(Words.findMenu.string) {
                sections(Self.editSections)
            }
        }
        CommandGroup(replacing: .newItem) {
            sections(Self.fileSections)
            if let closeMarfa {
                Divider()
                menuItem(Words.closeMarfa.string, symbol: Self.closeMarfaSymbol(icons: menuIcons)) {
                    closeMarfa.action()
                }
                .disabled(!closeMarfa.isEnabled)
            }
        }
        // The View menu has nothing of the system's above these, and Enter Full Screen under them.
        CommandGroup(after: .sidebar) {
            sections(Self.viewSections)
            Divider()
        }
        CommandMenu(Words.goMenu.string) {
            sections(Self.goSections)
        }
        if let noWindow {
            CommandGroup(before: .windowList) {
                Button(noWindow.windowTitle) { noWindow.show() }
                    .keyboardShortcut("0")
                Divider()
            }
        }
    }

    /// Edit > Undo and Redo: the text's own while text holds the keyboard, and the item actions' otherwise.
    @ViewBuilder private var undoItems: some View {
        let _ = undoMenu.revision
        let _ = { undoMenu.model = shell }()
        let routing = undoMenu.routing(for: shell)
        Button(routing.undoTitle) { undoMenu.routing(for: shell).undo() }
            .keyboardShortcut("z", modifiers: .command)
            .disabled(!routing.canUndo)
        Button(routing.redoTitle) { undoMenu.routing(for: shell).redo() }
            .keyboardShortcut("z", modifiers: [.command, .shift])
            .disabled(!routing.canRedo)
    }

    @ViewBuilder private func sections(_ sections: [[BrowserCommand]]) -> some View {
        ForEach(sections.indices, id: \.self) { index in
            if index > 0 { Divider() }
            ForEach(sections[index], id: \.id) { item($0) }
        }
    }

    @ViewBuilder private func menuItem(_ title: String, symbol: Symbol?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            if let symbol {
                Label {
                    Text(verbatim: title)
                } icon: {
                    Image(symbol: symbol)
                }
            } else {
                Text(verbatim: title)
            }
        }
        .menuItemIcons(menuIcons)
    }

    @ViewBuilder private func item(_ command: BrowserCommand) -> some View {
        if command == .openWith {
            let shortcut = bindings.shortcut(
                for: catalog.command(id: command.id) ?? command, listHasFocus: listHasFocus == true,
                quickAddShows: shell?.quickAddHost.quickAdd != nil)
            OpenWithMenu(
                file: shell?.fileCommands.openFile, commands: shell?.fileCommands,
                symbol: Self.symbol(of: command, icons: menuIcons),
                otherShortcut: shortcut.map { KeyboardShortcut($0.keyEquivalent, modifiers: $0.eventModifiers) }
            )
            .menuItemIcons(menuIcons)
        } else {
            commandItem(command)
        }
    }

    @ViewBuilder private func commandItem(_ command: BrowserCommand) -> some View {
        let known = catalog.command(id: command.id) ?? command
        menuItem(shell?.title(of: known) ?? known.title, symbol: Self.symbol(of: known, icons: menuIcons)) {
            if BrowserShell.runsOncePerPress(known), Self.isKeyRepeat { return }
            if let shell { shell.perform(known) } else { noWindow?.perform(known) }
        }
        .keyboardShortcut(
            known, bindings: bindings, listHasFocus: listHasFocus == true,
            quickAddShows: shell?.quickAddHost.quickAdd != nil
        )
        .disabled(shell.map { !$0.isEnabled(known) } ?? !(noWindow?.isEnabled(known) ?? false))
    }

    /// Whether the menu item is being run by a key that is held down.
    @MainActor private static var isKeyRepeat: Bool {
        guard let event = NSApp.currentEvent, event.type == .keyDown else { return false }
        return event.isARepeat
    }
}
