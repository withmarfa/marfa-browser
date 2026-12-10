import BrowserCore
import BrowserDesign
import Foundation
import Marfa
import TestSupport
import Testing

@testable import BrowserShell

/// A new item's page: where it starts, Add and what it waits for, leaving it, and what is typed on it.
@MainActor
struct NewItemTests {
    static let types = [
        TypeEntry(id: "core.note", label: "Note", plural: "Notes"),
        TypeEntry(id: "core.collection", label: "Collection", plural: "Collections"),
        TypeEntry(id: "app.plant", label: "Plant", plural: "Plants"),
        TypeEntry(id: "core.event", label: "Event", plural: "Events"),
    ]

    static let eventForm = NewItemForm(
        type: "core.event", bodyField: "description",
        fields: [
            NewItemField(name: "starts_at", label: "Starts", kind: .dateTime),
            NewItemField(name: "ends_at", label: "Ends", kind: .dateTime),
            NewItemField(name: "place", label: "Place", kind: .text),
            NewItemField(name: "status", label: "Status", kind: .choice([PropertyChoice(value: "tentative")])),
        ])

    static let plantForm = NewItemForm(
        type: "app.plant", bodyField: "body",
        fields: [
            NewItemField(name: "species", label: "Species", kind: .text, required: true),
            NewItemField(name: "height", label: "Height", kind: .number(isWhole: false)),
        ])

    /// Text with a Windows line ending, a tab and an e followed by a combining accent.
    static let untidyText = "Water weekly.\r\nRepot\tin spring: caf" + "e\u{301}" + " soil."

    private func rig(place: Place = .allItems, world: [ItemRow] = []) async throws -> Rig {
        let rig = try Rig(world: world, place: place)
        rig.backend.typeList = Self.types
        rig.backend.forms = ["app.plant": Self.plantForm, "core.event": Self.eventForm]
        await rig.marfa.catalog.read()
        rig.model.sync()
        return rig
    }

    /// Shows the page and waits until it has read its type's form.
    private func open(_ rig: Rig, type: String? = nil) async throws -> NewItemModel {
        rig.model.newItem(type: type)
        let page = try #require(rig.model.sheets.newItem)
        page.appear()
        try await reach { page.form != nil }
        return page
    }

    // MARK: What can be made

    @Test func aTypeThatCanNoLongerBeMadeWhenChosenSaysWhyAndOpensNoPage() async throws {
        let rig = try await rig()
        #expect(rig.model.newMenu.all.contains { $0.id == "app.plant" })
        rig.backend.typeList = Self.types.map {
            var type = $0
            if type.id == "app.plant" { type.unsettable = ["Species"] }
            return type
        }
        await rig.marfa.catalog.read()
        #expect(!rig.model.newMenu.all.contains { $0.id == "app.plant" })

        rig.model.newItem(type: "app.plant")
        #expect(rig.model.sheets.newItem == nil)
        #expect(rig.model.notice?.text == Words.cannotMake("Plant"))
    }

    // MARK: Its panel

    @Test func thePanelListsEveryFieldOfTheTypeAtOnceAndHidesTheEmptyOnesOnRequest() async throws {
        let page = try await open(try await rig(), type: "core.event")
        #expect(page.panelFields(editing: nil).map(\.name) == ["starts_at", "ends_at", "place", "status"])
        #expect(page.filledFieldCount == 0)
        page.set("place", to: .text("Lisbon"))
        page.showsEmptyFields = false
        #expect(page.panelFields(editing: nil).map(\.name) == ["place"])
        #expect(page.panelFields(editing: "ends_at").map(\.name) == ["ends_at", "place"])
        #expect(page.filledFieldCount == 1)
    }

    // MARK: Where it starts

    @Test func newItemOnATypeMakesThatTypeInTheLibrary() async throws {
        let rig = try await rig(place: .type("app.plant"))
        let page = try await open(rig)
        #expect(page.type == "app.plant")
        #expect(page.typeName == "Plant")
        #expect(page.tier == .library)
        #expect(page.collections.isEmpty)
        #expect(page.keyboard?.field == .title)
        #expect(!page.holdsWords)
        #expect(rig.model.services.unsavedText.count == 0)
    }

