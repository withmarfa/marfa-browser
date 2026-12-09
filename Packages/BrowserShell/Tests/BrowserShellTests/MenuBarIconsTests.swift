import BrowserCore
import BrowserDesign
import Testing

@testable import BrowserShell

@MainActor
struct MenuBarIconsTests {
    private static let menus: [(name: String, sections: [[BrowserCommand]])] = [
        ("File", ShellCommands.fileSections), ("View", ShellCommands.viewSections), ("Go", ShellCommands.goSections),
    ]

    @Test func everyCommandOfAMenuShowsASymbolOrNoneDoes() {
        for (name, sections) in Self.menus {
            let commands = sections.flatMap { $0 }
            let shown = commands.map { ShellCommands.symbol(of: $0, icons: .shown) }
            let system = commands.map { ShellCommands.symbol(of: $0, icons: .system) }

            #expect(shown.allSatisfy { $0 != nil }, "Every item of \(name) has its symbol under With Icons.")
            #expect(system.allSatisfy { $0 == nil }, "No item of \(name) has one under the Mac's own style.")
        }
    }

    @Test func closeMarfaShowsItsSymbolWithTheRestOfItsMenu() {
        #expect(ShellCommands.closeMarfaSymbol(icons: .shown) != nil)
        #expect(ShellCommands.closeMarfaSymbol(icons: .system) == nil)
    }

    @Test func theMenuBarShowsEveryCommandTheShellListsOnce() {
        let shown = Self.menus.flatMap { $0.sections.flatMap { $0 } }.map(\.id)
        #expect(Set(shown).count == shown.count)
        let listed = Set(BrowserShell.commands.map(\.id)).subtracting([
            BrowserCommand.selectAllItems.id
        ])
        #expect(listed.isSubset(of: Set(shown)))
    }
}
