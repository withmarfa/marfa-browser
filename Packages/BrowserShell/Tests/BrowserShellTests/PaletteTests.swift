import BrowserCore
import BrowserDesign
import CoreGraphics
import Foundation
import TestSupport
import Testing

import struct Marfa.SearchExcerpt

@testable import BrowserShell

private func hit(_ id: String, title: String, excerpt: String? = nil) -> FoundItem {
    FoundItem(
        row: .make(id, title: title),
        excerpt: excerpt.map { SearchExcerpt(runs: [.init(text: $0, isMatch: true)]) })
}

struct PaletteGroupingTests {
    @Test func hitsWhoseTitleHoldsTheWordsComeFirstInMarfasOrder() {
        let hits = [
            hit("a", title: "Lisbon in May", excerpt: "the 28 tram"),
            hit("b", title: "Tram 28: the full route"),
            hit("c", title: "Household budget", excerpt: "tram passes"),
            hit("d", title: "tram-28.jpg"),
        ]
        let grouped = PaletteResults.group(hits, by: ["tram"])
        #expect(grouped.titles.map(\.id) == ["b", "d"])
        #expect(grouped.text.map(\.id) == ["a", "c"])
    }

    @Test func anExactTitleComesFirstThenTitlesThatStartWithTheWords() {
        let hits = [
            hit("a", title: "Notes from the Book club trip"),
            hit("b", title: "Book club reading list"),
            hit("c", title: "Minutes", excerpt: "the book club met"),
            hit("d", title: "BOOK  club"),
            hit("e", title: "Book club: May"),
            hit("f", title: "Café"),
        ]
        let grouped = PaletteResults.group(hits, by: ["book", "club"])
        #expect(grouped.titles.map(\.id) == ["d", "b", "e", "a"])
        #expect(grouped.text.map(\.id) == ["c", "f"])
        let accented = PaletteResults.group([hit("x", title: "Café Nata"), hit("y", title: "CAFE")], by: ["café"])
        #expect(accented.titles.map(\.id) == ["y", "x"])
    }

    @Test func aTitleHoldsTheWordsWhateverTheirCaseAndAccentsAndOrder() {
        #expect(PaletteResults.titleHolds("Café São Bento", ["sao", "CAFE"]))
        #expect(!PaletteResults.titleHolds("Café São Bento", ["cafe", "porto"]))
        #expect(!PaletteResults.titleHolds(nil, ["cafe"]))
    }

    @Test func eachPlaceAWordStandsIsMarked() {
        let runs = PaletteResults.marked("Tram 28 and trams", ["tram"])
        #expect(
            runs == [
                MarkedRun("Tram", isMatch: true), MarkedRun(" 28 and ", isMatch: false),
                MarkedRun("tram", isMatch: true),
                MarkedRun("s", isMatch: false),
            ])
        #expect(PaletteResults.marked("São Bento", ["sao"]).first == MarkedRun("São", isMatch: true))
        #expect(PaletteResults.marked("Nothing", ["tram"]) == [MarkedRun("Nothing", isMatch: false)])
    }
}

@MainActor
struct PaletteCommandsTests {
    @Test func typingNarrowsToTitlesThatStartWithTheWordsFirst() throws {
        let rig = try Rig()
        rig.model.openPalette(.commands)
        rig.model.paletteHost.palette.type("arch")
        let commands = rig.model.paletteHost.sections.first { $0.id == "commands" }?.entries ?? []
        #expect(commands.first == .command(.archive))
    }

    @Test func aPlaceCanBeReachedByName() async throws {
        let rig = try Rig()
        rig.backend.tagList = [TagUse(name: "later", count: 3)]
        await rig.marfa.catalog.read()
        rig.model.openPalette(.commands)
        rig.model.paletteHost.palette.type("later")
        #expect(rig.model.paletteHost.entries.first == .place(.tag("later"), title: "later"))
        rig.model.paletteHost.palette.type("notes")
        #expect(rig.model.paletteHost.entries.first == .place(.type("core.note"), title: "Notes"))
    }

    @Test func aSectionOfYourMarfaThatAnotherPackageAddsCanBeReachedByName() throws {
        let thisMac = YourMarfaSection.thisMac
        let rig = try Rig(
            panes: PaneProviders(yourMarfaPlaces: [
                YourMarfaPlace(
                    thisMac, title: "This Mac", group: .howItRuns, symbol: "desktopcomputer")
            ]))
        rig.model.openPalette(.commands)
        rig.model.paletteHost.palette.type("this mac")
        #expect(rig.model.paletteHost.entries.first == .place(.yourMarfa(thisMac), title: "This Mac"))
    }