    @Test func newItemOnACollectionJoinsItAndSaysSo() async throws {
        let rig = try await rig(place: .collection("c"))
        let page = try await open(rig, type: "core.note")
        #expect(page.collections == ["c"])
        #expect(!page.holdsWords, "Where the page starts is not something typed.")

        let nested = try await open(rig, type: "core.collection")
        #expect(nested.collections.isEmpty)
        #expect(nested.parent == "c", "A collection goes in another only beneath it.")
    }

    @Test func newItemOnTheFeedLandsInTheFeed() async throws {
        let rig = try await rig(place: .feed)
        let page = try await open(rig, type: "core.note")
        #expect(page.tier == .feed)
    }

    @Test func addTextOpensThePageWithEverythingQuickAddHeld() async throws {
        let rig = try await rig()
        rig.model.showQuickAdd(type: "app.plant")
        let quick = try #require(rig.model.quickAddHost.quickAdd)
        quick.appear()
        try await reach { quick.form != nil }
        #expect(quick.offersAddText)
        quick.title = "Monstera"
        quick.choose(tag: "indoor")
        quick.choose(offer: .init(id: "c", type: "core.collection", title: "Balcony"))
        quick.choose(offer: .init(id: "p", type: "core.note", title: "Plants to buy"))
        quick.setTier(.feed)

        quick.addText()

        let page = try #require(rig.model.sheets.newItem)
        // Before anything waits, the page holds what Quick Add let go of.
        #expect(rig.model.services.unsavedText.count == 1)
        #expect(rig.model.quickAddHost.quickAdd == nil)
        #expect(page.type == "app.plant")
        #expect(page.title == "Monstera")
        #expect(page.tags == ["indoor"])
        #expect(page.collections == ["c"])
        #expect(page.parent == "p")
        #expect(page.tier == .feed)
        #expect(page.names == ["c": "Balcony", "p": "Plants to buy"])
        #expect(page.holdsWords)
        #expect(rig.backend.made.isEmpty)
    }

    @Test func quickAddOffersAddTextWhereAPageCanOpen() async throws {
        let rig = try await rig()
        rig.model.showQuickAdd()
        #expect(rig.model.quickAddHost.quickAdd?.offersAddText == true)
    }

    // MARK: Add and what it waits for

    @Test func addIsDimmedWithItsReasonAndCommandReturnGoesToWhatIsMissing() async throws {
        let rig = try await rig()
        let page = try await open(rig, type: "app.plant")
        page.title = "Monstera"
        #expect(!page.canAdd)
        #expect(page.addReason == "Species is required")

        page.showFirstMissing()
        #expect(page.keyboard?.field == .field("species"))
        #expect(await page.add() == nil)
        #expect(rig.backend.made.isEmpty)

        page.set("species", to: .text("Monstera deliciosa"))
        #expect(page.canAdd)
        #expect(page.addReason == nil)
    }

    @Test func aFieldThatLosesTheKeyboardLateLeavesTheFieldThatHasItAlone() async throws {
        let rig = try await rig()
        let page = try await open(rig, type: "app.plant")
        #expect(!page.isInField)

        page.field("species", holdsKeyboard: true)
        page.field("height", holdsKeyboard: true)
        page.field("species", holdsKeyboard: false)
        #expect(page.isInField)

        page.field("species", holdsKeyboard: false)
        #expect(page.isInField)

        page.field("height", holdsKeyboard: false)
        #expect(!page.isInField)
    }

    @Test func aValueThatIsNotOfItsKindIsWhatCommandReturnGoesTo() async throws {
        let rig = try await rig()
        let page = try await open(rig, type: "app.plant")
        page.set("species", to: .text("Monstera deliciosa"))
        page.set("height", to: .text("tall"))
        #expect(page.addReason == "Height needs a number")
        page.showFirstMissing()
        #expect(page.keyboard?.field == .field("height"))
    }

