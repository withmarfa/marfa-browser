import BrowserCore
import BrowserDesign
import Foundation
import Marfa
import TestSupport
import Testing

@testable import BrowserShell

/// What Quick Add handed on when it closed.
@MainActor
final class QuickAddOutcome {
    var added: [(MadeItem, NewItemDraft, Bool)] = []
    var closed = 0
    var addText: [NewItemDraft] = []
    var addTextNames: [[String: String]] = []
}

@MainActor
private struct QuickRig {
    let model: QuickAddModel
    let backend: FakeBackend
    let unsaved: UnsavedText
    let outcome = QuickAddOutcome()
    let told: ToldReports
    let defaults: UserDefaults

    init(
        type: String = "core.note", tags: [TagUse] = [], offers: [QuickAddModel.Offer] = [],
        forms: [String: NewItemForm] = [:], withAddText: Bool = false, recent: [String] = []
    ) async throws {
        backend = FakeBackend()
        backend.forms = forms
        unsaved = UnsavedText()
        told = ToldReports(unsaved)
        defaults = try ScratchDefaults.make("quick-add")
        let recentTypes = RecentTypes(defaults: defaults, instanceID: "instance-a")
        for type in recent.reversed() { recentTypes.made(type) }
        let outcome = outcome
        var addText: (@MainActor (NewItemDraft, [String: String]) -> Void)?
        if withAddText {
            addText = { @MainActor draft, names in
                outcome.addText.append(draft)
                outcome.addTextNames.append(names)
            }
        }
        model = QuickAddModel(
            type: type, types: Self.types, tags: tags, recent: recentTypes, offers: offers, maker: backend,
            search: backend, unsaved: unsaved,
            onAdded: { made, draft, open in outcome.added.append((made, draft, open)) },
            onClose: { outcome.closed += 1 }, onAddText: addText)
        model.appear()
        try await reach { model.form != nil }
    }

    static let types = [
        TypeEntry(id: "core.note", label: "Note", plural: "Notes"),
        TypeEntry(id: "core.task", label: "Task", plural: "Tasks"),
        TypeEntry(id: "core.collection", label: "Collection", plural: "Collections"),
        TypeEntry(id: "app.plant", label: "Plant", plural: "Plants"),
        TypeEntry(id: "core.image", label: "Image", plural: "Images", creatable: false),
        TypeEntry(id: "core.file.audio", label: "Audio", plural: "Audio", unsettable: ["File"]),
    ]

    static let noteForm = NewItemForm(
        bodyField: "body",
        fields: [
            NewItemField(name: "language", label: "Language", kind: .text),
            NewItemField(name: "notes", label: "Notes", kind: .text),
            NewItemField(
                name: "mood", label: "Mood",
                kind: .choice([PropertyChoice(value: "calm"), PropertyChoice(value: "busy")])),
            NewItemField(name: "due", label: "Due", kind: .date),
        ])

    /// Types `text` one character at a time, as the field reports each key.
    func type(_ text: String) {
        for character in text { model.title += String(character) }
    }

    func typeAtEnd(_ text: String) {
        for character in text { model.endText += String(character) }
    }

    /// The title with three chips, as M26 draws it: Parent, Tag, Language.
    func withThreeChips() {
        type("Ask about the tile workshop")
        model.choose(offer: .init(id: "p", type: "core.note", title: "Lisbon in May"))
        model.choose(tag: "lisbon-2027")
        if let language = model.form?.field("language") { model.choose(field: language) }
        typeAtEnd("Portuguese")
        model.press(.returnKey)
    }
}

// MARK: The line

@MainActor
struct QuickAddLineTests {
    @Test func aPrefixTypedAfterASpaceStartsAChipAndLeavesTheTitleAsTyped() async throws {
        let rig = try await QuickRig(tags: [TagUse(name: "azulejos", count: 3)])
        rig.type("Ask about the tile workshop #")
        #expect(rig.model.title == "Ask about the tile workshop ")
        #expect(rig.model.token?.prefix == .tag)
        #expect(rig.model.cursor == .end)
        rig.typeAtEnd("azu")
        #expect(rig.model.matches.map(\.title) == ["azulejos", "New Tag “azu”"])
        rig.model.press(.returnKey)
        #expect(rig.model.title == "Ask about the tile workshop")
        #expect(rig.model.chips.map(\.kind) == [.tag("azulejos")])
        #expect(rig.model.token == nil)
    }

    @Test func aPrefixInsideAWordIsPartOfTheTitle() async throws {
        let rig = try await QuickRig()
        rig.type("C#")
        #expect(rig.model.title == "C#")
        #expect(rig.model.token == nil)
    }

    @Test func aNewTagIsMadeFromTheWordsWhenNothingMatches() async throws {
        let rig = try await QuickRig()
        rig.type("Tiles #")
        rig.typeAtEnd("azulejos ")
        rig.model.press(.returnKey)
        #expect(rig.model.chips.map(\.kind) == [.tag("azulejos")])
    }

    @Test func escapeOnAChipBeingTypedPutsTheWordsBackInTheTitle() async throws {
        let rig = try await QuickRig()
        rig.type("Issue #")
        rig.typeAtEnd("31")
        rig.model.press(.escape)
        #expect(rig.model.title == "Issue #31")
        #expect(rig.model.token == nil)
        #expect(rig.outcome.closed == 0)
    }

    @Test func atChoosesAParentOrACollectionByWhatTheItemIs() async throws {
        let rig = try await QuickRig(offers: [
            .init(id: "c", type: "core.collection", title: "Lisbon, May 2027"),
            .init(id: "n", type: "core.note", title: "Lisbon in May: what we decided"),
        ])
        rig.type("Tiles @")
        #expect(rig.model.matches.map(\.title) == ["Lisbon, May 2027", "Lisbon in May: what we decided"])
        #expect(rig.model.matches.map(\.detail) == ["Collection", "Note"])
        rig.model.press(.returnKey)
        rig.type(" @")
        rig.model.press(.down)
        rig.model.press(.returnKey)
        #expect(rig.model.chips.map(\.kind) == [.collection(id: "c"), .parent(id: "n")])
        #expect(rig.model.chips.map(\.label) == ["Collection", "Parent"])
        let draft = rig.model.draft
        #expect(draft.collections == ["c"])
        #expect(draft.parent == "n")
    }

    @Test func atSearchesTheMarfaForWhatIsTyped() async throws {
        let rig = try await QuickRig()
        rig.type("Tiles @")
        rig.typeAtEnd("lis")
        try await reach { !rig.model.matches.isEmpty }
        #expect(rig.backend.searched == ["lis"])
        #expect(rig.model.matches.first?.kind == .item(id: "hit", type: "core.note"))
    }

    @Test func aSecondParentReplacesTheFirst() async throws {
        let rig = try await QuickRig()
        rig.model.choose(offer: .init(id: "a", type: "core.note", title: "A"))
        rig.model.choose(offer: .init(id: "b", type: "core.note", title: "B"))
        #expect(rig.model.chips.map(\.kind) == [.parent(id: "b")])
    }

