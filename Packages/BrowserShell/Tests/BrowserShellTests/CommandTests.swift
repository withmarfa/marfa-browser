import BrowserCore
import Foundation
import SwiftUI
import Testing

@testable import BrowserShell

@MainActor
struct CommandTests {
    private let catalog = CommandCatalog(BrowserCommand.foundation, BrowserShell.commands)

    @Test func noTwoCommandsShareAShortcut() {
        let bindings = ShortcutBindings()
        var byShortcut: [CommandShortcut: [String]] = [:]
        for command in catalog.commands {
            guard let shortcut = bindings.shortcut(for: command) else { continue }
            byShortcut[shortcut, default: []].append(command.id)
        }
        #expect(byShortcut.values.filter { $0.count > 1 }.isEmpty)
    }

    @Test func everyCommandBelongsToTheMenuThatListsIt() {
        let menus: [(MenuName, [[BrowserCommand]])] = [
            (.file, ShellCommands.fileSections), (.edit, ShellCommands.editSections),
            (.view, ShellCommands.viewSections), (.go, ShellCommands.goSections),
        ]
        for (menu, sections) in menus {
            for command in sections.flatMap({ $0 }) {
                let known = catalog.command(id: command.id)
                #expect(known?.menu == menu, "\(command.title) is listed under \(menu.rawValue).")
            }
        }
    }

    @Test func noShellCommandIsInNoMenu() {
        #expect(BrowserShell.commands.filter { $0.menu == .none }.isEmpty)
    }

    @Test func noCommandNothingCanRunIsInTheCatalog() {
        let ids = Set(catalog.commands.map(\.id))
        #expect(ids.isDisjoint(with: ["list.select-all"]))
    }

    @Test func everyShellCommandHasAUniqueIdentifier() {
        let ids = catalog.commands.map(\.id)
        #expect(Set(ids).count == ids.count)
    }

    @Test func anOverrideReplacesAShortcutAndNilRemovesIt() {
        let bindings = ShortcutBindings(overrides: [
            BrowserCommand.goHome.id: nil,
            BrowserCommand.archive.id: CommandShortcut("j"),
        ])
        #expect(bindings.shortcut(for: .goHome) == nil)
        #expect(bindings.shortcut(for: .archive)?.key == "j")
        #expect(bindings.shortcut(for: .goBin) == BrowserCommand.goBin.defaultShortcut)
    }

    @Test func theBinCommandsUseTheDesignsWordsAndKeepTheirKeys() {
        #expect(BrowserCommand.moveToBin.title == "Move to Bin")
        #expect(BrowserCommand.restore.title == "Restore")
        #expect(BrowserCommand.moveToBin.defaultShortcut == CommandShortcut("\u{7F}"))
        #expect(BrowserCommand.restore.defaultShortcut == CommandShortcut("\u{7F}", [.command, .option]))
    }

    @Test func theBinCommandsGiveTheMenuSwiftUIsDeleteKeyWithTheirModifiers() throws {
        // A menu takes `KeyEquivalent.delete` (U+0008) for the Mac's Delete, which a shortcut holds as U+007F.
        let moveToBin = try #require(BrowserCommand.moveToBin.defaultShortcut)
        let restore = try #require(BrowserCommand.restore.defaultShortcut)
        #expect(moveToBin.keyEquivalent == .delete)
        #expect(moveToBin.eventModifiers == .command)
        #expect(restore.keyEquivalent == .delete)
        #expect(restore.eventModifiers == [.command, .option])
        #expect(CommandShortcut("\u{F728}").keyEquivalent == .deleteForward)
        #expect(CommandShortcut("e").keyEquivalent == "e")
    }

    @Test func moveToBinSaysDeleteInTheBinWhereItDeletesPermanently() throws {
        #expect(try Rig(place: .allItems).model.title(of: .moveToBin) == "Move to Bin")
        #expect(try Rig(place: .bin).model.title(of: .moveToBin) == "Delete")
        #expect(try Rig(place: .bin).model.title(of: .restore) == "Restore")
    }

    @Test func whatARestoreSaysUsesTheDesignsWord() {
        #expect(ShellWords.done(.restore, count: 1) == "Restored.")
        #expect(ShellWords.done(.restore, count: 3) == "3 items restored.")
        #expect(ShellWords.fileShowsWhenRestored.string == "The file shows once the item is restored.")
    }