    @Test func addMakesOneItemWithTheBytesTypedAndBecomesTheItemsPage() async throws {
        let rig = try await rig(place: .collection("c"), world: [.make("made-1", title: "Monstera", type: "app.plant")])
        let page = try await open(rig, type: "app.plant")
        page.title = "Monstera"
        page.text = Self.untidyText
        page.set("species", to: .text("Monstera deliciosa"))
        page.setTag("indoor", on: true)
        #expect(rig.model.services.unsavedText.count == 1)

        await rig.model.addNewItem()

        #expect(rig.backend.made.count == 1)
        let made = try #require(rig.backend.made.first)
        #expect(made.body.utf8.elementsEqual(Self.untidyText.utf8))
        #expect(made.title == "Monstera")
        #expect(made.properties == ["species": .text("Monstera deliciosa")])
        #expect(made.tags == ["indoor"])
        #expect(made.collections == ["c"])
        #expect(rig.model.navigation.openItemID == "made-1")
        #expect(rig.model.sheets.newItem == nil)
        #expect(rig.model.services.unsavedText.count == 0)
        #expect(RecentTypes(defaults: rig.defaults, instanceID: "instance-a").types.first == "app.plant")
    }

    @Test func aFailedAddKeepsEverythingTypedAndSaysWhy() async throws {
        let rig = try await rig()
        let page = try await open(rig, type: "core.note")
        page.title = "Tiles"
        rig.backend.makeError = FakeRefusal(reason: "The Marfa refused it.")
        await rig.model.addNewItem()
        #expect(rig.model.sheets.newItem === page)
        #expect(page.failure == "The Marfa refused it.")
        #expect(page.title == "Tiles")
        #expect(rig.model.services.unsavedText.count == 1)
    }

    @Test func aQuitDuringAnAddWaitsForItAndCountsItKept() async throws {
        let rig = try await rig()
        let page = try await open(rig, type: "core.note")
        page.title = "Tiles"
        let (gate, open) = AsyncStream.makeStream(of: Void.self)
        rig.backend.holdNextMake = gate
        let adding = Task { await rig.model.addNewItem() }
        try await reach { page.isAdding }
        let quit = Task { await rig.model.services.unsavedText.flushAll(reportShown: true) }
        open.yield()
        open.finish()
        #expect(await quit.value.canProceed)
        await adding.value
        #expect(rig.backend.made.count == 1)
    }

    /// The title's field says where its caret was as Add locks it, and the item's page puts the caret back there.
    @Test func addingFromTheTitleHandsItsCaretToTheItemsPage() async throws {
        let rig = try await rig(world: [.make("made-1", title: "Tiles", type: "core.note")])
        let page = try await open(rig, type: "core.note")
        page.title = "Tiles"
        page.titleCaret = 1..<2
        let (gate, open) = AsyncStream.makeStream(of: Void.self)
        rig.backend.holdNextMake = gate
        let adding = Task { await rig.model.addNewItem() }
        try await reach { page.isAdding }
        #expect(page.titleCaret == nil, "A caret from before this Add is not the one to hand on.")
        // The field is locked now, and says where its caret was.
        page.titleCaret = 3..<5

        open.yield()
        open.finish()
        await adding.value

        #expect(rig.model.navigation.openItemID == "made-1")
        #expect(rig.model.page.titleCaretAfterAdd?.itemID == "made-1")
        #expect(rig.model.page.titleCaretAfterAdd?.range == 3..<5)
        // It is for the page that takes the new item's place, and no later one.
        rig.model.go(to: .home)
        #expect(rig.model.page.titleCaretAfterAdd == nil)
    }

    @Test func addingWithTheKeyboardElsewhereMovesNoCaret() async throws {
        let rig = try await rig(world: [.make("made-1", title: "Tiles", type: "core.note")])
        let page = try await open(rig, type: "core.note")
        page.title = "Tiles"

        await rig.model.addNewItem()

        #expect(rig.model.navigation.openItemID == "made-1")
        #expect(rig.model.page.titleCaretAfterAdd == nil)
    }

