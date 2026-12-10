import AppKit
import BrowserCore
import BrowserDesign
import CoreGraphics
import SwiftUI
import TestSupport
import Testing

@testable import BrowserShell

@MainActor
struct BarSearchTests {
    @Test func theBarsSearchOpensThePaletteOnItems() throws {
        let rig = try Rig(place: .allItems)
        rig.model.openSearchFromBar()
        #expect(rig.model.paletteHost.palette.isShown)
        #expect(rig.model.paletteHost.palette.mode == .items)
        #expect(rig.model.paletteHost.palette.text.isEmpty)
        #expect(rig.hub.place == .allItems)
    }
}

@MainActor
struct BarSlotTests {
    @Test func displayIsAvailableForAListAndHomeButNotAnItemThatFillsThePage() throws {
        let rig = try Rig(world: [.make("a")], place: .allItems)
        rig.model.sync()
        #expect(DisplayItems.isAvailable(in: rig.model))
        rig.model.go(to: .home)
        #expect(DisplayItems.isAvailable(in: rig.model))
        rig.model.go(to: .yourMarfa(.overview))
        #expect(!DisplayItems.isAvailable(in: rig.model))
        rig.model.go(to: .allItems)
        rig.model.open("a")
        #expect(!DisplayItems.isAvailable(in: rig.model))
        #expect(!DisplayItems.isAvailable(in: nil))
    }

    @Test func viewsShowsWhatAViewIsWhileNoneIsSaved() async throws {
        let rig = try Rig(place: .home)
        await rig.marfa.catalog.read()
        rig.model.choose(.views)
        #expect(rig.hub.place == .views)
    }

    @Test func viewsGoesToTheFirstSavedView() async throws {
        let rig = try Rig(place: .home)
        rig.backend.viewList = [NamedItem(id: "v1", title: "Reading"), NamedItem(id: "v2", title: "Trips")]
        await rig.marfa.catalog.read()
        rig.model.choose(.views)
        #expect(rig.hub.place == .view("v1"))
    }

    @Test func aViewSavedWhileViewsShowsNoneTakesItsPlaceWithNoStepOfHistory() async throws {
        let rig = try Rig(place: .home)
        rig.model.choose(.views)
        rig.backend.viewList = [NamedItem(id: "v1", title: "Reading")]
        await rig.marfa.catalog.read()
        rig.model.settleViews()
        #expect(rig.hub.place == .view("v1"))
        rig.model.back()
        #expect(rig.hub.place == .home)
    }

    @Test func aViewDeletedElsewhereWhileShownGivesWayToViews() async throws {
        let rig = try Rig(place: .view("v2"))
        rig.backend.viewList = [NamedItem(id: "v1", title: "Reading"), NamedItem(id: "v2", title: "Trips")]
        await rig.marfa.catalog.read()
        rig.model.settleViews()
        #expect(rig.hub.place == .view("v2"))
        rig.backend.viewList = [NamedItem(id: "v1", title: "Reading")]
        await rig.marfa.catalog.read()
        rig.model.settleViews()
        #expect(rig.hub.place == .view("v1"))
        rig.backend.viewList = []
        await rig.marfa.catalog.read()
        rig.model.settleViews()
        #expect(rig.hub.place == .views)
    }

    @Test func backNeverShowsAViewDeletedInTheApp() async throws {
        let rig = try Rig(place: .home)
        rig.backend.viewList = [NamedItem(id: "v1", title: "Reading"), NamedItem(id: "v2", title: "Trips")]
        await rig.marfa.catalog.read()
        rig.model.go(to: .view("v2"))
        rig.model.go(to: .view("v1"))
        rig.backend.viewList = [NamedItem(id: "v2", title: "Trips")]
        await rig.model.viewDeleted("v1")
        #expect(rig.hub.place == .view("v2"))
        rig.model.back()
        #expect(rig.hub.place == .home)
    }

    @Test func aWindowOpenedAfterTheViewItShowsWentElsewhereShowsAnother() async throws {
        let rig = try Rig(place: .view("v2"))
        rig.backend.viewList = [NamedItem(id: "v1", title: "Reading"), NamedItem(id: "v2", title: "Trips")]
        await rig.marfa.catalog.read()
        rig.backend.viewList = [NamedItem(id: "v1", title: "Reading")]
        await rig.marfa.catalog.read()
        rig.model.sync()
        #expect(rig.hub.place == .view("v1"))
    }