    @Test func slashOffersTheTypesOwnFieldsThenTakesAValue() async throws {
        let rig = try await QuickRig(forms: ["core.note": QuickRig.noteForm])
        rig.type("Tiles /")
        #expect(rig.model.matches.map(\.title) == ["Language", "Notes", "Mood"])
        rig.typeAtEnd("lan")
        #expect(rig.model.matches.map(\.title) == ["Language"])
        rig.model.press(.returnKey)
        #expect(rig.model.token?.field?.name == "language")
        rig.typeAtEnd("Portuguese ")
        rig.model.press(.returnKey)
        #expect(rig.model.chips.map(\.kind) == [.property(name: "language")])
        #expect(rig.model.draft.properties["language"] == .text("Portuguese "))
        #expect(rig.model.propertyOffers.map(\.name) == ["notes", "mood"])
    }

    @Test func aChoiceFieldOffersItsWords() async throws {
        let rig = try await QuickRig(forms: ["core.note": QuickRig.noteForm])
        rig.type("Tiles /")
        rig.typeAtEnd("mood")
        rig.model.press(.returnKey)
        #expect(rig.model.matches.map(\.title) == ["calm", "busy"])
        rig.model.press(.down)
        rig.model.press(.returnKey)
        #expect(rig.model.chips.first?.value == "busy")
    }

    @Test func wordsTypedAfterTheChipsGoToTheTitle() async throws {
        let rig = try await QuickRig()
        rig.type("Tiles")
        rig.model.choose(tag: "azulejos")
        #expect(rig.model.cursor == .end)
        rig.typeAtEnd(" today")
        #expect(rig.model.title == "Tiles today")
        #expect(rig.model.cursor == .title)
    }
}

// MARK: Keys over chips (M26)

@MainActor
struct QuickAddKeyTests {
    private func rig() async throws -> QuickRig {
        let rig = try await QuickRig(forms: ["core.note": QuickRig.noteForm])
        rig.withThreeChips()
        #expect(rig.model.chips.count == 3)
        #expect(rig.model.cursor == .end)
        return rig
    }

    @Test func leftFromTheEndChoosesTheLastChipThenEachBefore() async throws {
        let rig = try await rig()
        #expect(rig.model.press(.left))
        #expect(rig.model.cursor == .chip(2))
        rig.model.press(.left)
        #expect(rig.model.cursor == .chip(1))
        rig.model.press(.left)
        rig.model.press(.left)
        #expect(rig.model.cursor == .title)
        #expect(!rig.model.press(.left))
    }

    @Test func rightFromTheTitlesEndChoosesTheFirstChipAndFromTheLastGoesToTheEnd() async throws {
        let rig = try await rig()
        rig.model.place(.title)
        #expect(!rig.model.press(.right, caretAtEnd: false))
        #expect(rig.model.cursor == .title)
        #expect(rig.model.press(.right, caretAtEnd: true))
        #expect(rig.model.cursor == .chip(0))
        rig.model.press(.right)
        rig.model.press(.right)
        rig.model.press(.right)
        #expect(rig.model.cursor == .end)
    }

    @Test func deleteOnAChosenChipRemovesItAndChoosesTheOneBefore() async throws {
        let rig = try await rig()
        rig.model.place(.chip(1))
        rig.model.press(.delete)
        #expect(rig.model.chips.map(\.label) == ["Parent", "Language"])
        #expect(rig.model.cursor == .chip(0))
        rig.model.press(.delete)
        #expect(rig.model.cursor == .title)
        #expect(rig.model.title == "Ask about the tile workshop")
    }

    @Test func deleteAfterTheLastChipChoosesItFirstAndRemovesItSecond() async throws {
        let rig = try await rig()
        rig.model.press(.delete)
        #expect(rig.model.chips.count == 3)
        #expect(rig.model.cursor == .chip(2))
        rig.model.press(.delete)
        #expect(rig.model.chips.count == 2)
    }

    @Test func returnOnAChosenChipOpensItsValueAndEscapePutsItBack() async throws {
        let rig = try await rig()
        rig.model.place(.chip(2))
        rig.model.press(.returnKey)
        #expect(rig.model.chips.count == 2)
        #expect(rig.model.token?.field?.name == "language")
        #expect(rig.model.endText == "Portuguese")
        rig.model.press(.escape)
        #expect(rig.model.chips.map(\.label) == ["Parent", "Tag", "Language"])
        #expect(rig.model.chips.last?.value == "Portuguese")
    }

    @Test func aChangedValueTakesTheChipsPlace() async throws {
        let rig = try await rig()
        rig.model.place(.chip(0))
        rig.model.press(.returnKey)
        rig.model.choose(offer: .init(id: "q", type: "core.note", title: "Porto"))
        #expect(rig.model.chips.map(\.value) == ["Porto", "lisbon-2027", "Portuguese"])
    }

    @Test func escapeWithAChipChosenUnchoosesItThenClosesKeepingNothing() async throws {
        let rig = try await rig()
        rig.model.place(.chip(1))
        rig.model.press(.escape)
        #expect(rig.model.cursor == .end)
        #expect(rig.outcome.closed == 0)
        rig.model.press(.escape)
        #expect(rig.outcome.closed == 1)
        #expect(rig.unsaved.count == 0)
        #expect(rig.backend.made.isEmpty)
        #expect(rig.told.reports.isEmpty)
    }

    @Test func typingWithAChipChosenTypesAtTheEndAndKeepsTheChip() async throws {
        let rig = try await rig()
        rig.model.place(.chip(1))
        rig.typeAtEnd("#")
        #expect(rig.model.chips.count == 3)
        #expect(rig.model.token?.prefix == .tag)
    }

    @Test func tabMovesThroughTheTypesAndOptionTabSwitchesLibraryAndFeed() async throws {
        let rig = try await QuickRig(recent: ["app.plant"])
        rig.model.tabMovesFocus = { false }
        #expect(rig.model.typeOffers.map(\.id) == ["core.note", "app.plant", "core.task", "core.collection"])
        rig.model.press(.tab)
        #expect(rig.model.type == "app.plant")
        rig.model.press(.shiftTab)
        rig.model.press(.shiftTab)
        #expect(rig.model.type == "core.collection")
        #expect(rig.model.tier == .library)
        rig.model.press(.optionTab)
        #expect(rig.model.tier == .feed)
    }

    @Test func theTypePillOffersOnlyTypesThatCanBeMadeHere() async throws {
        let rig = try await QuickRig(recent: ["core.file.audio"])
        #expect(!rig.model.typeOffers.map(\.id).contains("core.file.audio"))
        #expect(rig.model.allTypes.map(\.id) == ["core.collection", "core.note", "app.plant", "core.task"])
        rig.model.choose(type: "core.file.audio")
        #expect(rig.model.type == "core.note")
    }

