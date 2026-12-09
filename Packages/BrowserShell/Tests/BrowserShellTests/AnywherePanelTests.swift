import BrowserCore
import Foundation
import SwiftUI
import Testing

@testable import BrowserShell

/// Shows nothing: it keeps what the panel asked of it, and lets a test press Esc or click away.
@MainActor
private final class FakePanelHost: FloatingPanelHosting {
    private(set) var shows = 0
    private(set) var closes: [Bool] = []
    private(set) var isUp = false
    private var escape: (@MainActor () -> Void)?
    private var leave: (@MainActor () -> Void)?

    func show(_ root: AnyView, escape: @escaping @MainActor () -> Void, leave: @escaping @MainActor () -> Void) {
        shows += 1
        isUp = true
        self.escape = escape
        self.leave = leave
    }

    func close(returningKeyboard: Bool) {
        closes.append(returningKeyboard)
        isUp = false
    }

    func pressEscape() { escape?() }
    func clickAway() { leave?() }
}

@MainActor
private struct PanelRig {
    let rig: Rig
    let host = FakePanelHost()
    let panel: AnywherePanel
    let forward: Counter

    final class Counter {
        var count = 0
    }

    init(world: [ItemRow] = [.make("a", title: "Lisbon in May")]) {
        rig = Rig(world: world, place: .home)
        rig.backend.typeList = [
            TypeEntry(id: "core.note", label: "Note", plural: "Notes"),
            TypeEntry(id: "core.task", label: "Task", plural: "Tasks"),
        ]
        rig.backend.searchHits["Lis"] = [FoundItem(row: .make("a", title: "Lisbon in May"), excerpt: nil)]
        rig.backend.searchHits["Nothing like it"] = []
        // The app starts the model before any window or the panel is made.
        rig.marfa.start()
        let forward = Counter()
        self.forward = forward
        panel = AnywherePanel(
            marfa: rig.marfa, host: host, bringForward: { forward.count += 1 })
    }

    var shell: ShellModel { panel.shell }
}

@MainActor
struct AnywherePanelTests {
    /// The panel has no page to open, so its Quick Add offers no Add Text.
    @Test func quickAddInThePanelOffersNoAddText() {
        let rig = PanelRig()
        #expect(!rig.shell.showsPages)
        #expect(rig.shell.quickAddText == nil)
        #expect(rig.rig.model.quickAddText != nil)
    }

    @Test func searchItemsShowsThePaletteOnItemsInThePanelAndLeavesTheBrowserWhereItIs() {
        let rig = PanelRig()
        rig.panel.showSearch()
        #expect(rig.host.isUp)
        #expect(rig.panel.content == .palette)
        #expect(rig.shell.palette.mode == .items)
        #expect(rig.forward.count == 0)
        #expect(rig.rig.hub.paletteRequest == nil)
        // The window's own palette is not opened.
        #expect(!rig.rig.model.palette.isShown)
    }

    @Test func escapeClosesThePanelAndGivesTheKeyboardBack() async throws {
        let rig = PanelRig()
        rig.panel.showSearch()
        rig.shell.palette.escape()
        try await reach { !rig.host.isUp }
        #expect(rig.host.closes == [true])
        #expect(!rig.panel.isShown)
        #expect(rig.forward.count == 0)
    }

    @Test func escapeThatReachesThePanelIsThePartsOwn() async throws {
        let rig = PanelRig()
        rig.panel.showSearch()
        rig.host.pressEscape()
        try await reach { !rig.host.isUp }
        #expect(rig.host.closes == [true])
    }

    @Test func aClickInAnotherAppClosesThePalette() async throws {
        let rig = PanelRig()
        rig.panel.showSearch()
        rig.host.clickAway()
        try await reach { !rig.host.isUp }
        #expect(rig.host.closes == [true])
    }

    @Test func openBringsMarfaBrowserForwardAndOpensTheItemThere() async throws {
        let rig = PanelRig()
        rig.panel.showSearch()
        rig.shell.palette.type("Lis")
        try await reach { rig.shell.palette.foundWords == "Lis" }
        let chosen = try #require(rig.shell.chosenPaletteEntry)
        rig.shell.run(chosen)
        #expect(rig.forward.count == 1)
        #expect(rig.rig.hub.openRequest == NavigationHub.OpenRequest(itemID: "a"))
        #expect(rig.host.closes == [false])
        #expect(RecentItems(instanceID: "instance-a", defaults: rig.rig.defaults).ids == ["a"])
        // The panel's own model never moves the browser.
        #expect(rig.rig.hub.openItemID == nil)
        try await Task.sleep(for: .milliseconds(50))
        #expect(rig.host.closes == [false])
    }