    @Test func theGoGroupListsOnlyThePagesOfYourMarfaThatAreBuilt() throws {
        let none = try Rig()
        none.model.openPalette(.commands)
        let noPlaces = none.model.paletteHost.sections.first { $0.id == "go" }?.entries ?? []
        #expect(!noPlaces.contains { if case .place(.yourMarfa, _) = $0 { true } else { false } })
        none.model.paletteHost.palette.type("your marfa")
        #expect(none.model.paletteHost.entries.isEmpty)

        let thisMac = YourMarfaSection.thisMac
        let built = try Rig(
            panes: PaneProviders(yourMarfaPlaces: [
                YourMarfaPlace(
                    thisMac, title: "This Mac", group: .howItRuns, symbol: "desktopcomputer")
            ]))
        built.model.openPalette(.commands)
        let places = built.model.paletteHost.sections.first { $0.id == "go" }?.entries ?? []
        #expect(places.contains(.place(.yourMarfa(thisMac), title: "This Mac")))
        #expect(!places.contains(.place(.yourMarfa(.overview), title: "Your Marfa")))
    }

    @Test func theMarfaMarkLeadsToTheFirstBuiltPageAndNowhereWhileThereIsNone() throws {
        let none = try Rig(place: .allItems)
        #expect(none.model.yourMarfaHome == nil)
        none.model.goToYourMarfa()
        #expect(none.model.place == .allItems)

        let thisMac = YourMarfaSection.thisMac
        let place = YourMarfaPlace(
            thisMac, title: "This Mac", group: .howItRuns, symbol: "desktopcomputer")
        let places = [place]
        let built = try Rig(place: .allItems, panes: PaneProviders(yourMarfaPlaces: places))
        built.model.goToYourMarfa()
        #expect(built.model.place == .yourMarfa(thisMac))
    }

    @Test func anEmptyMarfaOffersOnlyAddingFiles() throws {
        let rig = try Rig()
        #expect(EmptyMarfaView.ways(for: rig.model).map(\.title) == [.addFiles])
    }

    /// An exact title ranks above one that starts with the words, which ranks above a word that starts with them and a
    /// title that holds them; letters scattered through a title match nothing.
    @Test func exactAndPrefixMatchesRankFirstAndScatteredLettersMatchNothing() {
        let titles = ["Agent reviews", "Renew passport", "News", "New", "New Item"]
        let found = PaletteResults.narrow(titles, to: "new", title: { $0 }, isEnabled: { _ in true })
        #expect(found == ["New", "News", "New Item", "Renew passport"])
        #expect(PaletteResults.score("agent reviews", "new") == nil)
    }

    /// Typed words give each kind of thing its own heading, the kind with the best match first, and leave out a kind
    /// that matches nothing.
    @Test func eachKindHasItsOwnSectionAndTheBestMatchLeads() {
        let groups = [
            PaletteSection(id: "commands", heading: "Commands", entries: [.command(.newItem), .command(.newView)]),
            PaletteSection(id: "types", heading: "Types", entries: [.place(.type("core.note"), title: "Notes")]),
            PaletteSection(id: "tags", heading: "Tags", entries: [.place(.tag("news"), title: "news")]),
            PaletteSection(id: "views", heading: "Views", entries: [.place(.view("v"), title: "Reading")]),
        ]
        let none = PaletteSection(id: "items", heading: "Items", entries: [])
        let title: (PaletteEntry) -> String = { entry in
            switch entry {
            case .command(let command): command.title
            case .place(_, let title): title
            default: ""
            }
        }
        let sections = PaletteResults.sections(groups, found: none, to: "news", title: title, isEnabled: { _ in true })
        #expect(sections.map(\.heading) == ["Tags"])
        let new = PaletteResults.sections(groups, found: none, to: "new", title: title, isEnabled: { _ in true })
        #expect(new.map(\.id) == ["commands", "tags"])
        #expect(new.first?.entries.allSatisfy { if case .command = $0 { true } else { false } } == true)
    }

    @Test func aCommandThatCannotRunRanksAfterOneThatCan() {
        let found = PaletteResults.narrow(
            [BrowserCommand.archive, .addTag], to: "a", title: \.title,
            isEnabled: { $0.id != BrowserCommand.archive.id })
        #expect(found == [.addTag, .archive])
    }

    @Test func theOpenItemsOwnCommandsComeFirst() async throws {
        let rig = try Rig(world: [.make("a", title: "Lisbon in May")], place: .allItems)
        rig.model.sync()
        rig.model.open("a", as: .fullPane)
        rig.model.openPalette(.commands)
        let first = rig.model.paletteHost.sections.first
        #expect(first?.heading == "Lisbon in May")
        #expect(first?.entries.first == .favourite(itemID: "a", isOn: false))
        #expect(first?.entries.dropFirst().first == .command(.copyLink))
        #expect(first?.entries.contains(.command(.moveToFeed)) == true)
        #expect(first?.entries.last == .command(.moveToBin))
        #expect(!rig.model.paletteHost.sections.contains { $0.id == "recent" })
    }