    @Test func withFullKeyboardAccessTabMovesThroughTheControlsAndKeepsTheTypeAndTheKeyboardInQuickAdd() async throws {
        let rig = try await QuickRig(withAddText: true)
        rig.model.tabMovesFocus = { true }
        rig.type("Tiles")
        #expect(rig.model.stops == [.line, .type, .tier, .addText, .add, .addAndOpen])
        var visited: [QuickAddModel.Stop] = []
        for _ in 0..<6 {
            #expect(rig.model.press(.tab))
            visited.append(rig.model.stop)
        }
        #expect(visited == [.type, .tier, .addText, .add, .addAndOpen, .line])
        #expect(rig.model.type == "core.note")
    }

    @Test func withFullKeyboardAccessShiftTabFromEveryControlGoesToThePreviousOneAndWraps() async throws {
        let rig = try await QuickRig(withAddText: true)
        rig.model.tabMovesFocus = { true }
        rig.type("Tiles")
        let stops = rig.model.stops
        for (index, stop) in stops.enumerated() {
            rig.model.place(stop: stop)
            #expect(rig.model.press(.shiftTab))
            #expect(rig.model.stop == stops[(index + stops.count - 1) % stops.count])
        }
        #expect(rig.model.type == "core.note")
    }

    @Test func withFullKeyboardAccessAddIsOutOfTheOrderWhileItIsDimmed() async throws {
        let rig = try await QuickRig()
        rig.model.tabMovesFocus = { true }
        #expect(rig.model.stops == [.line, .type, .tier])
        rig.model.place(stop: .add)
        #expect(rig.model.stop == .line)
        rig.type("Tiles")
        rig.model.place(stop: .add)
        #expect(rig.model.stop == .add)
        rig.model.title = ""
        rig.model.place(stop: .add)
        #expect(rig.model.stop == .line)
    }
}

// MARK: Adding

@MainActor
struct QuickAddAddingTests {
    @Test func addIsDimmedUntilThereIsATitleAndSaysWhy() async throws {
        let rig = try await QuickRig()
        #expect(!rig.model.canAdd)
        #expect(rig.model.problem == .needsTitle)
        rig.type("  ")
        #expect(!rig.model.canAdd)
        rig.type("Tiles")
        #expect(rig.model.canAdd)
    }

    @Test func aRequiredFieldDimsAddWithItsName() async throws {
        let plant = NewItemForm(
            fields: [NewItemField(name: "species", label: "Species", kind: .text, required: true)])
        let rig = try await QuickRig(type: "app.plant", forms: ["app.plant": plant])
        rig.type("Fern")
        #expect(rig.model.problem == .needs(label: "Species"))
        #expect(ShellWords.newItemProblem(.needs(label: "Species")) == "Species is required")
        rig.model.press(.returnKey)
        await rig.model.action?.value
        #expect(rig.backend.made.isEmpty)
    }

    @Test func returnAddsTheDraftAndClosesWithANotice() async throws {
        let rig = try await QuickRig(forms: ["core.note": QuickRig.noteForm])
        rig.type("Ask about the tile workshop ")
        rig.model.choose(tag: "azulejos")
        rig.model.choose(offer: .init(id: "c", type: "core.collection", title: "Lisbon"))
        rig.model.setTier(.feed)
        rig.model.press(.returnKey)
        await rig.model.action?.value
        let draft = try #require(rig.backend.made.first)
        #expect(draft.title == "Ask about the tile workshop ")
        #expect(draft.tags == ["azulejos"])
        #expect(draft.collections == ["c"])
        #expect(draft.tier == .feed)
        #expect(rig.outcome.added.map(\.2) == [false])
        #expect(rig.unsaved.count == 0)
        #expect(RecentTypes(defaults: rig.defaults, instanceID: "instance-a").types == ["core.note"])
    }

    @Test func commandReturnAddsAndOpens() async throws {
        let rig = try await QuickRig()
        rig.type("Tiles")
        rig.model.press(.commandReturn)
        await rig.model.action?.value
        #expect(rig.outcome.added.map(\.2) == [true])
    }

    @Test func commandReturnFinishesAChipBeingTypedBeforeAdding() async throws {
        let rig = try await QuickRig()
        rig.type("Tiles #")
        rig.typeAtEnd("garden")
        rig.model.press(.commandReturn)
        await rig.model.action?.value
        let draft = try #require(rig.backend.made.first)
        #expect(draft.title == "Tiles")
        #expect(draft.tags == ["garden"])
        #expect(rig.outcome.added.map(\.2) == [true])
    }

    @Test func addAndOpenFinishesAChipBeingTypedBeforeAdding() async throws {
        let rig = try await QuickRig()
        rig.type("Tiles #")
        rig.typeAtEnd("garden")
        await rig.model.add(open: true)
        #expect(rig.backend.made.first?.tags == ["garden"])
    }

    @Test func aReopenedParentIsKeptByCommandReturn() async throws {
        let rig = try await QuickRig()
        rig.type("Tiles")
        rig.model.choose(offer: .init(id: "p", type: "core.note", title: "Lisbon in May"))
        rig.model.place(.chip(0))
        rig.model.press(.returnKey)
        #expect(rig.model.token?.editing != nil)
        // The search for the chip's words answers with another item, which must not take the parent's place.
        try await reach { !rig.model.matches.isEmpty }
        rig.model.press(.commandReturn)
        await rig.model.action?.value
        #expect(rig.backend.made.first?.parent == "p")
    }

    @Test func returnOnAReopenedChipLeftAsItWasPutsItBack() async throws {
        let rig = try await QuickRig()
        rig.type("Tiles")
        rig.model.choose(offer: .init(id: "p", type: "core.note", title: "Lisbon in May"))
        rig.model.place(.chip(0))
        rig.model.press(.returnKey)
        try await reach { !rig.model.matches.isEmpty }
        rig.model.press(.returnKey)
        #expect(rig.model.token == nil)
        #expect(rig.model.chips.map(\.kind) == [.parent(id: "p")])
    }

    @Test func aChipWithNothingToChooseIsLeftAsItIsAndNothingIsAdded() async throws {
        let rig = try await QuickRig(forms: ["core.note": QuickRig.noteForm])
        rig.type("Tiles /")
        rig.typeAtEnd("zzz")
        #expect(rig.model.matches.isEmpty)
        rig.model.press(.commandReturn)
        await rig.model.action?.value
        await rig.model.add(open: false)
        #expect(rig.backend.made.isEmpty)
        #expect(rig.outcome.added.isEmpty)
        #expect(rig.model.token?.prefix == .property)
        #expect(rig.model.endText == "zzz")
        #expect(rig.model.title == "Tiles ")
    }