    @Test func nothingChangesFromTheStartOfAddUntilThePageGoes() async throws {
        let rig = try await rig()
        let page = try await open(rig, type: "core.note")
        page.title = "Tiles"
        page.text = Self.untidyText
        let (gate, open) = AsyncStream.makeStream(of: Void.self)
        rig.backend.holdNextMake = gate
        let adding = Task { await rig.model.addNewItem() }
        try await reach { page.isAdding }
        #expect(page.isLocked)

        page.text += " More."
        page.title = "Grout"
        page.setTag("kitchen", on: true)
        page.setTier(.feed)
        #expect(page.text.utf8.elementsEqual(Self.untidyText.utf8))
        #expect(page.title == "Tiles")
        #expect(page.tags.isEmpty)
        #expect(page.tier == .library)

        open.yield()
        open.finish()
        // The made item's row is not in the copy yet, so the page waits for it.
        try await reach { page.made != nil }
        #expect(rig.model.sheets.newItem === page)
        #expect(page.isLocked)
        page.text += " Later."
        page.title = "Later"
        #expect(page.text.utf8.elementsEqual(Self.untidyText.utf8))
        #expect(page.title == "Tiles")

        await adding.value
        let made = try #require(rig.backend.made.first)
        #expect(made.body.utf8.elementsEqual(Self.untidyText.utf8))
        #expect(made.title == "Tiles")
        #expect(made.tags.isEmpty)
    }

    @Test func aFailedAddUnlocksThePage() async throws {
        let rig = try await rig()
        let page = try await open(rig, type: "core.note")
        page.title = "Tiles"
        rig.backend.makeError = FakeRefusal(reason: "The Marfa refused it.")
        await rig.model.addNewItem()
        #expect(!page.isLocked)
        page.text = "Again"
        #expect(page.text == "Again")
    }

    // MARK: Leaving during an Add

    @Test func leavingDuringAnAddAsksNothingWaitsForItAndThenGoes() async throws {
        let rig = try await rig()
        let page = try await open(rig, type: "core.note")
        page.title = "Tiles"
        let (gate, open) = AsyncStream.makeStream(of: Void.self)
        rig.backend.holdNextMake = gate
        let adding = Task { await rig.model.addNewItem() }
        try await reach { page.isAdding }
        #expect(!page.asksBeforeClosing, "Closing the window can't stop the create, so it asks nothing.")

        rig.model.go(to: .home)
        #expect(rig.model.sheets.newItemLeave == nil, "Discard can't stop the create, so it isn't offered.")
        #expect(rig.model.place == .allItems)
        #expect(rig.model.sheets.newItem === page)

        open.yield()
        open.finish()
        await adding.value
        #expect(rig.backend.made.count == 1)
        #expect(rig.model.sheets.newItem == nil)
        #expect(rig.model.place == .home)
        #expect(rig.model.notice?.text == Words.added("Tiles"))
        #expect(rig.model.notice?.opens == "made-1")
        #expect(rig.model.services.unsavedText.count == 0)
    }

    @Test func cancelDoesNothingDuringAnAdd() async throws {
        let rig = try await rig(world: [.make("made-1", title: "Tiles")])
        let page = try await open(rig, type: "core.note")
        page.title = "Tiles"
        let (gate, open) = AsyncStream.makeStream(of: Void.self)
        rig.backend.holdNextMake = gate
        let adding = Task { await rig.model.addNewItem() }
        try await reach { page.isAdding }
        #expect(!page.canCancel)

        rig.model.sheets.cancelNewItem()
        #expect(rig.model.sheets.newItemLeave == nil)

        open.yield()
        open.finish()
        await adding.value
        #expect(rig.model.navigation.openItemID == "made-1", "Cancel left nothing waiting.")
        #expect(rig.model.sheets.newItem == nil)
    }