    @Test func anItemInTheFeedOffersMoveToLibraryAndAnArchivedOneUnarchive() async throws {
        let rig = try Rig(world: [.make("a", tier: .feed, state: .archived)], place: .allItems)
        rig.model.sync()
        rig.model.open("a", as: .fullPane)
        rig.model.openPalette(.commands)
        let own = rig.model.paletteHost.sections.first?.entries ?? []
        #expect(own.contains(.command(.keepInLibrary)))
        #expect(own.contains(.command(.unarchive)))
        #expect(!own.contains(.command(.moveToFeed)))
    }

    @Test func withNoItemOpenTheCommandsStartWithWhatWasOpenedRecently() throws {
        let rig = try Rig(world: [.make("a"), .make("b"), .make("c"), .make("d")])
        for id in ["a", "b", "c", "d"] { rig.marfa.recent.record(id) }
        rig.model.openPalette(.commands)
        let sections = rig.model.paletteHost.sections
        #expect(sections.map(\.id).prefix(3) == ["recent", "go", "add"])
        #expect(sections.first?.entries.map(\.id) == ["item:d", "item:c", "item:b"])
    }

    @Test func theAddGroupListsNewItemThenQuickAddThenAddFiles() throws {
        let rig = try Rig()
        rig.model.openPalette(.commands)
        let add = rig.model.paletteHost.sections.first { $0.id == "add" }?.entries ?? []
        #expect(
            Array(add.prefix(4)) == [
                .command(.newItem), .command(.quickAdd), .command(.addFiles), .command(.newCollection),
            ])
        #expect(PaletteCommands.symbol(of: .quickAdd) == .bolt)
        #expect(PaletteCommands.symbol(of: .addFiles) == .upload)
    }

    @Test func wordsTypedListCommandsThenItemsByTitle() async throws {
        let rig = try Rig()
        rig.backend.searchHits["new"] = [
            hit("t", title: "New tenancy agreement.pdf"), hit("x", title: "Kitchen", excerpt: "new worktop"),
        ]
        rig.model.openPalette(.commands)
        rig.model.paletteHost.palette.type("new")
        try await reach { rig.model.paletteHost.palette.foundWords == "new" }
        let sections = rig.model.paletteHost.sections
        #expect(sections.map(\.id) == ["commands", "items"])
        #expect(sections.first?.entries.first == .command(.newItem))
        #expect(sections.last?.entries.map(\.id) == ["item:t"])
    }

    @Test func gibberishFindsNoCommand() throws {
        let rig = try Rig()
        rig.model.openPalette(.commands)
        rig.model.paletteHost.palette.type("zzzz-not-a-command")
        #expect(rig.model.paletteHost.sections.first { $0.id == "commands" } == nil)
    }

    @Test func aCommandRowShowsTheShortcutThePersonSet() throws {
        let chosen = CommandShortcut("j", [.command, .option])
        let rig = try Rig(shortcut: { $0.id == BrowserCommand.archive.id ? chosen : $0.defaultShortcut })
        #expect(rig.model.services.shortcut(.archive)?.keys == ShortcutKeys("j", [.command, .option]))
        #expect(rig.model.services.shortcut(.copyLink)?.keys.glyphs == "⌥⇧⌘C")
    }
}

@MainActor
struct PaletteSearchTests {
    @Test func itOpensEmptyOnRecentlyOpenedItems() throws {
        let rig = try Rig(world: [.make("a"), .make("b")])
        rig.model.open("a", as: .fullPane)
        rig.model.open("b", as: .fullPane)
        rig.model.openPalette(.items)
        rig.model.paletteHost.palette.type("x")
        rig.model.paletteHost.palette.hide(fading: true)
        rig.model.openPalette(.items)
        #expect(rig.model.paletteHost.palette.text.isEmpty)
        let sections = rig.model.paletteHost.sections
        #expect(sections.map(\.heading) == [DesignWords.recentlyOpened.string])
        #expect(sections.first?.entries.map(\.id) == ["item:b", "item:a"])
    }

    /// `RecentlyOpenedModel` in Settings clears through `RecentItems` on the store `AppRoot` gives it, which is the store
    /// `AppRoot` gives the shell, so what Clear forgets there is what the palette lists here.
    @Test func clearingRecentItemsInTheSharedStoreEmptiesThePalette() throws {
        let store = try ScratchDefaults.make("palette")
        let rig = try Rig(world: [.make("a"), .make("b")], defaults: store)
        rig.model.open("a", as: .fullPane)
        rig.model.open("b", as: .fullPane)
        rig.model.openPalette(.items)
        #expect(rig.model.paletteHost.sections.first?.entries.map(\.id) == ["item:b", "item:a"])
        rig.model.paletteHost.palette.hide(fading: false)

        RecentItems(instanceID: rig.marfa.instanceID, defaults: store).clear()

        rig.model.openPalette(.items)
        #expect(rig.model.paletteHost.sections.isEmpty)
        #expect(rig.marfa.recent.ids.isEmpty)
    }

