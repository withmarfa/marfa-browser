import BrowserCore
import BrowserDesign
import Foundation
import SwiftUI
import TestSupport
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

    init(world: [ItemRow] = [.make("a", title: "Lisbon in May")]) throws {
        rig = try Rig(world: world, place: .home)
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
}

@MainActor
struct AnywherePanelTests {
    /// The panel has no page to open, so its Quick Add offers no Add Text.
    @Test func quickAddInThePanelOffersNoAddText() async throws {
        let rig = try PanelRig()
        await rig.panel.showQuickAdd()
        #expect(rig.panel.quickAddHost.quickAdd?.offersAddText == false)
        rig.panel.close()
        #expect(rig.panel.quickAddHost.quickAdd == nil)
        rig.rig.model.showQuickAdd()
        #expect(rig.rig.model.quickAddHost.quickAdd?.offersAddText == true)
    }

    @Test func searchItemsShowsThePaletteOnItemsInThePanelAndLeavesTheBrowserWhereItIs() throws {
        let rig = try PanelRig()
        rig.panel.showSearch()
        #expect(rig.host.isUp)
        #expect(rig.panel.content == .palette)
        #expect(rig.panel.paletteHost.palette.mode == .items)
        #expect(rig.forward.count == 0)
        #expect(rig.rig.hub.paletteRequest == nil)
        // The window's own palette is not opened.
        #expect(!rig.rig.model.paletteHost.palette.isShown)
    }

    @Test func escapeClosesThePanelAndGivesTheKeyboardBack() async throws {
        let rig = try PanelRig()
        rig.panel.showSearch()
        rig.panel.paletteHost.palette.escape()
        try await reach { !rig.host.isUp }
        #expect(rig.host.closes == [true])
        #expect(!rig.panel.isShown)
        #expect(rig.forward.count == 0)
    }

    @Test func escapeThatReachesThePanelIsThePartsOwn() async throws {
        let rig = try PanelRig()
        rig.panel.showSearch()
        rig.host.pressEscape()
        try await reach { !rig.host.isUp }
        #expect(rig.host.closes == [true])
    }

    @Test func aClickInAnotherAppClosesThePalette() async throws {
        let rig = try PanelRig()
        rig.panel.showSearch()
        rig.host.clickAway()
        try await reach { !rig.host.isUp }
        #expect(rig.host.closes == [true])
    }

    @Test func openBringsMarfaBrowserForwardAndOpensTheItemThere() async throws {
        let rig = try PanelRig()
        rig.panel.showSearch()
        rig.panel.paletteHost.palette.type("Lis")
        try await reach { rig.panel.paletteHost.palette.foundWords == "Lis" }
        let chosen = try #require(rig.panel.paletteHost.chosenEntry)
        rig.panel.paletteHost.run(chosen)
        #expect(rig.forward.count == 1)
        #expect(rig.rig.hub.openRequest == NavigationHub.OpenRequest(itemID: "a"))
        #expect(rig.host.closes == [false])
        #expect(RecentItems(instanceID: "instance-a", defaults: rig.rig.defaults).ids == ["a"])
        // The panel's own model never moves the browser.
        #expect(rig.rig.hub.openItemID == nil)
    }

    @Test func commandReturnOpensTheItemInAWindowOfItsOwn() async throws {
        let rig = try PanelRig()
        rig.panel.showSearch()
        rig.panel.paletteHost.palette.type("Lis")
        try await reach { rig.panel.paletteHost.palette.foundWords == "Lis" }
        rig.panel.paletteHost.openChosenInNewWindow()
        #expect(rig.rig.hub.openRequest == NavigationHub.OpenRequest(itemID: "a", opening: .ownWindow))
        #expect(rig.forward.count == 1)
    }

    @Test func theCommandsAreSearchedInTheBrowserWhichTheyActOn() throws {
        let rig = try PanelRig()
        rig.panel.showSearch()
        rig.panel.paletteHost.switchMode()
        #expect(rig.rig.hub.paletteRequest == .commands)
        #expect(rig.forward.count == 1)
        #expect(!rig.panel.paletteHost.palette.isShown)
        #expect(rig.host.closes == [false])
    }

    @Test func actionsInThePanelOfferNoMoveToBinWhichAsksInAWindow() async throws {
        let rig = try PanelRig()
        rig.panel.showSearch()
        let item = ItemRow.make("a", title: "Lisbon in May")
        #expect(!rig.panel.paletteHost.actions(for: item).joined().contains(.moveToBin))
        #expect(rig.rig.model.paletteHost.actions(for: item).joined().contains(.moveToBin))
    }