    @Test func aLeaveDuringAnAddThatFailsStaysWithWhyAndReportsWordsItWouldHaveShown() async throws {
        let rig = try await rig()
        let told = ToldReports(rig.model.services.unsavedText)
        let page = try await open(rig, type: "core.note")
        page.title = "Tiles"
        rig.backend.makeError = FakeRefusal(reason: "The Marfa refused it.")
        let (gate, open) = AsyncStream.makeStream(of: Void.self)
        rig.backend.holdNextMake = gate
        let adding = Task { await rig.model.addNewItem() }
        try await reach { page.isAdding }

        rig.model.newItem(from: NewItemDraft(type: "core.note", title: "Grout"), names: [:])
        rig.model.go(to: .home)
        #expect(rig.model.sheets.newItemLeave == nil)

        open.yield()
        open.finish()
        await adding.value
        #expect(rig.model.sheets.newItem === page)
        #expect(rig.model.place == .allItems)
        #expect(page.failure == "The Marfa refused it.")
        #expect(!page.isLocked)
        try await reach { told.reports.count == 1 }
        #expect(told.reports.first?.text == "Grout", "The Quick Add words that never got a page are reported.")
    }

    @Test func aLeaveOnceTheItemExistsGoesAtOnce() async throws {
        let rig = try await rig()
        let page = try await open(rig, type: "core.note")
        page.title = "Tiles"
        let adding = Task { await rig.model.addNewItem() }
        try await reach { page.made != nil }
        rig.model.go(to: .home)
        #expect(rig.model.sheets.newItemLeave == nil)
        #expect(rig.model.place == .home)
        #expect(rig.model.sheets.newItem == nil)
        await adding.value
        #expect(rig.model.sheets.newItem == nil)
    }

    // MARK: Commands while the page shows

    @Test func itemCommandsDoNotActOnWhatThePageHides() async throws {
        let rig = try await rig(world: [.make("a"), .make("b")])
        rig.model.page.click(1, command: false, shift: false)
        rig.model.open("a", as: .fullPane)
        _ = try await open(rig, type: "core.note")
        #expect(rig.model.targets.isEmpty)
        for command in [BrowserCommand.archive, .copyLink, .changeType, .addTag, .moveToBin, .openItem, .quickLook] {
            #expect(!rig.model.isEnabled(command), "\(command.id)")
        }
    }

    @Test func besideTheListCommandsActOnlyOnTheRowsSelectedThere() async throws {
        let rig = try await rig(world: [.make("a"), .make("b")])
        rig.preferences.itemOpening = .besideList
        rig.model.open("a")
        _ = try await open(rig, type: "core.note")
        #expect(!rig.model.sheets.newItemFillsPage)
        #expect(rig.model.targets.isEmpty, "The open item is under the page.")
        rig.model.page.click(1, command: false, shift: false)
        #expect(rig.model.targets == ["b"])
    }

    @Test func closeItemLeavesThePageAndInfoStaysOff() async throws {
        let rig = try await rig()
        _ = try await open(rig, type: "core.note")
        #expect(rig.model.isEnabled(.closeItem))
        #expect(!rig.model.isEnabled(.toggleInfo))
        rig.model.perform(.closeItem)
        #expect(rig.model.sheets.newItem == nil)

        let page = try await open(rig, type: "core.note")
        page.title = "Tiles"
        rig.model.perform(.closeItem)
        #expect(rig.model.sheets.newItem === page)
        #expect(rig.model.sheets.newItemLeave != nil, "Close asks first when the page holds words.")
    }

    // MARK: Leaving

    @Test func cancelWithNothingTypedClosesAtOnce() async throws {
        let rig = try await rig(place: .collection("c"))
        _ = try await open(rig, type: "core.note")
        rig.model.sheets.cancelNewItem()
        #expect(rig.model.sheets.newItem == nil)
        #expect(rig.model.sheets.newItemLeave == nil)
    }