    @Test func aDeleteShortcutIsLiveOnlyWhileTheListHasFocus() {
        let bindings = ShortcutBindings()
        #expect(bindings.shortcut(for: .moveToBin, listHasFocus: true) == BrowserCommand.moveToBin.defaultShortcut)
        #expect(bindings.shortcut(for: .moveToBin, listHasFocus: false) == nil)
        #expect(bindings.shortcut(for: .restore, listHasFocus: false) == nil)
        #expect(bindings.shortcut(for: .restore, listHasFocus: true) == BrowserCommand.restore.defaultShortcut)
    }

    @Test func whileQuickAddShowsAShortcutOnAKeyItAnswersIsLeftOff() {
        let commandReturn = CommandShortcut("\r")
        let bindings = ShortcutBindings(overrides: [
            BrowserCommand.archive.id: commandReturn,
            BrowserCommand.goBin.id: CommandShortcut("\t", [.option]),
        ])
        #expect(bindings.shortcut(for: .archive, listHasFocus: false) == commandReturn)
        #expect(bindings.shortcut(for: .archive, listHasFocus: false, quickAddShows: true) == nil)
        #expect(bindings.shortcut(for: .goBin, listHasFocus: false, quickAddShows: true) == nil)
        #expect(
            bindings.shortcut(for: .quickAdd, listHasFocus: false, quickAddShows: true)
                == BrowserCommand.quickAdd.defaultShortcut)
        #expect(
            bindings.shortcut(for: .goHome, listHasFocus: false, quickAddShows: true)
                == BrowserCommand.goHome.defaultShortcut)
    }

    @Test func quickAddAndAddFilesAreInTheFileMenuOnTheirOwnKeys() {
        #expect(BrowserCommand.quickAdd.menu == .file)
        #expect(BrowserCommand.quickAdd.defaultShortcut == CommandShortcut("n", [.command, .shift]))
        #expect(BrowserCommand.addFiles.menu == .file)
        #expect(BrowserCommand.addFiles.defaultShortcut == CommandShortcut("o"))
        #expect(BrowserCommand.addFiles.title == "Add Files…")
    }

    @Test func aShortcutThatDeletesNothingIsLiveWhereverTheFocusIs() {
        let bindings = ShortcutBindings()
        #expect(bindings.shortcut(for: .archive, listHasFocus: false) == BrowserCommand.archive.defaultShortcut)
        #expect(bindings.shortcut(for: .goHome, listHasFocus: false) == BrowserCommand.goHome.defaultShortcut)
    }

    @Test func aDeleteShortcutThePersonChoseStillNeedsTheList() {
        let rebound = ShortcutBindings(overrides: [BrowserCommand.moveToBin.id: CommandShortcut("d")])
        #expect(rebound.shortcut(for: .moveToBin, listHasFocus: false) == nil)
        #expect(rebound.shortcut(for: .moveToBin, listHasFocus: true)?.key == "d")
    }

    @Test func thePaletteOpensOnItemsWithOptionCommandFAndOnCommandsWithCommandK() {
        #expect(BrowserShell.commands.contains { $0.id == BrowserCommand.searchCommands.id })
        #expect(BrowserCommand.searchCommands.defaultShortcut == CommandShortcut("k"))
        #expect(BrowserCommand.searchItems.defaultShortcut == CommandShortcut("f", [.command, .option]))
    }

    @Test func theShortcutsTheDesignMovedAreWhereItSays() {
        #expect(BrowserCommand.moveToFeed.defaultShortcut == CommandShortcut("f", [.command, .option, .shift]))
        #expect(BrowserCommand.copyLink.defaultShortcut == CommandShortcut("c", [.command, .option, .shift]))
        #expect(BrowserCommand.openItem.defaultShortcut == CommandShortcut("\u{F701}"))
        #expect(
            catalog.commands.filter { $0.defaultShortcut == CommandShortcut("o") }.map(\.id) == [
                BrowserCommand.addFiles.id
            ])
    }

    @Test func openOnCommandDownIsLiveOnlyWhileTheListHasFocus() {
        let bindings = ShortcutBindings()
        #expect(bindings.shortcut(for: .openItem, listHasFocus: false) == nil)
        #expect(bindings.shortcut(for: .openItem, listHasFocus: true) == BrowserCommand.openItem.defaultShortcut)
    }

    @Test func linkStateGatesWhatNeedsTheServer() {
        #expect(LinkState.online.canAskServer)
        #expect(!LinkState.offline.canAskServer)
        #expect(!LinkState.signInRefused.canAskServer)
        #expect(ShellWords.linkNotice(.online) == nil)
        #expect(ShellWords.linkNotice(.offline) != nil)
    }
}
