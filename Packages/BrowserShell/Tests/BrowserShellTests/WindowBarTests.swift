import AppKit
import BrowserCore
import BrowserDesign
import CoreGraphics
import SwiftUI
import Testing

@testable import BrowserShell

@MainActor
struct BarSearchTests {
    @Test func typingInTheFieldGoesToSearchAndSearches() async throws {
        let rig = Rig(place: .home)
        rig.model.type(inSearch: "plan")
        #expect(rig.hub.place == .search(""))
        #expect(rig.model.searchText == "plan")
        try await Task.sleep(for: .milliseconds(50))
        #expect(rig.backend.searched == ["plan"])
    }

    @Test func returnGoesToTheSearchForTheWords() {
        let rig = Rig(place: .home)
        rig.model.type(inSearch: "plan")
        rig.model.submitSearch()
        #expect(rig.hub.place == .search("plan"))
    }

    @Test func theSearchCommandOpensTheFieldWithTheKeyboard() {
        let rig = Rig(place: .allItems)
        let requests = rig.model.searchFocusRequests
        rig.model.perform(.search)
        #expect(rig.hub.place == .search(""))
        #expect(rig.model.searchFocusRequests == requests + 1)
        #expect(rig.model.searchShowsField)
    }

    @Test func anotherPlaceEmptiesAndClosesTheField() {
        let rig = Rig(place: .home)
        rig.model.setSearchOpen(true)
        rig.model.type(inSearch: "plan")
        rig.model.searchFollows(.allItems)
        #expect(rig.model.searchText.isEmpty)
        #expect(!rig.model.searchShowsField)
    }

    @Test func closingTheToolbarsFieldEmptiesIt() {
        let rig = Rig(place: .home)
        rig.model.setSearchOpen(true)
        rig.model.type(inSearch: "plan")
        rig.model.setSearchOpen(false)
        #expect(rig.model.searchText.isEmpty)
        #expect(!rig.model.searchShowsField)
    }

    @Test func aSearchsWordsShowInTheField() {
        let rig = Rig(place: .home)
        rig.model.searchFollows(.search("lisbon"))
        #expect(rig.model.searchText == "lisbon")
    }
}

@MainActor
struct BarSlotTests {
    @Test func displayIsAvailableForAListAndHomeButNotAnItemThatFillsThePage() {
        let rig = Rig(world: [.make("a")], place: .allItems)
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

    @Test func viewsCannotBeGoneToWithNoViewSaved() {
        let rig = Rig(place: .home)
        rig.model.savedViews = []
        #expect(!rig.model.isAvailable(.views))
        #expect(rig.model.isAvailable(.items))
        rig.model.choose(.views)
        #expect(rig.hub.place == .home)
        rig.model.choose(.collections)
        #expect(rig.hub.place == .type(BarPlace.collectionType))
    }

    @Test func theFoldedPlacesNameWhereTheBrowserIs() {
        let rig = Rig(place: .tag("lisbon"))
        #expect(BarPlace.currentName(of: rig.model) == .items)
        rig.model.go(to: .yourMarfa(.overview))
        #expect(BarPlace.currentName(of: rig.model) == .yourMarfa)
        rig.model.go(to: .search("x"))
        #expect(BarPlace.currentName(of: rig.model) == .search)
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
        let items = window.toolbar?.items ?? []
        func leadingEdge(of item: NSToolbarItem?) -> CGFloat? {
            guard let view = item?.view, view.window === window else { return nil }
            return view.convert(view.bounds, to: nil).minX
        }
        func holdsSegments(_ view: NSView) -> Bool {
            view is NSSegmentedControl || view.subviews.contains(where: holdsSegments)
        }
        let back = try #require(leadingEdge(of: items.first { $0.label == Words.back }))
        let forward = try #require(leadingEdge(of: items.first { $0.label == Words.forward }))
        // The places' label is hidden, so they are the item that holds the segmented control.
        let places = try #require(leadingEdge(of: items.first { $0.view.map(holdsSegments) ?? false }))
        #expect(back < forward)
        #expect(forward < places)
    }
}