    /// The panel has no window of its own, so a failed make is reported as any text that could not be kept is.
    @Test func aFailedMakeInThePanelReportsTheWordsWithNoBrowserWindow() async throws {
        let rig = try PanelRig()
        let unsaved = rig.rig.model.services.unsavedText
        let told = ToldReports(unsaved)
        rig.rig.backend.makeError = NewItemProblem.needs(label: "Species")
        rig.panel.showSearch()
        rig.panel.paletteHost.palette.type("Nothing like it")
        try await reach { rig.panel.paletteHost.palette.foundNothing }
        rig.panel.paletteHost.runChosen()
        try await reach { !told.reports.isEmpty }
        #expect(told.reports.map(\.text) == ["Nothing like it"])
        #expect(told.reports.first?.failures.map(\.reason) == ["Species is required"])
        #expect(unsaved.count == 1)
        #expect(rig.forward.count == 0)
        #expect(rig.rig.hub.problemRequest == nil)
    }

    @Test func returnWithNothingFoundMakesTheItemAndOpensItInTheBrowser() async throws {
        let rig = try PanelRig()
        rig.panel.showSearch()
        rig.panel.paletteHost.palette.type("Nothing like it")
        try await reach { rig.panel.paletteHost.palette.foundNothing }
        rig.panel.paletteHost.runChosen()
        try await reach { rig.rig.hub.openRequest != nil }
        #expect(rig.rig.backend.made.map(\.title) == ["Nothing like it"])
        #expect(rig.forward.count == 1)
    }

    /// Until the item exists, the words are registered, so a quit waits for the make; it opens in the browser.
    @Test func theWordsStayRegisteredWhileThePanelMakesTheItemAndTheItemIsRecorded() async throws {
        let rig = try PanelRig()
        let unsaved = rig.rig.model.services.unsavedText
        let gate = AsyncStream<Void>.makeStream()
        rig.rig.backend.holdNextMake = gate.stream
        rig.panel.showSearch()
        rig.panel.paletteHost.palette.type("Nothing like it")
        try await reach { rig.panel.paletteHost.palette.foundNothing }
        rig.panel.paletteHost.runChosen()
        #expect(unsaved.count == 1)
        let probe = FlushProbe(unsaved)
        let flushing = Task { await unsaved.flushAll(reportShown: true) }
        try await reach { probe.asked == 1 }
        gate.continuation.yield()
        #expect(await flushing.value.canProceed)
        try await reach { rig.rig.hub.openRequest != nil }
        let made = try #require(rig.rig.hub.openRequest?.itemID)
        probe.remove()
        #expect(unsaved.count == 0)
        #expect(rig.panel.paletteHost.palette.text == "")
        #expect(rig.rig.marfa.recent.ids.first == made)
    }

    @Test func tabAndShiftTabStayInsideQuickAddInThePanel() async throws {
        let rig = try PanelRig()
        await rig.panel.showQuickAdd()
        let quick = try #require(rig.panel.quickAddHost.quickAdd)
        quick.appear()
        try await reach { quick.form != nil }
        quick.title = "Tiles"
        quick.tabMovesFocus = { true }
        for _ in 0..<quick.stops.count * 2 {
            #expect(quick.press(.tab))
            #expect(rig.panel.content == .quickAdd)
        }
        for _ in 0..<quick.stops.count * 2 {
            #expect(quick.press(.shiftTab))
            #expect(rig.panel.content == .quickAdd)
        }
        quick.tabMovesFocus = { false }
        #expect(quick.press(.tab))
        #expect(quick.press(.shiftTab))
        #expect(rig.panel.content == .quickAdd)
        #expect(rig.host.isUp)
        #expect(rig.host.closes.isEmpty)
    }

    @Test func escapeInAnEmptyQuickAddClosesThePanelAndGivesTheKeyboardBack() async throws {
        let rig = try PanelRig()
        await rig.panel.showQuickAdd()
        let quick = try #require(rig.panel.quickAddHost.quickAdd)
        quick.appear()
        rig.host.pressEscape()
        try await reach { !rig.host.isUp }
        #expect(rig.host.closes == [true])
        #expect(rig.panel.quickAddHost.quickAdd == nil)
        #expect(rig.rig.backend.made.isEmpty)
    }

    @Test func quickAddShowsInThePanelWithTheMarfasTypes() async throws {
        let rig = try PanelRig()
        await rig.panel.showQuickAdd()
        #expect(rig.host.isUp)
        #expect(rig.panel.content == .quickAdd)
        let quick = try #require(rig.panel.quickAddHost.quickAdd)
        #expect(quick.typeOffers.map(\.id).contains("core.task"))
        #expect(rig.forward.count == 0)
        #expect(rig.rig.model.quickAddHost.quickAdd == nil)
    }