    @Test func commandReturnOpensTheItemInAWindowOfItsOwn() async throws {
        let rig = PanelRig()
        rig.panel.showSearch()
        rig.shell.palette.type("Lis")
        try await reach { rig.shell.palette.foundWords == "Lis" }
        rig.shell.openChosenInNewWindow()
        #expect(rig.rig.hub.openRequest == NavigationHub.OpenRequest(itemID: "a", opening: .ownWindow))
        #expect(rig.forward.count == 1)
    }

    @Test func theCommandsAreSearchedInTheBrowserWhichTheyActOn() {
        let rig = PanelRig()
        rig.panel.showSearch()
        rig.shell.switchPaletteMode()
        #expect(rig.rig.hub.paletteRequest == .commands)
        #expect(rig.forward.count == 1)
        #expect(!rig.shell.palette.isShown)
        #expect(rig.host.closes == [false])
    }

    @Test func actionsInThePanelOfferNoMoveToBinWhichAsksInAWindow() async throws {
        let rig = PanelRig()
        rig.panel.showSearch()
        let item = ItemRow.make("a", title: "Lisbon in May")
        #expect(!rig.shell.actions(for: item).joined().contains(.moveToBin))
        #expect(rig.rig.model.actions(for: item).joined().contains(.moveToBin))
    }

    /// The panel has no window of its own, so a failed make is reported as any text that could not be kept is.
    @Test func aFailedMakeInThePanelReportsTheWordsWithNoBrowserWindow() async throws {
        let rig = PanelRig()
        let unsaved = rig.rig.model.services.unsavedText
        let told = ToldReports(unsaved)
        rig.rig.backend.makeError = NewItemProblem.needs(label: "Species")
        rig.panel.showSearch()
        rig.shell.palette.type("Nothing like it")
        try await reach { rig.shell.palette.foundNothing }
        rig.shell.runChosenPaletteEntry()
        try await reach { !told.reports.isEmpty }
        #expect(told.reports.map(\.text) == ["Nothing like it"])
        #expect(told.reports.first?.failures.map(\.reason) == ["Species is required"])
        #expect(unsaved.count == 1)
        #expect(rig.forward.count == 0)
        #expect(rig.rig.hub.problemRequest == nil)
    }

    @Test func returnWithNothingFoundMakesTheItemAndOpensItInTheBrowser() async throws {
        let rig = PanelRig()
        rig.panel.showSearch()
        rig.shell.palette.type("Nothing like it")
        try await reach { rig.shell.palette.foundNothing }
        rig.shell.runChosenPaletteEntry()
        try await reach { rig.rig.hub.openRequest != nil }
        #expect(rig.rig.backend.made.map(\.title) == ["Nothing like it"])
        #expect(rig.forward.count == 1)
    }

    @Test func quickAddShowsInThePanelWithTheMarfasTypes() async throws {
        let rig = PanelRig()
        await rig.panel.showQuickAdd()
        #expect(rig.host.isUp)
        #expect(rig.panel.content == .quickAdd)
        let quick = try #require(rig.shell.quickAdd)
        #expect(quick.typeOffers.map(\.id).contains("core.task"))
        #expect(rig.forward.count == 0)
        #expect(rig.rig.model.quickAdd == nil)
    }

    @Test func quickAddsTextIsRegisteredAsInAWindowAndAddClosesAndGivesTheKeyboardBack() async throws {
        let rig = PanelRig()
        await rig.panel.showQuickAdd()
        let quick = try #require(rig.shell.quickAdd)
        quick.appear()
        try await reach { quick.form != nil }
        quick.title = "Buy stamps"
        #expect(rig.rig.model.services.unsavedText.count == 1)
        await quick.add(open: false)
        #expect(rig.rig.backend.made.map(\.title) == ["Buy stamps"])
        #expect(rig.rig.model.services.unsavedText.count == 0)
        try await reach { !rig.host.isUp }
        #expect(rig.host.closes == [true])
        #expect(rig.forward.count == 0)
        #expect(rig.rig.hub.openRequest == nil)
    }

