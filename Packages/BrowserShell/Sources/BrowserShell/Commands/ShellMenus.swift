import BrowserCore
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
    @FocusedValue(\.shell) private var shell
    @FocusedValue(\.shellListHasFocus) private var listHasFocus

    /// The app's own command that closes the open Marfa, shown at the end of the File menu's group.
    public struct CloseMarfa {
        let isEnabled: Bool
        let action: @MainActor () -> Void

        public init(isEnabled: Bool, action: @escaping @MainActor () -> Void) {
            self.isEnabled = isEnabled
            self.action = action
        }
    }

    /// - Parameter closeMarfa: The app's command that closes the open Marfa. It sits in the group this replaces,
    ///   because a group the app adds beside it does not show.
    public init(
        catalog: CommandCatalog, bindings: ShortcutBindings = ShortcutBindings(), closeMarfa: CloseMarfa? = nil
    ) {
        self.catalog = catalog
        self.bindings = bindings
        self.closeMarfa = closeMarfa
    }

    public var body: some Commands {
        CommandGroup(replacing: .newItem) {
            item(.newItem)
            item(.quickAdd)
            item(.addFiles)
            Divider()
            item(.openItem)
            item(.openInNewWindow)
            item(.quickLook)
            Divider()
            item(.copyLink)
            item(.keepInLibrary)
            item(.moveToFeed)
            item(.addTag)
            item(.changeType)
            Divider()
            item(.newCollection)
            item(.renameCollection)
            item(.deleteCollection)
            item(.addWebAddress)
            Divider()
            item(.archive)
            item(.unarchive)
            item(.moveToBin)
            item(.restore)
            item(.emptyBin)
            if let closeMarfa {
                Divider()
                Button(Words.closeMarfa) { closeMarfa.action() }
                    .disabled(!closeMarfa.isEnabled)
            }
        }
        CommandGroup(after: .sidebar) {
            Divider()
            item(.showAsList)
            item(.showAsGallery)
            item(.toggleArchived)
            Divider()
            item(.saveAsView)
            item(.deleteView)
            Divider()
            item(.toggleInfo)
        }
        CommandMenu(Words.goMenu) {
            item(.back)
            item(.forward)
            item(.closeItem)
            Divider()
            item(.goHome)
            item(.goAllItems)
            item(.goLibrary)
            item(.goFeed)
            item(.goBin)
            Divider()
            item(.searchItems)
            item(.searchCommands)
        }
    }

    @ViewBuilder private func item(_ command: BrowserCommand) -> some View {
        let known = catalog.command(id: command.id) ?? command
        Button(shell?.title(of: known) ?? known.title) {
            if BrowserShell.runsOncePerPress(known), Self.isKeyRepeat { return }
            shell?.perform(known)
        }
        .keyboardShortcut(
            known, bindings: bindings, listHasFocus: listHasFocus == true, quickAddShows: shell?.quickAdd != nil
        )
        .disabled(shell.map { !$0.isEnabled(known) } ?? true)
    }

    /// Whether the menu item is being run by a key that is held down.
    @MainActor private static var isKeyRepeat: Bool {
        guard let event = NSApp.currentEvent, event.type == .keyDown else { return false }
        return event.isARepeat
    }
}
