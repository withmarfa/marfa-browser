import BrowserCore
import Foundation
import Testing

@testable import BrowserShell

/// The palette's and Quick Add's hosts with no shell model and no panel: what a browser window and the panel over
/// another app share.
@MainActor
struct OverlayHostTests {
    @MainActor private final class Told {
        var opened: [String] = []
        var problems: [String] = []
        var keyboardNotes = 0
    }

    @MainActor private struct Hosts {
        let rig: Rig
        let told = Told()
        let palette: PaletteHost
        let quickAdd: QuickAddHost

        init(offersMoveToBin: Bool = false, addText: Bool = false) {
            let rig = Rig(world: [.make("a", title: "Lisbon in May")], place: .home)
            rig.backend.typeList = [TypeEntry(id: "core.note", label: "Note", plural: "Notes")]
            rig.marfa.start()
            self.rig = rig
            let told = told
            let note: @MainActor () -> Void = { told.keyboardNotes += 1 }
            var quickWindow = QuickAddHost.Window(
                open: { id, _ in told.opened.append(id) }, tell: { told.problems.append($0) }, noteKeyboard: note)
            if addText { quickWindow.addText = { _, _ in } }
            quickAdd = QuickAddHost(marfa: rig.marfa, window: quickWindow)
            var paletteWindow = PaletteHost.Window(
                open: { id, _ in told.opened.append(id) }, tell: { told.problems.append($0) }, noteKeyboard: note)
            if offersMoveToBin { paletteWindow.moveToBin = { _ in } }
            palette = PaletteHost(marfa: rig.marfa, quickAdd: quickAdd, window: paletteWindow)
        }
    }

    @Test func theActionsOfAHostWithNoWindowToAskInOfferNoMoveToBin() {
        let item = ItemRow.make("a", title: "Lisbon in May")
        #expect(!Hosts().palette.actions(for: item).joined().contains(.moveToBin))
        #expect(Hosts(offersMoveToBin: true).palette.actions(for: item).joined().contains(.moveToBin))
    }

    @Test func aHostThatListsTheCommandsItselfSwitchesToThem() {
        let hosts = Hosts()
        hosts.palette.show(.items)
        hosts.palette.switchMode()
        #expect(hosts.palette.palette.mode == .commands)
    }

    @Test func quickAddOffersAddTextOnlyWhereTheHostCanOpenAPage() {
        let without = Hosts()
        without.quickAdd.show()
        #expect(without.quickAdd.quickAdd?.offersAddText == false)
        let with = Hosts(addText: true)
        with.quickAdd.show()
        #expect(with.quickAdd.quickAdd?.offersAddText == true)
    }

    @Test func quickAddHoldingWordsKeepsThePaletteFromOpeningAndAnEmptyOneGivesWay() {
        let hosts = Hosts()
        hosts.quickAdd.show()
        let held = hosts.quickAdd.quickAdd
        held?.appear()
        held?.title = "Half a thought"
        hosts.palette.show(.items)
        #expect(!hosts.palette.palette.isShown)
        #expect(hosts.quickAdd.quickAdd === held)

        held?.title = ""
        hosts.palette.show(.items)
        #expect(hosts.palette.palette.isShown)
        #expect(hosts.quickAdd.quickAdd == nil)
    }

    @Test func quickAddReplacesTheOpenPalette() {
        let hosts = Hosts()
        hosts.palette.show(.items)
        hosts.quickAdd.show()
        #expect(!hosts.palette.palette.isShown)
        #expect(hosts.quickAdd.quickAdd != nil)
    }

    @Test func eachOpeningNotesWhatHoldsTheKeyboardSoItCanBeGivenBack() {
        let hosts = Hosts()
        hosts.palette.show(.items)
        #expect(hosts.told.keyboardNotes == 1)
        hosts.quickAdd.show()
        #expect(hosts.told.keyboardNotes == 2)
    }

    @Test func anItemOpenedFromTheItemsModeIsTheWindowsToOpen() async throws {
        let hosts = Hosts()
        hosts.rig.backend.searchHits["Lis"] = [FoundItem(row: .make("a", title: "Lisbon in May"), excerpt: nil)]
        hosts.palette.show(.items)
        hosts.palette.palette.type("Lis")
        try await reach { hosts.palette.palette.foundWords == "Lis" }
        hosts.palette.runChosen()
        #expect(hosts.told.opened == ["a"])
        #expect(!hosts.palette.palette.isShown)
    }
}