    @Test func addAndOpenBringsMarfaBrowserForwardWithTheNewItem() async throws {
        let rig = PanelRig()
        await rig.panel.showQuickAdd()
        let quick = try #require(rig.shell.quickAdd)
        quick.appear()
        try await reach { quick.form != nil }
        quick.title = "Buy stamps"
        await quick.add(open: true)
        #expect(rig.forward.count == 1)
        #expect(rig.rig.hub.openRequest?.itemID != nil)
        #expect(rig.host.closes == [false])
    }

    @Test func aClickAwayLeavesQuickAddHoldingWordsAndClosesAnEmptyOne() async throws {
        let rig = PanelRig()
        await rig.panel.showQuickAdd()
        let quick = try #require(rig.shell.quickAdd)
        quick.appear()
        quick.title = "Half a thought"
        rig.host.clickAway()
        try await Task.sleep(for: .milliseconds(50))
        #expect(rig.host.isUp)
        quick.title = ""
        rig.host.clickAway()
        try await reach { !rig.host.isUp }
        #expect(rig.host.closes == [true])
    }

    @Test func searchItemsLeavesQuickAddHoldingWordsInPlace() async throws {
        let rig = PanelRig()
        await rig.panel.showQuickAdd()
        let quick = try #require(rig.shell.quickAdd)
        quick.appear()
        quick.title = "Half a thought"
        rig.panel.showSearch()
        #expect(rig.panel.content == .quickAdd)
        #expect(rig.shell.quickAdd === quick)
        #expect(rig.host.isUp)
    }

    @Test func quickAddReplacesAnOpenPaletteInThePanel() async throws {
        let rig = PanelRig()
        rig.panel.showSearch()
        await rig.panel.showQuickAdd()
        #expect(rig.panel.content == .quickAdd)
        #expect(!rig.shell.palette.isShown)
        try await Task.sleep(for: .milliseconds(50))
        #expect(rig.host.isUp)
        #expect(rig.host.closes.isEmpty)
    }

    /// The app closes the panel without the person, such as when another Marfa opens, so what was typed is reported
    /// with its text, as when a window's Quick Add goes, and never added.
    @Test func closingWithWordsTypedReportsThem() async throws {
        let rig = PanelRig()
        let unsaved = rig.rig.model.services.unsavedText
        let told = ToldReports(unsaved)
        await rig.panel.showQuickAdd()
        let quick = try #require(rig.shell.quickAdd)
        quick.appear()
        quick.title = "Half a thought"
        rig.panel.close()
        #expect(!rig.host.isUp)
        #expect(rig.shell.quickAdd == nil)
        try await reach { !told.reports.isEmpty }
        #expect(told.reports.map(\.text) == ["Half a thought"])
        #expect(told.reports.first?.failures.map(\.reason) == [Words.quickAddNotAdded])
        #expect(unsaved.count == 1)
        #expect(rig.rig.backend.made.isEmpty)
    }

    @Test func closingWithNothingTypedReportsNothing() async throws {
        let rig = PanelRig()
        let unsaved = rig.rig.model.services.unsavedText
        let told = ToldReports(unsaved)
        await rig.panel.showQuickAdd()
        let quick = try #require(rig.shell.quickAdd)
        quick.appear()
        rig.panel.close()
        #expect(!rig.host.isUp)
        #expect(rig.shell.quickAdd == nil)
        await Task.yield()
        #expect(told.reports.isEmpty)
        #expect(unsaved.count == 0)
    }

    /// An item opened through a model with no window leaves the fifty most recent in place (#195).
    @Test func anItemOpenedFromThePanelLeavesTheFiftyAndThePaletteStillListsTwenty() throws {
        let world = (0..<30).map { ItemRow.make("old\($0)") } + [.make("a")]
        let rig = PanelRig(world: world)
        let recent = rig.rig.marfa.recent
        for index in 0..<30 { recent.record("old\(index)") }
        rig.shell.open("a")
        #expect(recent.ids.count == 31)
        #expect(recent.ids.first == "a")
        #expect(recent.ids.last == "old0")

        rig.shell.openPalette(.items)
        #expect(rig.shell.recentRows.count == ShellModel.recentShown)
        #expect(rig.shell.recentRows.first?.id == "a")
    }

    @Test func aPanelServesOnlyItsOwnMarfa() {
        let rig = PanelRig()
        #expect(rig.panel.serves(rig.rig.marfa))
        #expect(!rig.panel.serves(Rig().marfa))
    }
}
