import BrowserCore
import Foundation
import Marfa
import TestSupport
import Testing

@testable import BrowserShell

/// What a window's page does with no window around it: no `ShellModel`, only the Marfa's model and the navigation.
@MainActor
struct PageModelTests {
    private let source = FakeSource()
    private let hub: NavigationHub
    private let page: PageModel
    private let told: PageTold

    init(place: Place = .allItems, world: [ItemRow] = [.make("a"), .make("b"), .make("c")]) throws {
        let defaults = try ScratchDefaults.make("page-tests")
        source.world = world
        hub = NavigationHub(place: place)
        let backend = FakeBackend()
        let services = BrowserServices(
            listings: source, documents: NoDocuments(), unsavedText: UnsavedText(), navigation: hub,
            preferences: AppPreferences(defaults: defaults),
            commands: CommandCatalog(BrowserCommand.foundation, BrowserShell.commands), panes: PaneProviders(),
            shortcut: { $0.defaultShortcut })
        let marfa = MarfaModel(services: services, backend: backend, defaults: defaults)
        told = PageTold()
        page = PageModel(marfa: marfa, window: told.window)
        _ = page.sync()
    }

    // MARK: A place change

    @Test func aPlaceChangeResetsTheSelectionTheFilterRowAndTheSpot() {
        page.click(1, command: false, shift: false)
        page.filtersShown = true
        page.restoredListSpot()
        #expect(!page.selection.isEmpty)
        #expect(!page.isRestoringListSpot)

        hub.go(to: .library)
        let changes = page.sync()

        #expect(changes.placeMoved)
        #expect(page.selection.isEmpty)
        #expect(!page.filtersShown)
        #expect(page.isRestoringListSpot)
        #expect(page.placeMoves == 2)
    }

    @Test func syncingAgainWithNothingChangedChangesNothing() {
        #expect(page.sync() == PageModel.Changes())
        #expect(page.placeMoves == 1)
    }

    @Test func aNarrowingIsKeptForEachPlace() {
        var narrowing = page.narrowing
        narrowing.choose(type: "core.note")
        page.setNarrowing(narrowing)

        hub.go(to: .library)
        _ = page.sync()
        #expect(page.narrowing == ListNarrowing())

        hub.go(to: .allItems)
        _ = page.sync()
        #expect(page.narrowing == narrowing)
        #expect(page.listing?.query.filters.types == ["core.note"])
    }

    // MARK: The Bin's listing

    @Test func theBinsListingIsRemadeOnlyMovingToOrFromTheBin() throws {
        let listing = try #require(page.listing)
        #expect(page.binListing == nil)

        hub.go(to: .library)
        _ = page.sync()
        #expect(page.listing === listing as AnyObject)

        hub.go(to: .bin)
        _ = page.sync()
        let bin = try #require(page.listing)
        #expect(bin !== listing as AnyObject)
        #expect(page.binListing === bin as AnyObject)

        var narrowing = page.narrowing
        narrowing.choose(type: "core.note")
        page.setNarrowing(narrowing)
        #expect(page.listing === bin as AnyObject)

        hub.go(to: .allItems)
        _ = page.sync()
        #expect(page.listing !== bin as AnyObject)
        #expect(page.binListing == nil)
    }

    // MARK: The open item

    @Test func closingTheOpenItemSaysSoOnceAndLeavesTheKeyboardToTheWindow() {
        hub.show(item: "a")
        let opened = page.sync()
        #expect(opened.itemChanged)
        #expect(!opened.itemClosed)
        #expect(page.watcher?.itemID == "a")

        hub.show(item: nil)
        let closed = page.sync()
        #expect(closed.itemChanged)
        #expect(closed.itemClosed)
        #expect(page.watcher == nil)
        #expect(!page.sync().itemClosed)
    }

    // MARK: A view's order

    @Test func aViewListsInItsOwnOrderUntilAnOrderIsChosen() throws {
        let viewPage = try PageModelTests(place: .home)
        viewPage.page.viewQueries["v1"] = SavedViewQuery(
            query: ItemQuery(sort: Sort(field: .createdAt, direction: .descending)))
        viewPage.hub.go(to: .view("v1"))
        _ = viewPage.page.sync()
        #expect(viewPage.page.listOrder == .created)
        #expect(viewPage.page.sortSelection == nil)

        viewPage.page.chooseSort(.lastActivity)
        #expect(viewPage.page.listOrder == .lastActivity)
        #expect(viewPage.page.sortSelection == .lastActivity)

        viewPage.page.chooseSort(nil)
        #expect(viewPage.page.listOrder == .created)
        #expect(viewPage.page.sortSelection == nil)
    }

    @Test func aViewWhoseOrderCannotBeAppliedIsToldWhenItOpens() throws {
        let viewPage = try PageModelTests(place: .home)
        viewPage.page.viewQueries["v1"] = SavedViewQuery(query: ItemQuery(), orderApplied: false)
        viewPage.hub.go(to: .view("v1"))
        _ = viewPage.page.sync()
        #expect(viewPage.told.notices == [Words.viewOrderNotApplied])
    }
}

/// What a page said to its window.
@MainActor
final class PageTold {
    private(set) var notices: [String] = []
    private(set) var problems: [String] = []

    var window: PageModel.Window {
        PageModel.Window(
            placeIsHidden: { false }, tell: { [self] in notices.append($0) },
            tellProblem: { [self] in problems.append($0) })
    }
}
