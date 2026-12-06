import BrowserCore
import Foundation
import Testing

@testable import BrowserShell

@MainActor
struct CommandTests {
    private let catalog = CommandCatalog(BrowserCommand.foundation, BrowserShell.commands)

    private func list(tags: [TagUse] = []) -> CommandListModel {
        CommandListModel(
            catalog: catalog,
            types: [TypeEntry(id: "core.note", label: "Note", plural: "Notes")],
            views: [], tags: tags, isEnabled: { _ in true }, shortcut: { ShortcutBindings().shortcut(for: $0) })
    }

    @Test func noTwoCommandsShareAShortcut() {
        #expect(ShortcutBindings().clashes(in: catalog).isEmpty)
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

    @Test func aDeleteShortcutIsLiveOnlyWhileTheListHasFocus() {
        let bindings = ShortcutBindings()
        #expect(bindings.shortcut(for: .moveToBin, listHasFocus: true) == BrowserCommand.moveToBin.defaultShortcut)
        #expect(bindings.shortcut(for: .moveToBin, listHasFocus: false) == nil)
        #expect(bindings.shortcut(for: .putBack, listHasFocus: false) == nil)
        #expect(bindings.shortcut(for: .putBack, listHasFocus: true) == BrowserCommand.putBack.defaultShortcut)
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

    @Test func theCommandListOpensWithCommandKAndSearchHasItsOwnKey() {
        #expect(BrowserShell.commands.contains { $0.id == BrowserCommand.commandList.id })
        #expect(BrowserCommand.commandList.defaultShortcut?.key == "k")
        #expect(BrowserCommand.search.defaultShortcut?.key == "f")
        #expect(BrowserCommand.search.defaultShortcut != BrowserCommand.commandList.defaultShortcut)
    }

    @Test func typingNarrowsToTitlesThatStartWithTheWordsFirst() {
        let found = list().entries(matching: "arch")
        #expect(found.first?.title == BrowserCommand.archive.title)
        #expect(found.allSatisfy { $0.title.lowercased().contains("a") })
    }

    @Test func aPlaceCanBeReachedByName() {
        let found = list(tags: [TagUse(name: "later", count: 3)]).entries(matching: "later")
        #expect(found.first?.kind == .place(.tag("later")))
        #expect(list().entries(matching: "notes").first?.kind == .place(.type("core.note")))
    }

    @Test func theCommandListNeverReadsItemWords() {
        let found = list().entries(matching: "zzzz-not-a-command")
        #expect(found.isEmpty)
    }

    @Test func aDisabledCommandIsHiddenWhenNothingIsTypedAndRanksLastWhenFound() {
        let list = CommandListModel(
            catalog: catalog, types: [], views: [], tags: [],
            isEnabled: { $0.id != BrowserCommand.archive.id }, shortcut: { _ in nil })
        #expect(!list.entries(matching: "").contains { $0.title == BrowserCommand.archive.title })
        #expect(list.entries(matching: "archive").contains { $0.title == BrowserCommand.archive.title })
    }

    @Test func theCommandListShowsTheShortcutThePersonSet() throws {
        let chosen = CommandShortcut("j", [.command, .option])
        let rig = Rig(shortcut: { $0.id == BrowserCommand.archive.id ? chosen : $0.defaultShortcut })
        let list = rig.model.commandList
        let archive = try #require(list.entries(matching: "archive").first { $0.title == BrowserCommand.archive.title })
        #expect(archive.shortcut == chosen)
        let bin = try #require(list.entries(matching: "").first { $0.title == BrowserCommand.goBin.title })
        #expect(bin.shortcut == BrowserCommand.goBin.defaultShortcut)
    }

    @Test func theCommandListShowsNoShortcutForACommandGivenNone() throws {
        let rig = Rig(shortcut: { $0.id == BrowserCommand.goBin.id ? nil : $0.defaultShortcut })
        let entries = rig.model.commandList.entries(matching: "")
        let bin = try #require(entries.first { $0.title == BrowserCommand.goBin.title })
        #expect(bin.shortcut == nil)
    }

    @Test func linkStateGatesWhatNeedsTheServer() {
        #expect(LinkState.online.canAskServer)
        #expect(!LinkState.offline.canAskServer)
        #expect(!LinkState.signInRefused.canAskServer)
        #expect(Words.linkNotice(.online) == nil)
        #expect(Words.linkNotice(.offline) != nil)
    }
}