    @Test func aParentFoundForEarlierWordsIsNotChosenByAKey() async throws {
        let rig = try await QuickRig(offers: [.init(id: "o", type: "core.note", title: "The open item")])
        rig.type("Tiles @")
        #expect(rig.model.matches.map(\.title) == ["The open item"])
        rig.typeAtEnd("Lis")
        rig.model.press(.commandReturn)
        await rig.model.action?.value
        #expect(rig.backend.made.isEmpty)
        #expect(rig.model.token?.words == "Lis")
        try await reach { rig.model.matches.map(\.title) != ["The open item"] }
        rig.model.press(.commandReturn)
        await rig.model.action?.value
        #expect(rig.backend.made.first?.parent == "hit")
    }

    @Test func addTextFinishesAChipBeingTypedOrHandsNothingOn() async throws {
        let rig = try await QuickRig(forms: ["core.note": QuickRig.noteForm], withAddText: true)
        rig.type("Tiles #")
        rig.typeAtEnd("garden")
        rig.model.press(.shiftReturn)
        #expect(rig.outcome.addText.map(\.tags) == [["garden"]])

        let stuck = try await QuickRig(forms: ["core.note": QuickRig.noteForm], withAddText: true)
        stuck.type("Tiles /")
        stuck.typeAtEnd("zzz")
        stuck.model.press(.shiftReturn)
        #expect(stuck.outcome.addText.isEmpty)
        #expect(stuck.model.endText == "zzz")
    }

    @Test func aFailedAddKeepsEverythingTypedAndSaysWhy() async throws {
        let rig = try await QuickRig()
        rig.backend.makeError = NewItemProblem.needs(label: "Species")
        rig.type("Fern")
        rig.model.choose(tag: "garden")
        await rig.model.add(open: false)
        #expect(rig.model.failure == "Species is required")
        #expect(rig.model.title == "Fern")
        #expect(rig.model.chips.count == 1)
        #expect(rig.outcome.added.isEmpty)
        #expect(rig.unsaved.count == 1)
    }

    @Test func addTextIsOfferedOnlyWithAPageToOpenAndHandsOnTheDraft() async throws {
        let without = try await QuickRig()
        #expect(!without.model.offersAddText)
        without.type("Tiles")
        without.model.press(.shiftReturn)
        #expect(without.model.title == "Tiles")

        let with = try await QuickRig(withAddText: true)
        with.type("Tiles")
        with.model.press(.shiftReturn)
        #expect(with.outcome.addText.map(\.title) == ["Tiles"])
        #expect(with.unsaved.count == 0)
        #expect(with.backend.made.isEmpty)
    }

    @Test func aClickOutsideClosesOnlyWithNothingTyped() async throws {
        let rig = try await QuickRig()
        rig.type("T")
        rig.model.clickedOutside()
        #expect(rig.outcome.closed == 0)
        let empty = try await QuickRig()
        empty.model.clickedOutside()
        #expect(empty.outcome.closed == 1)
    }
}

// MARK: What is typed is never lost and never added by itself

@MainActor
struct QuickAddUnsavedTextTests {
    @Test func itRegistersOnlyWhileItHoldsWords() async throws {
        let rig = try await QuickRig()
        #expect(rig.unsaved.count == 0)
        rig.type("T")
        #expect(rig.unsaved.count == 1)
        rig.model.title = ""
        #expect(rig.unsaved.count == 0)
        rig.model.choose(tag: "azulejos")
        #expect(rig.unsaved.count == 1)
    }

    @Test func aQuitIsToldItIsNotAddedAndNothingIsMade() async throws {
        let rig = try await QuickRig()
        rig.type("Ask about the tile workshop")
        let report = await rig.unsaved.flushAll(reportShown: true)
        #expect(report.failures.map(\.name) == ["Quick Add"])
        #expect(report.failures.map(\.reason) == [ShellWords.quickAddNotAdded.string])
        #expect(rig.backend.made.isEmpty)
        #expect(rig.unsaved.count == 1)
    }

    @Test func whenTheViewGoesWhatWasTypedIsReportedWithItsTextAndStaysListed() async throws {
        let rig = try await QuickRig(forms: ["core.note": QuickRig.noteForm])
        rig.withThreeChips()
        rig.type(" now")
        await rig.model.disappear()?.value
        let report = try #require(rig.told.reports.first)
        #expect(
            report.text
                == "Ask about the tile workshop now\nParent: Lisbon in May\nTag: lisbon-2027\nLanguage: Portuguese")
        #expect(report.failures.map(\.reason) == [ShellWords.quickAddNotAdded.string])
        #expect(rig.unsaved.count == 1)
        #expect(rig.backend.made.isEmpty)
        #expect(rig.outcome.added.isEmpty)
        let quit = await rig.unsaved.flushAll(reportShown: true)
        #expect(quit.failures.map(\.name) == ["Quick Add"])
        #expect(rig.backend.made.isEmpty)
    }

    @Test func aChipBeingTypedIsInTheReport() async throws {
        let rig = try await QuickRig()
        rig.type("Tiles #")
        rig.typeAtEnd("azu")
        await rig.model.disappear()?.value
        #expect(rig.told.reports.first?.text == "Tiles \n#azu")
    }

    @Test func theViewGoingWithNothingTypedReportsNothing() async throws {
        let rig = try await QuickRig()
        await rig.model.disappear()?.value
        #expect(rig.told.reports.isEmpty)
        #expect(rig.unsaved.count == 0)
    }

    @Test func escapeKeepsNothingAndReportsNothing() async throws {
        let rig = try await QuickRig()
        rig.type("Tiles")
        rig.model.press(.escape)
        await rig.model.disappear()?.value
        #expect(rig.unsaved.count == 0)
        #expect(rig.told.reports.isEmpty)
        #expect(rig.backend.made.isEmpty)
    }

    @Test func aQuitDuringAnAddWaitsForItAndCountsItKept() async throws {
        let rig = try await QuickRig()
        let (gate, open) = AsyncStream<Void>.makeStream()
        rig.backend.holdNextMake = gate
        rig.type("Tiles")
        let adding = Task { await rig.model.add(open: false) }
        try await reach { rig.model.isAdding }
        let probe = FlushProbe(rig.unsaved)
        let quit = Task { await rig.unsaved.flushAll(reportShown: true) }
        try await reach { probe.asked == 1 }
        open.yield()
        #expect(await quit.value.canProceed)
        await adding.value
        #expect(rig.backend.made.count == 1)
        probe.remove()
        #expect(rig.unsaved.count == 0)
    }
}

// MARK: Adding files

/// Real files in a folder of their own, for what the dialog reads from disk.
struct ScratchFiles: Sendable {
    let directory = FileManager.default.temporaryDirectory.appending(path: "files-\(UUID().uuidString)")

    init() { try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true) }

    /// Makes a small file for each name, and gives where each is.
    func files(_ names: [String]) -> [URL] {
        names.map { name in
            let url = directory.appending(path: name)
            try? Data(name.utf8).write(to: url)
            return url
        }
    }

    func remove() { try? FileManager.default.removeItem(at: directory) }
}

@MainActor
final class AddFilesModelTests {
    private let scratch = ScratchFiles()

    deinit { scratch.remove() }

