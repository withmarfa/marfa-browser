import BrowserCore
import Testing

@testable import BrowserShell

@MainActor
struct NoWindowCommandsTests {
    private final class Shown {
        var count = 0
    }

    private func make(marfaOpen: Bool = true) -> (NoWindowCommands, NavigationHub, Shown) {
        let hub = NavigationHub()
        let shown = Shown()
        let commands = NoWindowCommands(
            windowTitle: "Marfa Browser", isMarfaOpen: marfaOpen, navigation: hub, showBrowser: { shown.count += 1 })
        return (commands, hub, shown)
    }

    @Test func withNoWindowTheFileAndGoCommandsAreEnabledAndHandOverARequest() {
        let (commands, hub, shown) = make()
        let handed: [BrowserCommand] = [
            .newItem, .quickAdd, .searchItems, .searchCommands, .goHome, .goAllItems, .goLibrary, .goFeed, .goBin,
        ]
        for command in handed {
            #expect(commands.isEnabled(command), "\(command.title) runs with no window.")
            commands.perform(command)
            #expect(hub.takeCommandRequest() == command)
        }
        #expect(shown.count == handed.count)
    }

    @Test func aCommandThatActsOnAnItemStaysDimmedAndHandsNothingOver() {
        let (commands, hub, shown) = make()
        let onItems: [BrowserCommand] = [
            .openItem, .openInNewWindow, .quickLook, .copyLink, .keepInLibrary, .moveToFeed, .archive, .unarchive,
            .addTag, .moveToBin, .restore, .emptyBin, .changeType, .toggleInfo, .closeItem, .back, .forward,
        ]
        for command in onItems {
            #expect(!commands.isEnabled(command), "\(command.title) needs an item or a window.")
            commands.perform(command)
        }
        #expect(hub.commandRequest == nil)
        #expect(shown.count == 0)
    }

    @Test func withNoMarfaOpenNothingIsHandedOver() {
        let (commands, hub, shown) = make(marfaOpen: false)
        #expect(!commands.isEnabled(.newItem))
        commands.perform(.goHome)
        #expect(hub.commandRequest == nil)
        #expect(shown.count == 0)
    }

    @Test func theWindowMenuItemShowsTheBrowserWhetherOrNotAMarfaIsOpen() {
        let (commands, _, shown) = make(marfaOpen: false)
        commands.show()
        #expect(shown.count == 1)
    }

    @Test func theWindowThatOpensRunsTheRequestHandedBeforeItExisted() throws {
        let rig = try Rig(place: .home)
        rig.hub.askToRun(.goBin)
        rig.model.takeHandedRequests()
        #expect(rig.model.place == .bin)
        #expect(rig.hub.commandRequest == nil)
    }
}
