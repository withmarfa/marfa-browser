import BrowserCore
import Testing

@testable import BrowserShell

struct BrowserShellTests {
    @Test func theShellsCommandsDoNotReplaceTheFoundations() {
        let catalog = CommandCatalog(BrowserCommand.foundation, BrowserShell.commands)
        #expect(catalog.commands.count == BrowserCommand.foundation.count + BrowserShell.commands.count)
    }
}