    private func files(_ names: String...) -> [URL] { scratch.files(names) }

    private func model(
        _ backend: FakeBackend, _ files: [URL], destination: AddFilesModel.Destination? = nil,
        afterTry: @escaping @MainActor (AddFilesResult) -> Void = { _ in }
    ) -> AddFilesModel {
        AddFilesModel(files: files, destination: destination, maker: backend, afterTry: afterTry)
    }

    @Test func rowsShowAtOnceAndTheirCopiesArriveAsTheMarfaAnswers() async throws {
        let backend = FakeBackend()
        backend.fileCopies = ["azulejos.jpg": .held(count: 1), "locked.heic": .unreadable]
        let model = model(backend, files("azulejos.jpg", "ferry-times.pdf", "locked.heic"))
        #expect(model.rows.map(\.name) == ["azulejos.jpg", "ferry-times.pdf", "locked.heic"])
        #expect(model.rows.allSatisfy { $0.copies == nil })
        #expect(model.rows.map(\.type) == ["core.image", "core.pdf", "core.image"])
        model.start()
        try await reach { model.check == .done }
        #expect(model.rows.map(\.copies) == [.held(count: 1), .notHeld, .unreadable])
        #expect(model.heldCount == 1)
        #expect(model.toAdd.map(\.name) == ["ferry-times.pdf"])
        #expect(model.isSkipped(model.rows[0]))
        model.skipHeld = false
        #expect(model.toAdd.map(\.name) == ["azulejos.jpg", "ferry-times.pdf"])
        #expect(!model.isSkipped(model.rows[0]))
        #expect(model.isSkipped(model.rows[2]))
    }

    @Test func manyFilesAreCheckedAFewAtATime() async throws {
        let backend = FakeBackend()
        let many = scratch.files((0..<20).map { "f\($0).txt" })
        let model = model(backend, many)
        model.start()
        try await reach { model.check == .done }
        #expect(backend.copiesAsked.map(\.count) == [8, 8, 4])
    }

    @Test func offlineNothingIsCheckedAndEveryFileIsAdded() async throws {
        let backend = FakeBackend()
        backend.copiesOffline = true
        backend.fileCopies = ["a.txt": .held(count: 1)]
        let model = model(backend, files("a.txt", "b.txt"))
        model.start()
        try await reach { model.check == .unavailable }
        #expect(model.toAdd.count == 2)
    }

    @Test func addAddsOnlyWhatIsNotSkippedAndJoinsTheCollection() async throws {
        let backend = FakeBackend()
        backend.fileCopies = ["azulejos.jpg": .held(count: 2)]
        var result: AddFilesResult?
        let model = model(
            backend, files("azulejos.jpg", "ferry-times.pdf", "miradouro.heic"),
            destination: .init(id: "c", name: "Lisbon, May 2027"), afterTry: { result = $0 })
        model.start()
        try await reach { model.check == .done }
        await model.add()
        #expect(backend.added.map(\.lastPathComponent) == ["ferry-times.pdf", "miradouro.heic"])
        #expect(backend.addedTo == ["c", "c"])
        #expect(result?.added.count == 2)
        #expect(result?.skipped == 1)
    }

    @Test func aFileThatFailsNeverStopsTheOthersAndStaysListedWithItsReason() async throws {
        let backend = FakeBackend()
        backend.failingFiles = ["a.txt"]
        var result: AddFilesResult?
        let model = model(backend, files("a.txt", "b.txt"), afterTry: { result = $0 })
        await model.add()
        #expect(result?.added == ["file-1"])
        #expect(result?.failures.map(\.name) == ["a.txt"])
        #expect(result?.failures.first?.reason == FakeFailure().localizedDescription)
        #expect(model.rows.map(\.name) == ["a.txt"])
        #expect(model.rows.first?.failure == FakeFailure().localizedDescription)
    }

    @Test func aFailedFileIsTriedAgainWithoutChoosingItAgain() async throws {
        let backend = FakeBackend()
        backend.failingFiles = ["a.txt"]
        var result: AddFilesResult?
        let model = model(backend, files("a.txt", "b.txt"), afterTry: { result = $0 })
        await model.add()
        #expect(model.toAdd.map(\.name) == ["a.txt"])
        backend.failingFiles = []
        await model.add()
        #expect(backend.added.map(\.lastPathComponent) == ["b.txt", "a.txt"])
        #expect(result?.failures.isEmpty == true)
        #expect(result?.added.count == 2)
        #expect(model.rows.isEmpty)
    }

    /// A folder, a package and a file with no permissions on disk, beside a file that can be added.
    private struct Entries {
        let directory: URL
        let folder: URL
        let package: URL
        let locked: URL
        let file: URL

        init() throws {
            let manager = FileManager.default
            directory = manager.temporaryDirectory.appending(path: "entries-\(UUID().uuidString)")
            folder = directory.appending(path: "Ferry timetables")
            package = directory.appending(path: "Ferry.app")
            locked = directory.appending(path: "locked.heic")
            file = directory.appending(path: "azulejos.jpg")
            try manager.createDirectory(at: folder, withIntermediateDirectories: true)
            try manager.createDirectory(at: package.appending(path: "Contents"), withIntermediateDirectories: true)
            try Data("tiles".utf8).write(to: file)
            try Data("locked".utf8).write(to: locked)
            try manager.setAttributes([.posixPermissions: 0], ofItemAtPath: locked.path)
        }