    @Test func quickAddsTextIsRegisteredAsInAWindowAndAddClosesAndGivesTheKeyboardBack() async throws {
        let rig = try PanelRig()
        await rig.panel.showQuickAdd()
        let quick = try #require(rig.panel.quickAddHost.quickAdd)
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
        let rig = try PanelRig()
        await rig.panel.showQuickAdd()
        let quick = try #require(rig.panel.quickAddHost.quickAdd)
        quick.appear()
        try await reach { quick.form != nil }
        quick.title = "Buy stamps"
        await quick.add(open: true)
        #expect(rig.forward.count == 1)
        #expect(rig.rig.hub.openRequest?.itemID != nil)
        #expect(rig.host.closes == [false])
    }

    @Test func aClickAwayLeavesQuickAddHoldingWordsAndClosesAnEmptyOne() async throws {
        let rig = try PanelRig()
        await rig.panel.showQuickAdd()
        let quick = try #require(rig.panel.quickAddHost.quickAdd)
        quick.appear()
        quick.title = "Half a thought"
        rig.host.clickAway()
        // What the panel shows is decided at once, and the host is told only when nothing is left to show.
        #expect(rig.panel.content == .quickAdd)
        #expect(rig.host.isUp)
        quick.title = ""
        rig.host.clickAway()
        try await reach { !rig.host.isUp }
        #expect(rig.host.closes == [true])
    }

    @Test func searchItemsLeavesQuickAddHoldingWordsInPlace() async throws {
        let rig = try PanelRig()
        await rig.panel.showQuickAdd()
        let quick = try #require(rig.panel.quickAddHost.quickAdd)
        quick.appear()
        quick.title = "Half a thought"
        rig.panel.showSearch()
        #expect(rig.panel.content == .quickAdd)
        #expect(rig.panel.quickAddHost.quickAdd === quick)
        #expect(rig.host.isUp)
    }

    @Test func quickAddReplacesAnOpenPaletteInThePanel() async throws {
        let rig = try PanelRig()
        rig.panel.showSearch()
        await rig.panel.showQuickAdd()
        #expect(rig.panel.content == .quickAdd)
        #expect(!rig.panel.paletteHost.palette.isShown)
        #expect(rig.host.isUp)
        #expect(rig.host.closes.isEmpty)
    }

    /// The app closes the panel without the person, such as when another Marfa opens, so what was typed is reported
    /// with its text, as when a window's Quick Add goes, and never added.
    @Test func closingWithWordsTypedReportsThem() async throws {
        let rig = try PanelRig()
        let unsaved = rig.rig.model.services.unsavedText
        let told = ToldReports(unsaved)
        await rig.panel.showQuickAdd()
        let quick = try #require(rig.panel.quickAddHost.quickAdd)
        quick.appear()
        quick.title = "Half a thought"
        rig.panel.close()
        #expect(!rig.host.isUp)
        #expect(rig.panel.quickAddHost.quickAdd == nil)
        try await reach { !told.reports.isEmpty }
        #expect(told.reports.map(\.text) == ["Half a thought"])
        #expect(told.reports.first?.failures.map(\.reason) == [ShellWords.quickAddNotAdded.string])
        #expect(unsaved.count == 1)
        #expect(rig.rig.backend.made.isEmpty)
    }

    @Test func closingWithNothingTypedReportsNothing() async throws {
        let rig = try PanelRig()
        let unsaved = rig.rig.model.services.unsavedText
        let told = ToldReports(unsaved)
        await rig.panel.showQuickAdd()
        let quick = try #require(rig.panel.quickAddHost.quickAdd)
        quick.appear()
        rig.panel.close()
        #expect(!rig.host.isUp)
        #expect(rig.panel.quickAddHost.quickAdd == nil)
        #expect(unsaved.count == 0, "No field is left to report.")
        #expect(told.reports.isEmpty)
    }

    /// An item opened from the panel, which has no shell model, leaves the fifty most recent in place (#195).
    @Test func anItemOpenedFromThePanelLeavesTheFiftyAndThePaletteStillListsTwenty() throws {
        let world = (0..<30).map { ItemRow.make("old\($0)") } + [.make("a")]
        let rig = try PanelRig(world: world)
        let recent = rig.rig.marfa.recent
        for index in 0..<30 { recent.record("old\(index)") }
        rig.panel.paletteHost.run(.result(FoundItem(row: .make("a"), excerpt: nil)))
        #expect(recent.ids.count == 31)
        #expect(recent.ids.first == "a")
        #expect(recent.ids.last == "old0")

        rig.panel.paletteHost.show(.items)
        #expect(rig.panel.paletteHost.recentRows.count == PaletteHost.recentShown)
        #expect(rig.panel.paletteHost.recentRows.first?.id == "a")
    }

    @Test func aPanelServesOnlyItsOwnMarfa() throws {
        let rig = try PanelRig()
        #expect(rig.panel.serves(rig.rig.marfa))
        #expect(!rig.panel.serves(try Rig().marfa))
    }
}