    @Test func cancelWithSomethingTypedAsksAndKeepEditingKeepsIt() async throws {
        let rig = try await rig()
        let page = try await open(rig, type: "core.note")
        page.text = "A line"
        rig.model.sheets.cancelNewItem()
        #expect(rig.model.sheets.newItem === page)
        #expect(rig.model.sheets.newItemLeave != nil)

        rig.model.sheets.keepEditingNewItem()
        #expect(rig.model.sheets.newItemLeave == nil)
        #expect(rig.model.sheets.newItem === page)
        #expect(page.text == "A line")
        #expect(rig.model.services.unsavedText.count == 1)
    }

    @Test func discardAfterCancelKeepsNothingAndReportsNothing() async throws {
        let rig = try await rig()
        let told = ToldReports(rig.model.services.unsavedText)
        let page = try await open(rig, type: "core.note")
        page.title = "Tiles"
        rig.model.sheets.cancelNewItem()
        rig.model.sheets.discardNewItem()
        #expect(rig.model.sheets.newItem == nil)
        #expect(rig.model.services.unsavedText.count == 0)
        page.disappear()
        try await Task.sleep(for: .milliseconds(50))
        #expect(told.reports.isEmpty)
        #expect(rig.backend.made.isEmpty)
    }

    @Test func goingToAPlaceWithSomethingTypedAsksFirst() async throws {
        let rig = try await rig()
        let page = try await open(rig, type: "core.note")
        page.title = "Tiles"
        rig.model.go(to: .home)
        #expect(rig.model.place == .allItems)
        #expect(rig.model.sheets.newItem === page)
        rig.model.sheets.discardNewItem()
        #expect(rig.model.place == .home)
        #expect(rig.model.sheets.newItem == nil)
    }

    @Test func backLeavesThePageForWhatShowedBefore() async throws {
        let rig = try await rig()
        rig.model.go(to: .feed)
        let page = try await open(rig, type: "core.note")
        #expect(rig.model.canGoBack)
        page.title = "Tiles"
        rig.model.back()
        #expect(rig.model.sheets.newItemLeave != nil)
        rig.model.sheets.discardNewItem()
        #expect(rig.model.sheets.newItem == nil)
        #expect(rig.model.place == .feed, "Back closes the page, and goes no further.")
    }

    @Test func openingAnotherItemHereAsksFirstAndOneInItsOwnWindowDoesNot() async throws {
        let rig = try await rig(world: [.make("a")])
        let page = try await open(rig, type: "core.note")
        page.title = "Tiles"

        rig.model.open("a", as: .ownWindow)
        #expect(rig.model.sheets.newItemLeave == nil)
        #expect(rig.model.pendingWindow?.itemID == "a")
        #expect(rig.model.sheets.newItem === page)

        rig.model.open("a", as: .fullPane)
        #expect(rig.model.navigation.openItemID == nil)
        rig.model.sheets.discardNewItem()
        #expect(rig.model.navigation.openItemID == "a")
    }

    @Test func thePaletteOpeningAnItemAsksFirst() async throws {
        let rig = try await rig(world: [.make("a")])
        let page = try await open(rig, type: "core.note")
        page.title = "Tiles"
        rig.model.paletteHost.perform(.open, on: .make("a"))
        #expect(rig.model.sheets.newItemLeave != nil)
        #expect(rig.model.navigation.openItemID == nil)
    }

    @Test func newItemOverAPageWithWordsAsksAndKeepEditingKeepsTheFirst() async throws {
        let rig = try await rig()
        let page = try await open(rig, type: "core.note")
        page.title = "Tiles"
        rig.model.newItem(type: "app.plant")
        #expect(rig.model.sheets.newItem === page)
        rig.model.sheets.keepEditingNewItem()
        #expect(rig.model.sheets.newItem === page)
        rig.model.newItem(type: "app.plant")
        rig.model.sheets.discardNewItem()
        #expect(rig.model.sheets.newItem?.type == "app.plant")
    }