        func remove() throws {
            try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: locked.path)
            try FileManager.default.removeItem(at: directory)
        }
    }

    @Test func aFolderAPackageAndAnUnreadableFileAreRowsThatCannotBeAddedAtOnce() async throws {
        let entries = try Entries()
        defer { try? entries.remove() }
        let backend = FakeBackend()
        var result: AddFilesResult?
        let model = model(
            backend, [entries.folder, entries.package, entries.locked, entries.file], afterTry: { result = $0 })
        #expect(model.rows.map(\.refusal) == [.notAFile, .notAFile, .unreadable, nil])
        #expect(
            model.rows.map(\.problem) == [
                ShellWords.fileNotAFile.string, ShellWords.fileNotAFile.string, ShellWords.fileUnreadable.string, nil,
            ])
        #expect(model.rows.map { model.isSkipped($0) } == [true, true, true, false])
        #expect(model.toAdd.map(\.name) == ["azulejos.jpg"])
        #expect(model.addableCount == 1)
        model.start()
        try await reach { model.check == .done }
        #expect(backend.copiesAsked == [[entries.file]])
        await model.add()
        #expect(backend.added == [entries.file])
        #expect(result?.skipped == 0)
        #expect(result?.failures.isEmpty == true)
    }

    @Test func anEntryTheMarfaAnswersCannotBeAddedIsLeftOutOfTheCountAndNeverSent() async throws {
        let backend = FakeBackend()
        backend.fileCopies = ["odd": .notAFile, "locked.heic": .unreadable, "azulejos.jpg": .held(count: 1)]
        var result: AddFilesResult?
        let model = model(
            backend, files("odd", "locked.heic", "azulejos.jpg", "ferry-times.pdf"), afterTry: { result = $0 })
        model.start()
        try await reach { model.check == .done }
        #expect(model.rows.map(\.refusal) == [.notAFile, .unreadable, nil, nil])
        #expect(model.addableCount == 2)
        #expect(model.heldCount == 1)
        #expect(model.toAdd.map(\.name) == ["ferry-times.pdf"])
        await model.add()
        #expect(backend.added.map(\.lastPathComponent) == ["ferry-times.pdf"])
        #expect(result?.skipped == 1)
    }

    @Test func whenEveryEntryCannotBeAddedNothingIsToAdd() async throws {
        let entries = try Entries()
        defer { try? entries.remove() }
        let backend = FakeBackend()
        let model = model(backend, [entries.folder, entries.package, entries.locked])
        #expect(model.toAdd.isEmpty)
        #expect(model.addableCount == 0)
        await model.add()
        #expect(backend.added.isEmpty)
        #expect(await model.finished() == .kept)
    }

    @Test func aFolderDroppedOnTheDialogJoinsAsARowThatCannotBeAdded() async throws {
        let entries = try Entries()
        defer { try? entries.remove() }
        let backend = FakeBackend()
        let model = model(backend, [entries.file])
        model.start()
        try await reach { model.check == .done }
        #expect(model.append([entries.folder, entries.package]))
        #expect(model.rows.map(\.refusal) == [nil, .notAFile, .notAFile])
        try await reach { model.check == .done }
        #expect(model.toAdd.map(\.name) == ["azulejos.jpg"])
        #expect(backend.copiesAsked == [[entries.file]])
    }

    @Test func offlineAFolderStillCannotBeAdded() async throws {
        let entries = try Entries()
        defer { try? entries.remove() }
        let backend = FakeBackend()
        backend.copiesOffline = true
        let model = model(backend, [entries.folder, entries.file])
        model.start()
        try await reach { model.check == .unavailable }
        #expect(model.toAdd.map(\.name) == ["azulejos.jpg"])
    }

    @Test(arguments: [false, true])
    func aSymbolicLinkToAFileIsAddedAsTheFileItNames(offline: Bool) async throws {
        let target = try #require(files("azulejos.jpg").first)
        let link = scratch.directory.appending(path: "Holiday tiles")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        let resolved = target.resolvingSymlinksInPath()
        let backend = FakeBackend()
        backend.copiesOffline = offline
        let model = model(backend, [link])
        #expect(model.rows.map(\.file) == [resolved])
        #expect(model.rows.map(\.refusal) == [nil])
        #expect(model.rows.map(\.type) == ["core.image"])
        model.start()
        try await reach { model.check == (offline ? .unavailable : .done) }
        #expect(backend.copiesAsked == [[resolved]])
        await model.add()
        #expect(backend.added == [resolved])
    }

    @Test func aSymbolicLinkAndTheFileItNamesJoinTheListOnce() async throws {
        let target = try #require(files("azulejos.jpg").first)
        let link = scratch.directory.appending(path: "Holiday tiles")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        let model = model(FakeBackend(), [target, link])
        #expect(model.rows.map(\.file) == [target.resolvingSymlinksInPath()])
    }

    @Test(arguments: [false, true])
    func aSymbolicLinkToAFolderIsARowThatCannotBeAdded(offline: Bool) async throws {
        let entries = try Entries()
        defer { try? entries.remove() }
        let link = entries.directory.appending(path: "Shortcut")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: entries.folder)
        let backend = FakeBackend()
        backend.copiesOffline = offline
        let model = model(backend, [link, entries.file])
        #expect(model.rows.map(\.refusal) == [.notAFile, nil])
        model.start()
        try await reach { model.check == (offline ? .unavailable : .done) }
        await model.add()
        #expect(backend.copiesAsked == [[entries.file.resolvingSymlinksInPath()]])
        #expect(backend.added == [entries.file.resolvingSymlinksInPath()])
    }

    @Test(arguments: [false, true])
    func aPipeIsARowThatCannotBeAddedAndIsNeverOpened(offline: Bool) async throws {
        let pipe = scratch.directory.appending(path: "pipe")
        try #require(mkfifo(pipe.path, 0o644) == 0)
        let backend = FakeBackend()
        backend.copiesOffline = offline
        let model = model(backend, [pipe])
        #expect(model.rows.map(\.refusal) == [.notAFile])
        #expect(model.toAdd.isEmpty)
        model.start()
        await model.add()
        #expect(backend.copiesAsked.isEmpty)
        #expect(backend.added.isEmpty)
    }

    @Test(arguments: [false, true])
    func aSymbolicLinkToNothingIsARowThatCannotBeAddedAndIsNeverSent(offline: Bool) async throws {
        let link = scratch.directory.appending(path: "Gone")
        try FileManager.default.createSymbolicLink(
            at: link, withDestinationURL: scratch.directory.appending(path: "no such file"))
        let backend = FakeBackend()
        backend.copiesOffline = offline
        let model = model(backend, [link])
        #expect(model.rows.map(\.refusal) == [.unreadable])
        #expect(model.toAdd.isEmpty)
        model.start()
        await model.add()
        #expect(backend.copiesAsked.isEmpty)
        #expect(backend.added.isEmpty)
    }

    @Test func filesDroppedOnTheDialogJoinItOnceAndAreChecked() async throws {
        let backend = FakeBackend()
        let model = model(backend, files("a.txt"))
        model.start()
        try await reach { model.check == .done }
        model.append(files("a.txt", "b.txt"))
        #expect(model.rows.map(\.name) == ["a.txt", "b.txt"])
        try await reach { model.rows.allSatisfy { $0.copies != nil } }
    }

    @Test func whenCopiesCannotBeCheckedPartWayEveryFileIsAdded() async throws {
        let backend = FakeBackend()
        backend.fileCopies = ["f0.txt": .held(count: 1)]
        backend.copiesAnswerFirst = 1
        var result: AddFilesResult?
        let many = scratch.files((0..<10).map { "f\($0).txt" })
        let model = model(backend, many, afterTry: { result = $0 })
        model.start()
        try await reach { model.check == .unavailable }
        #expect(model.rows[0].isHeld)
        #expect(model.toAdd.count == 10)
        #expect(!model.isSkipped(model.rows[0]))
        await model.add()
        #expect(backend.added.count == 10)
        #expect(result?.skipped == 0)
    }

    @Test func nothingJoinsTheListWhileFilesAreBeingAdded() async throws {
        let backend = FakeBackend()
        let (gate, open) = AsyncStream<Void>.makeStream()
        backend.holdNextAddFile = gate
        let model = model(backend, files("a.txt"))
        let adding = Task { await model.add() }
        try await reach { model.isAdding }
        #expect(!model.append(files("b.txt")))
        #expect(model.rows.map(\.name) == ["a.txt"])
        open.yield()
        await adding.value
        #expect(backend.added.map(\.lastPathComponent) == ["a.txt"])
        #expect(model.append(files("b.txt")))
    }

    @Test func theDialogsWordsFollowTheCount() {
        #expect(ShellWords.addFilesTitle(3, to: "Lisbon, May 2027") == "Add 3 Files to Lisbon, May 2027")
        #expect(ShellWords.addFilesTitle(1, to: nil) == "Add 1 File")
        #expect(ShellWords.filesHeld(1, of: 3) == "One is already in your Marfa.")
        #expect(ShellWords.filesHeld(2, of: 3) == "2 are already in your Marfa.")
        #expect(ShellWords.filesFailed(1) == "1 file couldn’t be added. Choose Add to try again.")
        #expect(ShellWords.filesFailed(3) == "3 files couldn’t be added. Choose Add to try again.")
    }
}