    @Test func recentlyOpenedItemsStayHiddenWhenThePersonTurnsThemOff() throws {
        let rig = try Rig(world: [.make("a"), .make("b")])
        rig.model.open("a", as: .fullPane)
        rig.preferences.showsRecentlyOpened = false
        rig.model.openPalette(.items)
        #expect(rig.model.paletteHost.sections.isEmpty)
        rig.model.paletteHost.palette.hide(fading: false)
        rig.model.openPalette(.commands)
        #expect(!rig.model.paletteHost.sections.contains { $0.id == "recent" })
        // They are still kept, for when the person turns them on again.
        #expect(rig.marfa.recent.ids == ["a"])
    }

    @Test func eachMarfaKeepsItsOwnRecentItems() throws {
        let defaults = try ScratchDefaults.make("palette")
        let first = try Rig(world: [.make("a")], instance: "one", defaults: defaults)
        let second = try Rig(world: [.make("a"), .make("b")], instance: "two", defaults: defaults)
        first.model.open("a", as: .fullPane)
        second.model.open("b", as: .fullPane)
        #expect(first.marfa.recent.ids == ["a"])
        #expect(second.marfa.recent.ids == ["b"])
    }

    @Test func hitsAreSplitIntoTitlesAndInTheText() async throws {
        let rig = try Rig()
        rig.backend.searchHits["tram"] = [
            hit("a", title: "Lisbon in May", excerpt: "tram"), hit("b", title: "Tram 28"),
        ]
        rig.model.openPalette(.items)
        rig.model.paletteHost.palette.type("tram")
        try await reach { rig.model.paletteHost.palette.foundWords == "tram" }
        let sections = rig.model.paletteHost.sections
        #expect(sections.map(\.id) == ["titles", "text"])
        #expect(sections.map { $0.entries.map(\.id) } == [["item:b"], ["item:a"]])
        #expect(rig.model.paletteHost.palette.count == 2)
    }

    @Test func theLastResultsStayUntilTheNewOnesArrive() async throws {
        let rig = try Rig()
        rig.backend.searchHits["tr"] = [hit("a", title: "Tram")]
        rig.backend.searchHits["tre"] = []
        rig.model.openPalette(.items)
        rig.model.paletteHost.palette.type("tr")
        try await reach { rig.model.paletteHost.palette.foundWords == "tr" }
        rig.backend.holdsSearches = true
        rig.model.paletteHost.palette.type("tre")
        try await reach { rig.backend.searched.last == "tre" }
        #expect(rig.model.paletteHost.entries.map(\.id) == ["item:a"])
        #expect(!rig.model.paletteHost.palette.foundNothing)
        rig.backend.releaseSearches()
        try await reach { rig.model.paletteHost.palette.foundWords == "tre" }
        #expect(rig.model.paletteHost.entries.isEmpty)
        #expect(rig.model.paletteHost.palette.foundNothing)
    }

    @Test func theFirstRowIsChosenAfterEachNewSetOfResults() async throws {
        let rig = try Rig()
        rig.backend.searchHits["tram"] = [hit("a", title: "Tram"), hit("b", title: "Trams")]
        rig.backend.searchHits["trams"] = [hit("b", title: "Trams"), hit("c", title: "Tram stops")]
        rig.model.openPalette(.items)
        rig.model.paletteHost.palette.type("tram")
        try await reach { rig.model.paletteHost.palette.foundWords == "tram" }
        rig.model.paletteHost.palette.move(by: 1, in: rig.model.paletteHost.entries)
        #expect(rig.model.paletteHost.chosenEntry?.id == "item:b")
        rig.model.paletteHost.palette.type("trams")
        try await reach { rig.model.paletteHost.palette.foundWords == "trams" }
        #expect(rig.model.paletteHost.chosenEntry?.id == "item:b")
        rig.model.paletteHost.palette.move(by: 1, in: rig.model.paletteHost.entries)
        #expect(rig.model.paletteHost.chosenEntry?.id == "item:c")
        rig.model.paletteHost.palette.type("tram")
        try await reach { rig.model.paletteHost.palette.foundWords == "tram" }
        #expect(rig.model.paletteHost.chosenEntry?.id == "item:a")
    }

