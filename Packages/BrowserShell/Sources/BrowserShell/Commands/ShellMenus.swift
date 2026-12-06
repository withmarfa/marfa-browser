import BrowserCore
import SwiftUI

/// The window the menu bar acts on.
private struct ShellModelKey: FocusedValueKey {
    typealias Value = ShellModel
}

extension FocusedValues {
    var shell: ShellModel? {
        get { self[ShellModelKey.self] }
        set { self[ShellModelKey.self] = newValue }
    }
}

/// The menu bar's items for the shell's commands.
///
/// Every command a toolbar button or the command list offers is here too, because a person may hide either. Each item
/// reads its words and shortcut from the catalog, so the Shortcuts settings pane can change them later.
public struct ShellCommands: Commands {
    private let catalog: CommandCatalog
    private let bindings: ShortcutBindings
    @FocusedValue(\.shell) private var shell

    public init(catalog: CommandCatalog, bindings: ShortcutBindings = ShortcutBindings()) {
        self.catalog = catalog
        self.bindings = bindings
    }

    public var body: some Commands {
        CommandGroup(replacing: .newItem) {
            item(.newItem)
            item(.openItem)
            item(.openInNewWindow)
            item(.quickLook)
            Divider()
            item(.copyLink)
            item(.keepInLibrary)
            item(.moveToFeed)
            item(.addTag)
            Divider()
            item(.archive)
            item(.unarchive)
            item(.moveToBin)
            item(.putBack)
            item(.emptyBin)
        }
        CommandGroup(after: .sidebar) {
            Divider()
            item(.showAsList)
            item(.showAsGallery)
            item(.toggleArchived)
            Divider()
            item(.toggleInfo)
        }
        CommandGroup(replacing: .sidebar) {
            item(.toggleSidebar)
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
            item(.search)
            item(.commandList)
        }
    }

    @ViewBuilder private func item(_ command: BrowserCommand) -> some View {
        let known = catalog.command(id: command.id) ?? command
        Button(known.title) {
            if BrowserShell.runsOncePerPress(known), Self.isKeyRepeat { return }
            shell?.perform(known)
        }
        .keyboardShortcut(known, bindings: bindings)
        .disabled(shell.map { !$0.isEnabled(known) } ?? true)
    }

    /// Whether the menu item is being run by a key that is held down.
    @MainActor private static var isKeyRepeat: Bool {
        guard let event = NSApp.currentEvent, event.type == .keyDown else { return false }
        return event.isARepeat
    }
}