// MARK: The window's part

@MainActor
final class ShellMakingTests {
    private let scratch = ScratchFiles()

    deinit { scratch.remove() }

    private func files(_ names: String...) -> [URL] { scratch.files(names) }

    @Test func quickAddClosesThePaletteAtOnce() async throws {
        let rig = try Rig()
        await rig.marfa.catalog.read()
        rig.model.openPalette(.items)
        rig.model.paletteHost.palette.type("tiles")
        rig.model.showQuickAdd()
        #expect(rig.model.quickAddHost.quickAdd != nil)
        #expect(!rig.model.paletteHost.palette.isShown)
        #expect(!rig.model.paletteHost.palette.changeFades)
    }

    /// The palette closes an empty Quick Add as Esc does, and does not open over one that holds words.
    @Test func thePaletteClosesAnEmptyQuickAddAndWaitsForOneWithWords() async throws {
        let rig = try Rig()
        await rig.marfa.catalog.read()
        rig.model.showQuickAdd()
        try #require(rig.model.quickAddHost.quickAdd).appear()
        rig.model.openPalette(.items)
        #expect(rig.model.quickAddHost.quickAdd == nil)
        #expect(rig.model.paletteHost.palette.isShown)

        rig.model.paletteHost.palette.hide(fading: false)
        rig.model.showQuickAdd()
        let quick = try #require(rig.model.quickAddHost.quickAdd)
        quick.appear()
        quick.title = "Ask about the tile workshop"
        rig.model.openPalette(.commands)
        #expect(rig.model.quickAddHost.quickAdd === quick)
        #expect(quick.title == "Ask about the tile workshop")
        #expect(!rig.model.paletteHost.palette.isShown)
    }

    @Test func quickAddInTheFeedStartsInTheFeed() async throws {
        let rig = try Rig(place: .feed)
        await rig.marfa.catalog.read()
        rig.model.showQuickAdd()
        #expect(rig.model.quickAddHost.quickAdd?.tier == .feed)
    }

    @Test func anAddedItemIsAnnouncedWithOpenAndOpensFromTheNotice() async throws {
        let rig = try Rig()
        rig.backend.typeList = QuickRig.types
        await rig.marfa.catalog.read()
        rig.model.showQuickAdd()
        let quick = try #require(rig.model.quickAddHost.quickAdd)
        quick.appear()
        try await reach { quick.form != nil }
        quick.title = "Tiles"
        await quick.add(open: false)
        #expect(rig.model.quickAddHost.quickAdd == nil)
        #expect(rig.model.notice?.text == "Added “Tiles”")
        #expect(rig.model.notice?.opens == "made-1")
        rig.model.openFromNotice("made-1")
        #expect(rig.model.navigation.openItemID == "made-1")
        #expect(rig.model.notice == nil)
    }

    @Test func aParentThatCouldNotBeLinkedIsSaid() async throws {
        let rig = try Rig()
        rig.backend.parentRefusal = "It is in the Bin."
        await rig.marfa.catalog.read()
        rig.model.showQuickAdd()
        let quick = try #require(rig.model.quickAddHost.quickAdd)
        quick.appear()
        try await reach { quick.form != nil }
        quick.title = "Tiles"
        await quick.add(open: false)
        #expect(rig.model.notice?.kind == .problem)
        #expect(rig.model.notice?.text == "Added “Tiles”, but it couldn’t go under its parent: It is in the Bin.")
    }

    @Test func droppedFilesOpenTheDialogAndAddInTheCollectionShown() async throws {
        let rig = try Rig(place: .collection("c"))
        await rig.model.sheets.addFiles(files("a.txt", "b.txt"))
        let dialog = try #require(rig.model.sheets.addingFiles)
        #expect(dialog.destination?.id == "c")
        #expect(rig.backend.added.isEmpty)
        await rig.model.sheets.addFiles(files("c.txt"))
        #expect(dialog.rows.count == 3)
        await dialog.add()
        #expect(rig.model.sheets.addingFiles == nil)
        #expect(rig.backend.addedTo == ["c", "c", "c"])
        #expect(rig.model.notice?.text.hasPrefix("Added 3 files to") == true)
    }

    @Test func cancellingTheDialogAddsNothing() async throws {
        let rig = try Rig()
        await rig.model.sheets.addFiles(files("a.txt"))
        rig.model.sheets.cancelAddingFiles()
        #expect(rig.model.sheets.addingFiles == nil)
        #expect(rig.backend.added.isEmpty)
    }

    @Test func cancelWhileFilesAreBeingAddedLeavesTheDialogUntilTheyAre() async throws {
        let rig = try Rig()
        let (gate, open) = AsyncStream<Void>.makeStream()
        rig.backend.holdNextAddFile = gate
        await rig.model.sheets.addFiles(files("a.txt", "b.txt"))
        let dialog = try #require(rig.model.sheets.addingFiles)
        let adding = Task { await dialog.add() }
        try await reach { dialog.isAdding }
        rig.model.sheets.cancelAddingFiles()
        #expect(rig.model.sheets.addingFiles === dialog)
        open.yield()
        await adding.value
        #expect(rig.backend.added.count == 2)
        #expect(rig.model.sheets.addingFiles == nil)
        #expect(rig.model.notice?.text == "Added 2 files.")
    }

    @Test func aQuitStopsWithWhyWhileChosenFilesAreNotAddedAndWaitsForFilesBeingAdded() async throws {
        let rig = try Rig()
        let unsaved = rig.model.services.unsavedText
        await rig.model.sheets.addFiles(files("a.txt", "b.txt"))
        let dialog = try #require(rig.model.sheets.addingFiles)
        #expect(
            await unsaved.finishWork() == [.init(name: "Add Files", reason: "2 files you chose haven’t been added.")])