    @Test func theFirstBackFromAViewThatWentElsewhereGoesAStep() async throws {
        let rig = try Rig(place: .home)
        rig.backend.viewList = [NamedItem(id: "v1", title: "Reading"), NamedItem(id: "v2", title: "Trips")]
        await rig.marfa.catalog.read()
        rig.model.go(to: .view("v1"))
        rig.model.go(to: .view("v2"))
        rig.backend.viewList = [NamedItem(id: "v1", title: "Reading")]
        await rig.marfa.catalog.read()
        rig.model.settleViews()
        #expect(rig.hub.place == .view("v1"))
        rig.model.back()
        #expect(rig.hub.place == .home)
    }

    @Test func aLinkToAViewNotReadYetStillOpensIt() async throws {
        let rig = try Rig(place: .home)
        rig.backend.viewList = [NamedItem(id: "v1", title: "Reading")]
        await rig.marfa.catalog.read()
        rig.model.go(to: .view("v9"))
        #expect(rig.hub.place == .view("v9"))
    }

    @Test func aCatalogThatCannotBeReadOfflineLeavesTheViewShown() async throws {
        let rig = try Rig(place: .view("v1"))
        rig.backend.viewList = [NamedItem(id: "v1", title: "Reading")]
        await rig.marfa.catalog.read()
        rig.backend.catalogFailure = FakeRefusal(reason: "Offline.")
        await rig.marfa.catalog.read()
        rig.model.settleViews()
        #expect(rig.hub.place == .view("v1"))
    }

    @Test func theFoldedPlacesNameWhereTheBrowserIs() throws {
        let rig = try Rig(place: .tag("lisbon"))
        #expect(BarPlace.currentName(of: rig.model) == .items)
        rig.model.go(to: .yourMarfa(.overview))
        #expect(BarPlace.currentName(of: rig.model) == .yourMarfa)
    }
}

struct WindowSizeTests {
    @Test func aNewWindowTakesMostOfTheScreen() {
        // A 16-inch display at More Space, less the menu bar.
        let size = BrowserShell.defaultWindowSize(in: CGSize(width: 2056, height: 1329))
        #expect(size == CGSize(width: 1830, height: 1249))
    }

    @Test func aSmallScreenStillGetsTheLeastWindow() {
        let size = BrowserShell.defaultWindowSize(in: CGSize(width: 600, height: 400))
        #expect(size == CGSize(width: 640, height: 420))
    }
}

/// The Native bar in a real window, which is made but never shown.
@MainActor
struct NativeToolbarOrderTests {
    private struct Page: View {
        var body: some View {
            Color.clear
                .frame(width: 1_200, height: 600)
                .toolbar { NativeToolbar(model: nil) }
                .toolbar(removing: .title)
        }
    }

    @Test func backAndForwardLeadThenThePlaces() async throws {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1_200, height: 600),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let host = NSHostingController(rootView: Page())
        host.sceneBridgingOptions = [.toolbars]
        window.contentViewController = host
        for _ in 0..<10 {
            window.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(30))
        }
        func leadingEdge(where matches: (NSToolbarItem) -> Bool) -> CGFloat? {
            guard let view = window.toolbar?.items.first(where: matches)?.view, view.window === window else {
                return nil
            }
            return view.convert(view.bounds, to: nil).minX
        }
        func holdsSegments(_ view: NSView) -> Bool {
            view is NSSegmentedControl || view.subviews.contains(where: holdsSegments)
        }
        func backEdge() -> CGFloat? { leadingEdge { $0.label == Words.back } }
        func forwardEdge() -> CGFloat? { leadingEdge { $0.label == Words.forward } }
        // The places' label is hidden, so they are the item that holds the segmented control.
        func placesEdge() -> CGFloat? { leadingEdge { $0.view.map(holdsSegments) ?? false } }
        try await reach {
            window.layoutIfNeeded()
            return backEdge() != nil && forwardEdge() != nil && placesEdge() != nil
        }
        let back = try #require(backEdge())
        let forward = try #require(forwardEdge())
        let places = try #require(placesEdge())
        #expect(back < forward)
        #expect(forward < places)
    }
}