    @Test func noResultsOnlyWhenTheSearchForTheWordsNowTypedFoundNothing() async throws {
        let rig = try Rig()
        rig.backend.searchHits["azulejo"] = []
        rig.model.openPalette(.items)
        #expect(!rig.model.paletteHost.palette.foundNothing)
        rig.backend.holdsSearches = true
        rig.model.paletteHost.palette.type("azulejo")
        #expect(!rig.model.paletteHost.palette.foundNothing)
        try await reach { rig.backend.searched == ["azulejo"] }
        #expect(!rig.model.paletteHost.palette.foundNothing)
        rig.backend.releaseSearches()
        try await reach { rig.model.paletteHost.palette.foundWords == "azulejo" }
        #expect(rig.model.paletteHost.palette.foundNothing)
    }

    @Test func noResultsStaysWhileTheNextSearchRunsAndMakesNothingUntilItAnswers() async throws {
        let rig = try Rig()
        rig.backend.searchHits["azulejo"] = []
        rig.backend.searchHits["azulejo w"] = []
        rig.backend.searchHits["azulejo wo"] = [hit("a", title: "Azulejo workshop")]
        rig.model.openPalette(.items)
        rig.model.paletteHost.palette.type("azulejo")
        try await reach { rig.model.paletteHost.palette.foundNothing }
        rig.backend.holdsSearches = true

        rig.model.paletteHost.palette.type("azulejo w")
        try await reach { rig.backend.searched.last == "azulejo w" }
        #expect(rig.model.paletteHost.palette.showsNothingFound)
        #expect(!rig.model.paletteHost.palette.foundNothing)
        rig.model.paletteHost.runChosen()
        #expect(rig.model.paletteHost.palette.isShown)
        #expect(rig.backend.made.isEmpty)

        rig.backend.releaseSearches()
        try await reach { rig.model.paletteHost.palette.foundWords == "azulejo w" }
        #expect(rig.model.paletteHost.palette.foundNothing)

        rig.model.paletteHost.palette.type("azulejo wo")
        try await reach { rig.backend.searched.last == "azulejo wo" }
        #expect(rig.model.paletteHost.palette.showsNothingFound)
        rig.backend.releaseSearches()
        try await reach { rig.model.paletteHost.palette.foundWords == "azulejo wo" }
        #expect(!rig.model.paletteHost.palette.showsNothingFound)
        #expect(rig.model.paletteHost.entries.map(\.id) == ["item:a"])
    }

    @Test func actionsStaysOnItsItemWhenNewResultsStillHoldIt() async throws {
        let rig = try Rig()
        rig.backend.searchHits["tr"] = [hit("a", title: "Tram"), hit("b", title: "Trams")]
        rig.backend.searchHits["tra"] = [hit("b", title: "Trams"), hit("a", title: "Tram")]
        rig.model.openPalette(.items)
        rig.model.paletteHost.palette.type("tr")
        try await reach { rig.model.paletteHost.palette.foundWords == "tr" }
        rig.backend.holdsSearches = true
        rig.model.paletteHost.palette.type("tra")
        try await reach { rig.backend.searched.last == "tra" }
        rig.model.paletteHost.toggleActions()
        #expect(rig.model.paletteHost.actionsItem?.id == "a")

        rig.backend.releaseSearches()
        try await reach { rig.model.paletteHost.palette.foundWords == "tra" }
        #expect(rig.model.paletteHost.palette.actionsShown)
        #expect(rig.model.paletteHost.actionsItem?.id == "a")
    }

    @Test func actionsClosesWhenNewResultsNoLongerHoldItsItem() async throws {
        let rig = try Rig()
        rig.backend.searchHits["tr"] = [hit("a", title: "Tram"), hit("b", title: "Trams")]
        rig.backend.searchHits["trams"] = [hit("b", title: "Trams")]
        rig.model.openPalette(.items)
        rig.model.paletteHost.palette.type("tr")
        try await reach { rig.model.paletteHost.palette.foundWords == "tr" }
        rig.backend.holdsSearches = true
        rig.model.paletteHost.palette.type("trams")
        try await reach { rig.backend.searched.last == "trams" }
        rig.model.paletteHost.toggleActions()
        #expect(rig.model.paletteHost.actionsItem?.id == "a")

        rig.backend.releaseSearches()
        try await reach { rig.model.paletteHost.palette.foundWords == "trams" }
        #expect(!rig.model.paletteHost.palette.actionsShown)
        #expect(rig.model.paletteHost.chosenEntry?.id == "item:b")
    }

    @Test func aFullPageOfResultsCountsAsAtLeastThatMany() async throws {
        let palette = PaletteModel(pageSize: 2) { words in
            words == "tram" ? [hit("a", title: "Tram"), hit("b", title: "Trams")] : [hit("a", title: "Tram")]
        }
        palette.show(.items)
        palette.type("tram")
        try await reach { palette.foundWords == "tram" }
        #expect(palette.count == 2)
        #expect(palette.countIsAtLeast)
        palette.type("trams")
        try await reach { palette.foundWords == "trams" }
        #expect(palette.count == 1)
        #expect(!palette.countIsAtLeast)
    }

