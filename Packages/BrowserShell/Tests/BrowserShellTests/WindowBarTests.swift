import BrowserCore
import BrowserDesign
import CoreGraphics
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