        let (gate, open) = AsyncStream<Void>.makeStream()
        rig.backend.holdNextAddFile = gate
        let adding = Task { await dialog.add() }
        try await reach { dialog.isAdding }
        // Started at once, so the quit takes the add as work before the gate lets it finish.
        let finishing = Task.immediate { await unsaved.finishWork() }
        open.yield()
        await adding.value
        #expect(await finishing.value.isEmpty)
        #expect(rig.backend.added.count == 2)
        #expect(!unsaved.hasWork)
    }

    @Test func filesDroppedWhileAddingAreRefused() async throws {
        let rig = try Rig()
        let (gate, open) = AsyncStream<Void>.makeStream()
        rig.backend.holdNextAddFile = gate
        await rig.model.sheets.addFiles(files("a.txt"))
        let dialog = try #require(rig.model.sheets.addingFiles)
        #expect(rig.model.sheets.takesDroppedFiles)
        let adding = Task { await dialog.add() }
        try await reach { dialog.isAdding }
        #expect(!rig.model.sheets.takesDroppedFiles)
        #expect(!(await rig.model.sheets.addFiles(files("b.txt"))))
        #expect(dialog.rows.count == 1)
        open.yield()
        await adding.value
        #expect(rig.backend.added.map(\.lastPathComponent) == ["a.txt"])
    }

    @Test func theNoticeAfterAddingSaysHowManyWereSkipped() async throws {
        let rig = try Rig()
        rig.backend.fileCopies = ["a.txt": .held(count: 1)]
        await rig.model.sheets.addFiles(files("a.txt", "b.txt", "c.txt"))
        let dialog = try #require(rig.model.sheets.addingFiles)
        dialog.start()
        try await reach { dialog.check == .done }
        await dialog.add()
        #expect(rig.model.notice?.text == "Added 2 files. Skipped 1 file already in your Marfa.")
        #expect(rig.model.notice?.kind != .problem)
    }

    @Test func aFailureKeepsTheDialogOpenAndNamesTheFileUntilItIsCancelled() async throws {
        let rig = try Rig(place: .collection("c"))
        rig.backend.fileCopies = ["a.txt": .held(count: 1), "b.txt": .held(count: 1)]
        rig.backend.failingFiles = ["c.txt"]
        await rig.model.sheets.addFiles(files("a.txt", "b.txt", "c.txt", "d.txt"))
        let dialog = try #require(rig.model.sheets.addingFiles)
        dialog.start()
        try await reach { dialog.check == .done }
        await dialog.add()
        #expect(rig.model.sheets.addingFiles === dialog)
        #expect(rig.model.notice == nil)
        #expect(dialog.result.failures.map(\.name) == ["c.txt"])
        rig.model.sheets.cancelAddingFiles()
        #expect(rig.model.sheets.addingFiles == nil)
        #expect(rig.model.notice?.kind == .problem)
        #expect(
            rig.model.notice?.text == "1 of 2 files could not be added. Skipped 2 files already in your Marfa.")
    }

    @Test func aRetryThatSucceedsClosesTheDialogWithOneNotice() async throws {
        let rig = try Rig()
        rig.backend.failingFiles = ["a.txt"]
        await rig.model.sheets.addFiles(files("a.txt", "b.txt"))
        let dialog = try #require(rig.model.sheets.addingFiles)
        await dialog.add()
        rig.backend.failingFiles = []
        await dialog.add()
        #expect(rig.model.sheets.addingFiles == nil)
        #expect(rig.model.notice?.text == "Added 2 files.")
    }

    @Test func cancellingAfterEveryFileFailedSaysNothingMore() async throws {
        let rig = try Rig()
        rig.backend.failingFiles = ["a.txt"]
        await rig.model.sheets.addFiles(files("a.txt"))
        let dialog = try #require(rig.model.sheets.addingFiles)
        await dialog.add()
        rig.model.sheets.cancelAddingFiles()
        #expect(rig.model.sheets.addingFiles == nil)
        #expect(rig.model.notice == nil)
    }

    @Test func quickAddClosesAtOnceAfterAddAndFadesOnEscape() async throws {
        let rig = try Rig()
        await rig.marfa.catalog.read()
        rig.model.showQuickAdd()
        let quick = try #require(rig.model.quickAddHost.quickAdd)
        #expect(rig.model.quickAddHost.fadesOut)
        quick.appear()
        try await reach { quick.form != nil }
        quick.title = "Tiles"
        await quick.add(open: false)
        #expect(rig.model.quickAddHost.quickAdd == nil)
        #expect(!rig.model.quickAddHost.fadesOut)

        rig.model.showQuickAdd()
        #expect(rig.model.quickAddHost.fadesOut)
        rig.model.quickAddHost.quickAdd?.press(.escape)
        #expect(rig.model.quickAddHost.quickAdd == nil)
        #expect(rig.model.quickAddHost.fadesOut)
    }
}

// MARK: The New menu

@Suite struct NewMenuTests {
    private func type(_ id: String, _ label: String, creatable: Bool = true) -> TypeEntry {
        TypeEntry(id: id, label: label, plural: label + "s", creatable: creatable)
    }

    @Test func theTypeShownComesFirstThenFourRecentThenEveryTypeByName() {
        let types = [
            type("core.note", "Note"), type("core.task", "Task"), type("app.plant", "Plant"),
            type("core.bookmark", "Bookmark"), type("core.collection", "Collection"), type("core.event", "Event"),
            type("core.image", "Image", creatable: false), type("core.task", "Task"),
        ]
        let menu = NewMenu(
            types: types, shown: "app.plant",
            recent: [
                "core.note", "app.plant", "core.task", "core.image", "core.bookmark", "core.collection", "core.event",
            ])
        #expect(menu.first?.name == "Plant")
        #expect(menu.recent.map(\.id) == ["core.note", "core.task", "core.bookmark", "core.collection"])
        #expect(menu.all.map(\.name) == ["Bookmark", "Collection", "Event", "Note", "Plant", "Task"])
    }

    @Test func aTypeThatNeedsAFieldTheAppCannotSetIsOfferedNowhere() {
        let audio = TypeEntry(id: "core.file.audio", label: "Audio", plural: "Audio", unsettable: ["File"])
        let menu = NewMenu(
            types: [type("core.note", "Note"), audio], shown: "core.file.audio", recent: ["core.file.audio"])
        #expect(menu.first == nil)
        #expect(menu.recent.isEmpty)
        #expect(menu.all.map(\.id) == ["core.note"])
        #expect(NewItemType.shown(place: .type("core.file.audio"), narrowed: [], types: [audio]) == MarfaTypes.note)
        let types = [type("core.note", "Note"), audio]
        #expect(NewItemType.shown(place: .allItems, narrowed: ["core.file.audio"], types: types) == "core.note")
    }

    @Test func withNothingMadeThereIsNoRecent() {
        let menu = NewMenu(types: [type("core.note", "Note")], shown: "core.note", recent: [])
        #expect(menu.recent.isEmpty)
    }

    @Test func twoTypesOfOneNameAreToldApartByTheirPlugin() {
        let menu = NewMenu(
            types: [type("core.task", "Task"), type("todoist.task", "Task")], shown: "core.task", recent: [])
        #expect(menu.all.map(\.name) == ["Task (Marfa)", "Task (Todoist)"])
    }
}