    @Test func aFailedSearchIsNotNothingFound() async throws {
        let rig = try Rig()
        rig.backend.searchFails = ["tram"]
        rig.model.openPalette(.items)
        rig.model.paletteHost.palette.type("tram")
        try await reach { rig.model.paletteHost.palette.foundWords == "tram" }
        #expect(rig.model.paletteHost.palette.searchFailed)
        #expect(!rig.model.paletteHost.palette.foundNothing)
        #expect(rig.model.paletteHost.palette.count == nil)
    }

    @Test func switchingModeKeepsTheWordsAndSearchesThemAgain() async throws {
        let rig = try Rig()
        rig.model.openPalette(.items)
        rig.model.paletteHost.palette.type("kitchen")
        try await reach { rig.backend.searched == ["kitchen"] }
        rig.model.perform(.searchCommands)
        #expect(rig.model.paletteHost.palette.mode == .commands)
        #expect(rig.model.paletteHost.palette.text == "kitchen")
        try await reach { rig.backend.searched.count == 2 }
        rig.model.paletteHost.palette.toggleMode()
        #expect(rig.model.paletteHost.palette.mode == .items)
        #expect(rig.model.paletteHost.palette.text == "kitchen")
    }

    @Test func searchItemsOpensThePaletteOnItems() throws {
        let rig = try Rig()
        rig.model.perform(.searchItems)
        #expect(rig.model.paletteHost.palette.isShown)
        #expect(rig.model.paletteHost.palette.mode == .items)
    }

    @Test func theLibraryScopeSearchesTheLibraryOnly() async throws {
        let rig = try Rig()
        rig.preferences.searchScope = .library
        rig.model.openPalette(.items)
        rig.model.paletteHost.palette.type("tram")
        try await reach { !rig.backend.searchedTiers.isEmpty }
        #expect(rig.backend.searchedTiers == [.library])
    }

    @Test func returnWithNothingFoundMakesANoteNamedWithTheWordsAndOpensIt() async throws {
        let rig = try Rig()
        rig.backend.searchHits["azulejo workshop booking"] = []
        rig.model.openPalette(.items)
        rig.model.paletteHost.palette.type("  azulejo workshop booking ")
        try await reach { rig.model.paletteHost.palette.foundNothing }
        rig.model.paletteHost.runChosen()
        #expect(!rig.model.paletteHost.palette.isShown)
        try await reach { !rig.backend.made.isEmpty && rig.hub.openItemID != nil }
        #expect(rig.backend.made == [NewItemDraft(type: "core.note", title: "azulejo workshop booking")])
        #expect(rig.hub.openItemID == "made-1")
    }

    @Test func returnWithNothingFoundOnATypesPageMakesThatTypeWhenATitleIsAllItNeeds() async throws {
        let rig = try Rig(place: .type("app.trip"))
        rig.backend.typeList.append(TypeEntry(id: "app.trip", label: "Trip", plural: "Trips"))
        rig.backend.forms["app.trip"] = NewItemForm()
        await rig.marfa.catalog.read()
        rig.model.sync()
        rig.backend.searchHits["porto weekend"] = []
        rig.model.openPalette(.items)
        try await reach { rig.model.paletteHost.newType == "app.trip" }
        #expect(rig.model.paletteHost.newTypeName == "Trip")
        rig.model.paletteHost.palette.type("porto weekend")
        try await reach { rig.model.paletteHost.palette.foundNothing }
        rig.model.paletteHost.runChosen()
        try await reach { !rig.backend.made.isEmpty }
        #expect(rig.backend.made == [NewItemDraft(type: "app.trip", title: "porto weekend")])
    }

    @Test func returnWithNothingFoundOnATypesPageMakesANoteWhenTheTypeNeedsMoreThanATitle() async throws {
        let rig = try Rig(place: .type("app.plant"))
        rig.backend.typeList.append(TypeEntry(id: "app.plant", label: "Plant", plural: "Plants"))
        rig.backend.forms["app.plant"] = NewItemForm(
            fields: [NewItemField(name: "species", label: "Species", kind: .text, required: true)])
        await rig.marfa.catalog.read()
        rig.model.sync()
        rig.backend.searchHits["fern"] = []
        rig.model.openPalette(.items)
        rig.model.paletteHost.palette.type("fern")
        try await reach { rig.model.paletteHost.palette.foundNothing }
        rig.model.paletteHost.runChosen()
        try await reach { !rig.backend.made.isEmpty }
        #expect(rig.backend.made == [NewItemDraft(type: "core.note", title: "fern")])
        #expect(rig.model.paletteHost.newTypeName == "Note")
    }