    @Test func addTextOverAPageWithWordsReportsTheQuickAddWordsWhenTheFirstIsKept() async throws {
        let rig = try await rig()
        let told = ToldReports(rig.model.services.unsavedText)
        let page = try await open(rig, type: "core.note")
        page.title = "Tiles"
        rig.model.newItem(from: NewItemDraft(type: "core.note", title: "Grout"), names: [:])
        #expect(rig.model.services.unsavedText.count == 2)
        rig.model.sheets.keepEditingNewItem()
        #expect(rig.model.sheets.newItem === page)
        try await reach { told.reports.count == 1 }
        #expect(told.reports.first?.text == "Grout")
        #expect(rig.model.services.unsavedText.count == 2, "The words stay listed until the report is read.")
    }

    // MARK: What is typed is never lost and never added by itself

    @Test func whenThePageGoesWhatWasTypedIsReportedWithItsTextAndStaysListed() async throws {
        let rig = try await rig()
        let unsaved = rig.model.services.unsavedText
        let told = ToldReports(unsaved)
        let page = try await open(rig, type: "app.plant")
        page.title = "Monstera"
        page.set("species", to: .text("Monstera deliciosa"))
        page.text = Self.untidyText

        page.disappear()

        try await reach { told.reports.count == 1 }
        let report = try #require(told.reports.first)
        #expect(report.item == "New Plant")
        #expect(report.failures.map(\.reason) == [Words.newItemNotAdded])
        let text = try #require(report.text)
        #expect(text.utf8.elementsEqual(("Monstera\nSpecies: Monstera deliciosa\n\n" + Self.untidyText).utf8))
        #expect(unsaved.count == 1)
        #expect(rig.backend.made.isEmpty)
    }

    @Test func aViewDrawnAgainElsewhereReportsNothing() async throws {
        let rig = try await rig()
        let told = ToldReports(rig.model.services.unsavedText)
        let page = try await open(rig, type: "core.note")
        page.title = "Tiles"
        page.disappear()
        page.appear()
        try await Task.sleep(for: .milliseconds(50))
        #expect(told.reports.isEmpty)
        #expect(rig.model.services.unsavedText.count == 1)
    }

    @Test func aQuitIsToldItIsNotAddedAndNothingIsMade() async throws {
        let rig = try await rig()
        let page = try await open(rig, type: "core.note")
        page.title = "Tiles"
        let report = await rig.model.services.unsavedText.flushAll(reportShown: true)
        #expect(report.failures == [.init(name: "New Note", reason: Words.newItemNotAdded)])
        #expect(rig.backend.made.isEmpty)
    }

    @Test func itRegistersOnlyWhileItHoldsWords() async throws {
        let rig = try await rig()
        let page = try await open(rig, type: "core.note")
        let unsaved = rig.model.services.unsavedText
        page.title = "T"
        #expect(unsaved.count == 1)
        page.title = ""
        #expect(unsaved.count == 0)
        page.setTag("garden", on: true)
        #expect(unsaved.count == 1)
    }

    @Test func aCollectionMadeFromThePageJoinsIt() async throws {
        let rig = try await rig()
        let page = try await open(rig, type: "core.note")
        let save = rig.model.sheets.nameSheetSave(for: .newCollectionToJoin)
        #expect(await save("Balcony", "key") == nil)
        #expect(page.collections.count == 1)
        #expect(page.names[page.collections[0]] == "Balcony")
        #expect(rig.model.place == .allItems, "Making it does not leave the page.")
    }

    @Test func theCollectionsMenuSearchesOnlyCollections() async throws {
        let rig = try await rig()
        rig.backend.searchHits["bal"] = [
            FoundItem(row: .make("c", title: "Balcony", type: "core.collection"), excerpt: nil),
            FoundItem(row: .make("n", title: "Balcony plants", type: "core.note"), excerpt: nil),
        ]
        let choices = CollectionChoices(listings: rig.source, search: rig.backend)
        choices.query = "bal"
        try await reach { !choices.rows.isEmpty }
        #expect(choices.rows.map(\.name) == ["Balcony"])
        #expect(rig.backend.typeSearches.map(\.types) == [["core.collection"]])
    }
}