    /// Return with nothing found starts a make for the words, typed with the spaces round them.
    private func startMake(_ rig: Rig, typing words: String = "  kiln booking ") async throws {
        rig.backend.searchHits["kiln booking"] = []
        rig.model.openPalette(.items)
        rig.model.paletteHost.palette.type(words)
        try await reach { rig.model.paletteHost.palette.foundNothing }
        rig.model.paletteHost.runChosen()
    }

    @Test func aMakeThatFailsReportsTheWordsAsTypedWithTheReasonAndLeavesThePaletteAlone() async throws {
        let rig = try Rig()
        let unsaved = rig.model.services.unsavedText
        let told = ToldReports(unsaved)
        rig.backend.makeError = NewItemProblem.needsTitle
        try await startMake(rig)
        try await reach { !told.reports.isEmpty }
        #expect(told.reports.map(\.text) == ["  kiln booking "])
        #expect(told.reports.first?.failures.map(\.reason) == ["Title is required"])
        #expect(!rig.model.paletteHost.palette.isShown)
        #expect(rig.model.paletteHost.palette.text == "")
        #expect(unsaved.count == 1)
        #expect(await unsaved.flushAll(reportShown: true).failures.map(\.name) == [ShellWords.newItem.string])
    }

    @Test func theWordsTypedAfterReturnAreNeverReopenedOrCleared() async throws {
        let rig = try Rig()
        let told = ToldReports(rig.model.services.unsavedText)
        rig.backend.makeError = NewItemProblem.needsTitle
        let gate = AsyncStream<Void>.makeStream()
        rig.backend.holdNextMake = gate.stream
        try await startMake(rig)
        rig.model.openPalette(.items)
        rig.model.paletteHost.palette.type("something else")
        gate.continuation.yield()
        try await reach { !told.reports.isEmpty }
        #expect(rig.model.paletteHost.palette.isShown)
        #expect(rig.model.paletteHost.palette.text == "something else")
        #expect(told.reports.map(\.text) == ["  kiln booking "])
    }

    @Test func aMakeThatNeverAnswersReportsTheWordsOnceThePatiencePasses() async throws {
        let rig = try Rig(unsavedText: UnsavedText(timeout: .milliseconds(50)))
        let told = ToldReports(rig.model.services.unsavedText)
        let gate = AsyncStream<Void>.makeStream()
        rig.backend.holdNextMake = gate.stream
        try await startMake(rig)
        try await reach { !told.reports.isEmpty }
        #expect(told.reports.map(\.text) == ["  kiln booking "])
        gate.continuation.finish()
    }

    @Test func aQuitWhileTheMakeRunsWaitsForItAndThenHoldsNothing() async throws {
        let rig = try Rig()
        let unsaved = rig.model.services.unsavedText
        let gate = AsyncStream<Void>.makeStream()
        rig.backend.holdNextMake = gate.stream
        try await startMake(rig)
        #expect(unsaved.count == 1)
        let probe = FlushProbe(unsaved)
        let flushing = Task { await unsaved.flushAll(reportShown: true) }
        try await reach { probe.asked == 1 }
        gate.continuation.yield()
        #expect(await flushing.value.canProceed)
        try await reach { rig.hub.openItemID != nil }
        probe.remove()
        #expect(unsaved.count == 0)
    }

    @Test func aQuitWhileTheMakeRunsListsTheWordsWhenItFails() async throws {
        let rig = try Rig()
        let unsaved = rig.model.services.unsavedText
        rig.backend.makeError = NewItemProblem.needsTitle
        let gate = AsyncStream<Void>.makeStream()
        rig.backend.holdNextMake = gate.stream
        try await startMake(rig)
        let probe = FlushProbe(unsaved)
        let flushing = Task { await unsaved.flushAll(reportShown: true) }
        try await reach { probe.asked == 1 }
        gate.continuation.yield()
        let report = await flushing.value
        #expect(report.failures == [.init(name: ShellWords.newItem.string, reason: "Title is required")])
    }

    @Test func aMakeThatSucceedsLeavesNothingRegisteredAndNothingReported() async throws {
        let rig = try Rig()
        let unsaved = rig.model.services.unsavedText
        let told = ToldReports(unsaved)
        try await startMake(rig)
        try await reach { rig.hub.openItemID != nil }
        #expect(rig.backend.made == [NewItemDraft(type: "core.note", title: "kiln booking")])
        #expect(unsaved.count == 0)
        #expect(told.reports.isEmpty)
    }

    @Test func returnOpensTheChosenResultAndCloses() async throws {
        let rig = try Rig(world: [.make("hit")])
        rig.model.openPalette(.items)
        rig.model.paletteHost.palette.type("plan")
        try await reach { rig.model.paletteHost.palette.foundWords == "plan" }
        rig.model.paletteHost.runChosen()
        #expect(!rig.model.paletteHost.palette.isShown)
        #expect(!rig.model.paletteHost.palette.changeFades)
        #expect(rig.hub.openItemID == "hit")
        #expect(rig.marfa.recent.ids == ["hit"])
    }

    @Test func commandReturnOpensTheChosenResultInAWindowOfItsOwn() async throws {
        let rig = try Rig(world: [.make("hit")])
        rig.model.openPalette(.items)
        rig.model.paletteHost.palette.type("plan")
        try await reach { rig.model.paletteHost.palette.foundWords == "plan" }
        rig.model.paletteHost.openChosenInNewWindow()
        #expect(rig.model.pendingWindow?.itemID == "hit")
    }
}

@MainActor
struct PaletteChoiceTests {
    private let entries: [PaletteEntry] = [.command(.goHome), .command(.goAllItems), .command(.goBin)]

    @Test func theArrowsMoveTheChoiceAndStopAtTheEnds() {
        let palette = PaletteModel { _ in [] }
        #expect(palette.chosen(in: entries) == .command(.goHome))
        palette.move(by: -1, in: entries)
        #expect(palette.chosen(in: entries) == .command(.goHome))
        palette.move(by: 1, in: entries)
        palette.move(by: 1, in: entries)
        palette.move(by: 1, in: entries)
        #expect(palette.chosen(in: entries) == .command(.goBin))
    }

    @Test func thePointerChoosesOnlyWhenItMoves() {
        let palette = PaletteModel { _ in [] }
        let home = entries[0].id
        let bin = entries[2].id
        palette.pointer(at: CGPoint(x: 10, y: 10), over: bin)
        #expect(palette.chosen(in: entries) == .command(.goHome))
        // The list scrolls a row under the pointer, which has not moved.
        palette.pointer(at: CGPoint(x: 10, y: 10), over: home)
        palette.pointer(at: CGPoint(x: 10, y: 10), over: bin)
        #expect(palette.chosen(in: entries) == .command(.goHome))
        palette.pointer(at: CGPoint(x: 10, y: 14), over: bin)
        #expect(palette.chosen(in: entries) == .command(.goBin))
    }

    @Test func escapeClosesActionsFirstThenThePalette() {
        let palette = PaletteModel { _ in [] }
        palette.show(.items)
        palette.toggleActions(on: "item:a")
        #expect(palette.actionsShown)
        palette.escape()
        #expect(!palette.actionsShown)
        #expect(palette.isShown)
        palette.escape()
        #expect(!palette.isShown)
        #expect(palette.changeFades)
    }

    @Test func actionsOpenOnlyForAResult() {
        let palette = PaletteModel { _ in [] }
        palette.show(.items)
        palette.toggleActions(on: nil)
        #expect(!palette.actionsShown)
    }

    @Test func thePointerLeavesTheChoiceAloneWhileActionsIsOpen() {
        let palette = PaletteModel { _ in [] }
        palette.show(.items)
        palette.pointer(at: .zero, over: entries[0].id)
        palette.toggleActions(on: entries[0].id)
        palette.pointer(at: CGPoint(x: 5, y: 5), over: entries[2].id)
        #expect(palette.chosen(in: entries) == .command(.goHome))
    }

    @Test func typingInActionsNarrowsByTheStartOfAWord() async throws {
        let rig = try Rig(world: [.make("hit")])
        rig.model.openPalette(.items)
        rig.model.paletteHost.palette.type("plan")
        try await reach { rig.model.paletteHost.palette.foundWords == "plan" }
        guard let item = rig.model.paletteHost.actionsItem else {
            Issue.record("no result chosen")
            return
        }
        let everyAction: [[PaletteAction]] = [[.open, .openInNewWindow, .copyLink, .favourite], [.moveToBin]]
        #expect(rig.model.paletteHost.actions(for: item) == everyAction)
        rig.model.paletteHost.toggleActions()
        rig.model.paletteHost.palette.typeAction("co")
        #expect(rig.model.paletteHost.actions(for: item) == [[.copyLink]])
        rig.model.paletteHost.palette.typeAction("export")
        #expect(rig.model.paletteHost.actions(for: item).isEmpty)
    }

    @Test func anActionActsOnTheChosenResultAndCloses() async throws {
        let rig = try Rig(world: [.make("hit"), .make("other")])
        rig.model.sync()
        rig.model.openPalette(.items)
        rig.model.paletteHost.palette.type("plan")
        try await reach { rig.model.paletteHost.palette.foundWords == "plan" }
        guard let item = rig.model.paletteHost.actionsItem else {
            Issue.record("no result chosen")
            return
        }
        rig.model.paletteHost.perform(.favourite, on: item)
        #expect(!rig.model.paletteHost.palette.isShown)
        try await reach { !rig.backend.applied.isEmpty }
        #expect(rig.backend.applied.first?.0 == .addTag(ItemDetail.favouriteTag))
        #expect(rig.backend.applied.first?.1 == ["hit"])
    }
}
