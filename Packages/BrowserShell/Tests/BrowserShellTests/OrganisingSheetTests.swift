import BrowserCore
import BrowserDesign
import Foundation
import Marfa
import TestSupport
import Testing

@testable import BrowserShell

@MainActor
struct OrganisingSheetTests {
    private func rig(_ place: Place = .allItems, views: [NamedItem] = []) throws -> Rig {
        let rig = try Rig(world: [.make("a"), .make("b")], place: place)
        rig.backend.viewList = views
        rig.model.sync()
        return rig
    }

    private func sheet(_ rig: Rig, _ kind: NameSheetKind, text: String) -> NameSheetModel {
        let sheet = rig.model.sheets.nameSheetModel(for: kind)
        sheet.appear()
        sheet.text = text
        return sheet
    }

    // MARK: Save as View

    @Test func saveAsViewSavesTheListsFiltersAndSortAndOpensTheView() async throws {
        let rig = try rig()
        var narrowing = rig.model.page.narrowing
        narrowing.tags = ["lisbon"]
        rig.model.page.setNarrowing(narrowing)
        rig.model.perform(.saveAsView)
        #expect(rig.model.sheets.nameSheet == .saveAsView)

        let sheet = sheet(rig, .saveAsView, text: "  Trip tasks ")
        await sheet.submit()
        let saved = try #require(rig.backend.savedViews.first)
        #expect(saved.title == "Trip tasks")
        #expect(!saved.key.isEmpty)
        #expect(saved.query.filters.tags == ["lisbon"])
        #expect(rig.model.place == .view("view-1"))
        #expect(rig.marfa.catalog.savedViews.map(\.title) == ["Trip tasks"])
        #expect(rig.model.sheets.nameSheet == nil)
        #expect(rig.model.services.unsavedText.count == 0)
    }

    @Test(arguments: [false, true])
    func saveAsViewSavesWhetherTheListLeavesPartsOut(showsParts: Bool) async throws {
        let rig = try rig(.feed)
        var narrowing = rig.model.page.narrowing
        narrowing.showsParts = showsParts
        rig.model.page.setNarrowing(narrowing)
        await sheet(rig, .saveAsView, text: "Feed").submit()
        let saved = try #require(rig.backend.savedViews.first)
        #expect(saved.query.filters.filter == (showsParts ? nil : PlaceQuery.partsLeftOut))
        #expect(saved.query.filters.tier == .feed)
    }

    @Test func aViewThatCannotBeSavedKeepsTheTextAndSaysWhy() async throws {
        let rig = try rig()
        rig.backend.organiseRefusal = "Marfa can’t be reached."
        let sheet = sheet(rig, .saveAsView, text: "Trip tasks")
        await sheet.submit()
        #expect(sheet.text == "Trip tasks")
        #expect(sheet.message == "Marfa can’t be reached.")
        #expect(rig.model.services.unsavedText.count == 1)
        #expect(rig.model.place == .allItems)
        #expect(rig.marfa.catalog.savedViews.isEmpty)
    }

    @Test func aRetryOfTheSameNameSendsTheSameKeySoALostAnswerMakesNoSecondView() async throws {
        let rig = try rig()
        rig.backend.organiseRefusal = "The request did not reach the server."
        let sheet = sheet(rig, .saveAsView, text: "Trip tasks")
        await sheet.submit()
        rig.backend.organiseRefusal = nil
        sheet.text = " Trip tasks "
        await sheet.submit()
        #expect(rig.backend.viewKeys.count == 2)
        #expect(rig.backend.viewKeys[0] == rig.backend.viewKeys[1])

    }

    @Test func aChangedNameSendsANewKey() async throws {
        let rig = try rig()
        let sheet = sheet(rig, .saveAsView, text: "Trip")
        rig.backend.organiseRefusal = "No."
        await sheet.submit()
        sheet.text = "Trip, May"
        await sheet.submit()
        #expect(rig.backend.viewKeys.count == 2)
        #expect(Set(rig.backend.viewKeys).count == 2)
    }

    @Test func aQuitWaitsForASaveUnderWayAndStopsWhenItFails() async throws {
        let rig = try rig()
        let (gate, release) = AsyncStream.makeStream(of: Void.self)
        rig.backend.writeGate = gate
        rig.backend.organiseRefusal = "The request did not reach the server."
        let sheet = sheet(rig, .saveAsView, text: "Trip tasks")
        let submitting = Task { await sheet.submit() }
        try await reach { rig.backend.writesStarted == 1 }

        let probe = FlushProbe(rig.model.services.unsavedText)
        let quitting = Task { await rig.model.services.unsavedText.flushAll(reportShown: true) }
        try await reach { probe.asked == 1 }
        release.yield()
        let report = await quitting.value
        await submitting.value
        #expect(report.failures.map(\.reason) == ["The request did not reach the server."])
        #expect(rig.backend.writesStarted == 1)
        #expect(sheet.text == "Trip tasks")
        #expect(sheet.message == "The request did not reach the server.")
    }

    @Test func aQuitWaitsForASaveUnderWayAndGoesOnOnceItIsSaved() async throws {
        let rig = try rig()
        let (gate, release) = AsyncStream.makeStream(of: Void.self)
        rig.backend.writeGate = gate
        let sheet = sheet(rig, .saveAsView, text: "Trip tasks")
        let submitting = Task { await sheet.submit() }
        try await reach { rig.backend.writesStarted == 1 }

        let probe = FlushProbe(rig.model.services.unsavedText)
        let quitting = Task { await rig.model.services.unsavedText.flushAll(reportShown: true) }
        try await reach { probe.asked == 1 }
        #expect(rig.backend.savedViews.isEmpty)
        release.yield()
        #expect(await quitting.value.canProceed)
        await submitting.value
        #expect(rig.backend.savedViews.map(\.title) == ["Trip tasks"])
        #expect(rig.model.sheets.nameSheet == nil)
    }

    @Test func theBinCannotBeSavedAsAView() throws {
        let rig = try rig(.bin)
        #expect(!rig.model.isEnabled(.saveAsView))
        #expect(try self.rig(.allItems).model.isEnabled(.saveAsView))
    }

    // MARK: New View

    @Test func newViewRunsFromEveryPlaceAndOpensItsSheet() throws {
        for place in [Place.views, .allItems, .bin, .view("v1")] {
            let rig = try rig(place, views: [NamedItem(id: "v1", title: "Reading")])
            #expect(rig.model.isEnabled(.newView), "New View is unavailable on \(place).")
            rig.model.perform(.newView)
            #expect(rig.model.sheets.nameSheet == .newView)
        }
        #expect(ShellCommands.viewSections.joined().contains(.newView))
        #expect(BrowserCommand.newView.menu == .view)
        #expect(PaletteCommands.add.contains(.newView))
        #expect(PaletteCommands.design(of: .newView) == .newView)
    }

    @Test func aNewViewNeedsANameAndStartsWithNoConditions() throws {
        let rig = try rig()
        let sheet = sheet(rig, .newView, text: "")
        #expect(sheet.conditions?.conditions.isEmpty == true)
        #expect(!sheet.canSubmit)
        sheet.text = "  \n "
        #expect(!sheet.canSubmit)
        sheet.text = "Reading"
        #expect(sheet.canSubmit)
        #expect(self.sheet(rig, .saveAsView, text: "").conditions == nil)
    }

    @Test func aNewViewWithNoConditionsListsEveryItemWithItsParts() async throws {
        let rig = try rig()
        let sheet = sheet(rig, .newView, text: " Everything ")
        await sheet.submit()
        let saved = try #require(rig.backend.savedViews.first)
        #expect(saved.title == "Everything")
        #expect(saved.query == PlaceQuery.everyItem())
        #expect(saved.query.filters.filter == nil)
        #expect(rig.model.place == .view("view-1"))
        #expect(rig.marfa.catalog.savedViews.map(\.title) == ["Everything"])
        #expect(rig.model.sheets.nameSheet == nil)
        #expect(rig.model.services.unsavedText.count == 0)
    }

    @Test func aNewViewSavesItsConditionsAndNotThePagesFilters() async throws {
        let rig = try rig()
        var narrowing = rig.model.page.narrowing
        narrowing.tags = ["porto"]
        rig.model.page.setNarrowing(narrowing)
        let sheet = sheet(rig, .newView, text: "Lisbon notes")
        sheet.conditions?.add(.tag)
        sheet.conditions?.conditions[0].value = "lisbon"
        sheet.conditions?.add(.type)
        sheet.conditions?.conditions[1].isNegated = true
        sheet.conditions?.conditions[1].value = "core.file"
        sheet.conditions?.add(.tier)
        #expect(!sheet.canSubmit, "A condition with no value keeps Create off.")
        if let empty = sheet.conditions?.conditions[2].id { sheet.conditions?.remove(empty) }
        await sheet.submit()
        let query = try #require(rig.backend.savedViews.first).query
        #expect(query.filters.tags == ["lisbon"])
        #expect(query.filters.filter == #"type neq "core.file""#)
        #expect(query.filters.tier == nil)
        #expect(rig.model.place == .view("view-1"))
    }

    @Test func aNewViewThatCannotBeSavedKeepsItsNameAndConditionsAndRetriesUnderTheSameKey() async throws {
        let rig = try rig()
        rig.backend.organiseRefusal = "Marfa can’t be reached."
        let sheet = sheet(rig, .newView, text: "Lisbon")
        sheet.conditions?.add(.tag)
        sheet.conditions?.conditions[0].value = "lisbon"
        await sheet.submit()
        #expect(sheet.message == "Marfa can’t be reached.")
        #expect(sheet.text == "Lisbon")
        #expect(sheet.conditions?.conditions.map(\.value) == ["lisbon"])
        #expect(rig.model.place == .allItems)
        #expect(rig.model.services.unsavedText.count == 1)

        await sheet.submit()
        sheet.conditions?.conditions[0].value = "porto"
        rig.backend.organiseRefusal = nil
        await sheet.submit()
        #expect(rig.backend.viewKeys.count == 3)
        #expect(rig.backend.viewKeys[0] == rig.backend.viewKeys[1], "The same name and conditions keep the key.")
        #expect(rig.backend.viewKeys[2] != rig.backend.viewKeys[1], "Changed conditions take a new key.")
        #expect(rig.backend.savedViews.map(\.query.filters.tags) == [["porto"]])
    }

    @Test func aQuitSavesANewViewWithItsConditions() async throws {
        let rig = try rig()
        let sheet = sheet(rig, .newView, text: "Lisbon")
        sheet.conditions?.add(.tag)
        sheet.conditions?.conditions[0].value = "lisbon"
        #expect(await rig.model.services.unsavedText.flushAll(reportShown: true).canProceed)
        #expect(rig.backend.savedViews.map(\.title) == ["Lisbon"])
        #expect(rig.backend.savedViews.map(\.query.filters.tags) == [["lisbon"]])
    }

    // MARK: Collections

    @Test func aNewCollectionIsMadeWithItsNameAndOpened() async throws {
        let rig = try rig()
        rig.model.perform(.newCollection)
        #expect(rig.model.sheets.nameSheet == .newCollection)
        await sheet(rig, .newCollection, text: " Lisbon, May 2027 ").submit()
        #expect(rig.backend.collectionsMade == ["Lisbon, May 2027"])
        #expect(rig.model.place == .collection(try #require(rig.backend.collectionIDs.first)))
    }

    @Test func aCollectionThatCannotBeMadeKeepsTheName() async throws {
        let rig = try rig()
        rig.backend.organiseRefusal = "No."
        let sheet = sheet(rig, .newCollection, text: "Lisbon")
        await sheet.submit()
        #expect(sheet.text == "Lisbon")
        #expect(sheet.message == "No.")
        #expect(rig.model.place == .allItems)
    }

    @Test func renameAndDeleteApplyOnlyOnACollectionsPage() throws {
        let elsewhere = try rig()
        #expect(!elsewhere.model.isEnabled(.renameCollection))
        #expect(!elsewhere.model.isEnabled(.deleteCollection))
        let onCollection = try rig(.collection("c1"))
        #expect(onCollection.model.isEnabled(.renameCollection))
        #expect(onCollection.model.isEnabled(.deleteCollection))
    }

    private let lisbon = ItemBasis(type: "core.collection", title: "Lisbon", version: 7)

    @Test func renameOpensWithTheNameAndVersionReadAndRenamesAtThatVersion() async throws {
        let rig = try rig(.collection("c1"))
        rig.backend.bases["c1"] = lisbon
        await rig.model.sheets.openRenameCollection()
        let kind = try #require(rig.model.sheets.nameSheet)
        #expect(kind == .renameCollection(id: "c1", current: "Lisbon", version: 7))
        let sheet = sheet(rig, kind, text: " Lisbon, May 2027 ")
        #expect(sheet.canSubmit)
        await sheet.submit()
        #expect(rig.backend.renamedCollections.map(\.id) == ["c1"])
        #expect(rig.backend.renamedCollections.map(\.title) == ["Lisbon, May 2027"])
        #expect(rig.backend.renamedCollections.map(\.version) == [7])
        #expect(rig.model.sheets.nameSheet == nil)
    }

    @Test func aRenameThatCannotReadTheCollectionSaysWhyAndOpensNothing() async throws {
        let rig = try rig(.collection("c1"))
        rig.backend.basisError = FakeRefusal(reason: "Gone.")
        await rig.model.sheets.openRenameCollection()
        #expect(rig.model.sheets.nameSheet == nil)
        #expect(rig.model.notice?.kind == .problem)
    }

    @Test func aQuitWithTheNameUnchangedRenamesNothing() async throws {
        let rig = try rig(.collection("c1"))
        let sheet = sheet(rig, .renameCollection(id: "c1", current: "Lisbon", version: 7), text: " Lisbon ")
        #expect(!sheet.canSubmit)
        #expect(await rig.model.services.unsavedText.flushAll(reportShown: true).canProceed)
        #expect(rig.backend.renamedCollections.isEmpty)

        sheet.text = "Porto"
        #expect(await rig.model.services.unsavedText.flushAll(reportShown: true).canProceed)
        #expect(rig.backend.renamedCollections.map(\.title) == ["Porto"])
        #expect(rig.backend.renamedCollections.map(\.version) == [7])
    }

    @Test func aRenameRefusedBecauseTheCollectionChangedKeepsTheNewNameAndStopsAQuit() async throws {
        let rig = try rig(.collection("c1"))
        rig.backend.organiseRefusal = "Changed elsewhere."
        let sheet = sheet(rig, .renameCollection(id: "c1", current: "Lisbon", version: 7), text: "Porto")
        let report = await rig.model.services.unsavedText.flushAll(reportShown: true)
        #expect(report.failures.map(\.reason) == ["Changed elsewhere."])
        #expect(sheet.text == "Porto")
        #expect(sheet.message == "Changed elsewhere.")
    }

    @Test func aRenameThatFailsKeepsTheNewName() async throws {
        let rig = try rig(.collection("c1"))
        rig.backend.organiseRefusal = "Changed elsewhere."
        let sheet = sheet(rig, .renameCollection(id: "c1", current: "Lisbon", version: 7), text: "Porto")
        await sheet.submit()
        #expect(sheet.text == "Porto")
        #expect(sheet.message == "Changed elsewhere.")
    }

    // MARK: Web addresses

    @Test func aWebAddressIsSavedAsABookmarkNamedByItsPageAndOpened() async throws {
        let rig = try rig()
        rig.backend.pageTitles["https://www.timeout.com/lisbon"] = "Lisbon | Time Out"
        rig.model.perform(.addWebAddress)
        #expect(rig.model.sheets.nameSheet == .addWebAddress)
        await sheet(rig, .addWebAddress, text: " https://www.timeout.com/lisbon ").submit()
        #expect(rig.backend.addresses.map(\.absoluteString) == ["https://www.timeout.com/lisbon"])
        #expect(rig.backend.addressTitles == ["Lisbon | Time Out"])
        #expect(rig.backend.addressIDs.count == 1)
        #expect(rig.model.navigation.openItemID == rig.backend.addressIDs.first)
    }

    @Test func aBareDomainIsSavedAsHTTPSAndNamedByItsHostWhenItsPageHasNoTitle() async throws {
        let rig = try rig()
        let sheet = sheet(rig, .addWebAddress, text: "www.Example.com ")
        #expect(sheet.note == ShellWords.savesAs("https://www.example.com"))
        await sheet.submit()
        #expect(rig.backend.addresses.map(\.absoluteString) == ["https://www.example.com"])
        #expect(rig.backend.addressTitles == ["example.com"])
    }

    @Test func aPageThatNeverAnswersIsWaitedForAShortTimeThenNamedByItsHost() async throws {
        let rig = try rig()
        let (gate, open) = AsyncStream<Void>.makeStream()
        defer { open.finish() }
        rig.backend.titleGate = gate
        rig.model.sheets.titlePatience = .milliseconds(50)
        await sheet(rig, .addWebAddress, text: "slow.example/page").submit()
        #expect(rig.backend.titlesAsked.map(\.absoluteString) == ["https://slow.example/page"])
        #expect(rig.backend.addressTitles == ["slow.example"])
        #expect(rig.backend.addressIDs.count == 1)
    }

    @Test func anAddressAlreadyHeldWarnsFirstAndAddsAnotherOnlyWhenAskedAgain() async throws {
        let rig = try rig()
        rig.backend.bookmarksByAddress["http://example.com/a/"] = NamedItem(id: "b1", title: "Example")
        let sheet = sheet(rig, .addWebAddress, text: "https://example.com/a")
        await sheet.submit()
        #expect(rig.backend.addressIDs.isEmpty)
        #expect(sheet.duplicate == NamedItem(id: "b1", title: "Example"))
        #expect(sheet.message == ShellWords.bookmarkHeld("Example"))
        #expect(sheet.mainButton == ShellWords.addAnother.string)

        sheet.text = "https://example.com/b"
        #expect(sheet.duplicate == nil)
        #expect(sheet.mainButton == DesignWords.add.string)
        sheet.text = "https://example.com/a"
        await sheet.submit()
        #expect(rig.backend.addresses.map(\.absoluteString) == ["https://example.com/a"])
        #expect(rig.model.sheets.nameSheet == nil)
    }

    @Test func openingTheBookmarkAlreadyHeldAddsNothing() async throws {
        let rig = try rig()
        rig.model.perform(.addWebAddress)
        rig.backend.bookmarksByAddress["https://example.com"] = NamedItem(id: "b1", title: "Example")
        let sheet = sheet(rig, .addWebAddress, text: "example.com")
        await sheet.submit()
        sheet.openDuplicate()
        #expect(rig.model.navigation.openItemID == "b1")
        #expect(rig.model.sheets.nameSheet == nil)
        #expect(rig.model.services.unsavedText.count == 0)
        #expect(rig.backend.addressIDs.isEmpty)
    }

    @Test func anAddressMarfaRefusesKeepsTheText() async throws {
        let rig = try rig()
        rig.backend.organiseRefusal = "That is not a web address."
        let sheet = sheet(rig, .addWebAddress, text: "https://x.example")
        await sheet.submit()
        #expect(sheet.text == "https://x.example")
        #expect(sheet.message == "That is not a web address.")
        #expect(rig.model.navigation.openItemID == nil)
    }

    // MARK: Delete View

    @Test func deletingAViewAsksFirstAndSaysItsItemsStay() async throws {
        let rig = try rig(.view("v1"), views: [NamedItem(id: "v1", title: "Trip tasks")])
        await rig.marfa.catalog.read()
        rig.model.perform(.deleteView)
        let asked = try #require(rig.model.deletes.confirmation)
        #expect(asked.kind == .deleteView)
        #expect(ShellWords.confirmTitle(asked) == "Delete the view “Trip tasks”?")
        #expect(
            ShellWords.confirmMessage(asked, names: rig.marfa.catalog.typeNames)
                == "It’s deleted for every app. Its items stay.")
        #expect(ShellWords.confirmButton(asked.kind) == "Delete View")
        #expect(rig.backend.deletedViews.isEmpty)

        await rig.model.deletes.confirm(asked)
        #expect(rig.backend.deletedViews == ["v1"])
        #expect(rig.model.place == .views)
        #expect(rig.marfa.catalog.savedViews.isEmpty)
        #expect(rig.model.notice?.text == ShellWords.viewDeleted.string)
    }

    @Test func aViewThatCannotBeDeletedSaysWhyAndStaysOpen() async throws {
        let rig = try rig(.view("v1"), views: [NamedItem(id: "v1", title: "Trip tasks")])
        await rig.marfa.catalog.read()
        rig.model.perform(.deleteView)
        rig.backend.organiseRefusal = "No access."
        await rig.model.deletes.confirm(try #require(rig.model.deletes.confirmation))
        #expect(rig.model.notice?.kind == .problem)
        #expect(rig.model.notice?.text.contains("No access.") == true)
        #expect(rig.model.place == .view("v1"))
    }

    // MARK: Delete Collection

    private let collectionTypes = [
        TypeEntry(id: "core.collection", label: "Collection", plural: "Collections"),
        TypeEntry(id: "core.comment", label: "Comment", plural: "Comments"),
    ]

    @Test func deletingACollectionNamesEverythingThePreviewSaysGoesAndCarriesOutThatPreview() async throws {
        let rig = try rig(.collection("c1"))
        rig.backend.typeList = collectionTypes
        rig.backend.takenWithDelete = [
            .init(id: "c3", type: "core.collection"), .init(id: "c2", type: "core.collection"),
            .init(id: "k1", type: "core.comment"),
        ]
        await rig.marfa.catalog.read()
        await rig.model.deletes.prepareDeleteCollection("c1", named: rig.model.page.collectionName)
        let asked = try #require(rig.model.deletes.confirmation)
        #expect(asked.kind == .deleteCollection)
        #expect(rig.backend.previewed == [["c1"]])
        #expect(ShellWords.confirmButton(asked.kind) == "Delete Collection")
        #expect(
            ShellWords.confirmMessage(asked, names: rig.marfa.catalog.typeNames)
                == "2 Collections and 1 Comment also go to the Bin. Everything else in it stays. "
                + "Restore brings back all of it.")
        #expect(rig.backend.deleted.isEmpty)
        #expect(rig.backend.applied.isEmpty)

        await rig.model.deletes.confirm(asked)
        #expect(rig.backend.previewed == [["c1"]])
        #expect(rig.backend.deleted == [try #require(asked.preview)])
        #expect(rig.backend.applied.isEmpty)
        #expect(rig.model.place == .home)
    }

    @Test func aCollectionThatTakesNothingElseSaysItsItemsStay() async throws {
        let rig = try rig(.collection("c1"))
        await rig.model.deletes.prepareDeleteCollection("c1", named: rig.model.page.collectionName)
        let asked = try #require(rig.model.deletes.confirmation)
        #expect(
            ShellWords.confirmMessage(asked, names: rig.marfa.catalog.typeNames)
                == "Nothing else goes to the Bin with it. Its items stay. Restore brings back all of it.")
    }

    @Test func aPreviewTheServerRefusesSaysWhyAndDeletesNothing() async throws {
        let rig = try rig(.collection("c1"))
        rig.backend.previewError = MarfaError.forbidden(
            code: "type_not_permitted", message: "The key may not delete collections.", server: nil)
        await rig.model.deletes.prepareDeleteCollection("c1", named: rig.model.page.collectionName)
        #expect(rig.model.deletes.confirmation == nil)
        #expect(rig.model.notice?.kind == .problem)
        #expect(rig.model.notice?.text.hasPrefix("Nothing was moved to the Bin") == true)
        #expect(rig.backend.deleted.isEmpty)
        #expect(rig.backend.applied.isEmpty)
        #expect(rig.model.place == .collection("c1"))
    }

    @Test func anUnreachableMarfaSaysWhatGoesCannotBeShownAndAsks() async throws {
        let rig = try rig(.collection("c1"))
        rig.backend.previewError = MarfaError.network(message: "The request did not reach the server.")
        await rig.model.deletes.prepareDeleteCollection("c1", named: rig.model.page.collectionName)
        let asked = try #require(rig.model.deletes.confirmation)
        #expect(asked.preview == nil)
        #expect(
            ShellWords.confirmMessage(asked, names: rig.marfa.catalog.typeNames)
                == "Your Marfa can’t be reached, so what goes to the Bin with this collection can’t be shown. "
                + "Restore brings back all of it.")
        await rig.model.deletes.confirm(asked)
        #expect(rig.backend.applied.first?.0 == .moveToBin)
        #expect(rig.backend.applied.first?.1 == ["c1"])
        #expect(rig.backend.deleted.isEmpty)
    }

    @Test func aCollectionDeletedElsewhereSaysWhyWithoutAsking() async throws {
        let rig = try rig(.collection("c1"))
        rig.backend.refusedOnPreview = ["c1": "It is already in the Bin."]
        await rig.model.deletes.prepareDeleteCollection("c1", named: rig.model.page.collectionName)
        #expect(rig.model.deletes.confirmation == nil)
        #expect(rig.model.notice?.kind == .problem)
        #expect(rig.model.notice?.text.contains("It is already in the Bin.") == true)
    }

    @Test func theCommandAsksOnceWhileTheFirstRequestIsRead() async throws {
        let rig = try rig(.collection("c1"))
        rig.model.perform(.deleteCollection)
        rig.model.perform(.deleteCollection)
        try await reach { rig.model.deletes.confirmation != nil }
        #expect(rig.backend.previewed == [["c1"]])
    }

    @Test func aProblemPostedDuringACollectionDeleteStillClosesItsPage() async throws {
        let rig = try rig(.collection("c1"))
        await rig.model.deletes.prepareDeleteCollection("c1", named: rig.model.page.collectionName)
        let asked = try #require(rig.model.deletes.confirmation)
        let (gate, open) = AsyncStream<Void>.makeStream()
        rig.backend.groupGate = gate
        let deleting = Task { await rig.model.deletes.confirm(asked) }
        try await reach { !rig.backend.deleted.isEmpty }

        rig.model.showProblem("Something else went wrong.")
        open.finish()
        await deleting.value

        #expect(rig.model.place == .home)
    }

    @Test func aCollectionDeleteThatPartlyFailsKeepsItsPageAndSaysWhy() async throws {
        let rig = try rig(.collection("c1"))
        rig.backend.failing = ["c2"]
        let preview = DeletePreview(
            named: ["c1", "c2"], taken: [],
            plans: [
                DeletePlan(entries: [.init(id: "c1"), .init(id: "c2")])
            ],
            refused: [])

        await rig.model.deletes.deleteCollection("c1", as: preview)

        #expect(rig.backend.deleted == [preview])
        #expect(rig.model.place == .collection("c1"))
        #expect(rig.model.notice?.kind == .problem)
        #expect(rig.model.notice?.text.contains("No.") == true)
    }

    // MARK: Change Type

    private let plant = TypeEntry(id: "app.plant", label: "Plant", plural: "Plants")
    private let note = TypeEntry(id: "core.note", label: "Note", plural: "Notes")

    private func changeType(_ rig: Rig, current: String = "core.note") async throws -> ChangeTypeModel {
        rig.backend.bases["a"] = ItemBasis(type: current, title: "Fern", version: 3)
        rig.model.sync()
        rig.model.page.click(0, command: false, shift: false)
        rig.model.perform(.changeType)
        let target = try #require(rig.model.sheets.changeTypeTarget)
        let model = rig.model.sheets.changeTypeModel(for: target)
        model.appear()
        try await settled(model)
        return model
    }

    private func settled(_ model: ChangeTypeModel) async throws {
        try await reach { !model.isReading }
    }

    @Test func changeTypeOpensForTheOneSelectedItemAndAsksForTheFieldsTheTypeRequires() async throws {
        let rig = try rig()
        rig.backend.typeList = [plant, note]
        rig.backend.fieldsByType["app.plant"] = [RequiredField(name: "species", label: "Species")]
        await rig.marfa.catalog.read()
        let model = try await changeType(rig)
        #expect(model.selected == "core.note")
        #expect(!model.canSubmit)
        model.selected = "app.plant"
        try await settled(model)
        #expect(model.fields.map(\.label) == ["Species"])
        #expect(!model.canSubmit)

        model.values["species"] = "  Pteridium "
        #expect(model.canSubmit)
        await model.submit()
        #expect(rig.backend.changedTypes.first?.id == "a")
        #expect(rig.backend.changedTypes.first?.type == "app.plant")
        #expect(rig.backend.changedTypes.first?.fields == ["species": "Pteridium"])
        #expect(rig.model.sheets.changeTypeTarget == nil)
        #expect(rig.model.notice?.text == "Changed to Plant.")
        #expect(rig.model.services.unsavedText.count == 0)
    }

    @Test func aTypeWithNoRequiredFieldCanBeChosenAtOnce() async throws {
        let rig = try rig()
        rig.backend.typeList = [plant, note]
        await rig.marfa.catalog.read()
        let model = try await changeType(rig, current: "app.plant")
        model.selected = "core.note"
        try await settled(model)
        #expect(model.fields.isEmpty)
        #expect(model.canSubmit)
        model.selected = "app.plant"
        try await settled(model)
        #expect(!model.canSubmit)
    }

    @Test func theSheetOpensOnTheItemsOwnTypeEvenOneItCannotBeChangedBackTo() async throws {
        let rig = try rig()
        let page = TypeEntry(id: "app.page", label: "Page", plural: "Pages", creatable: false)
        rig.backend.typeList = [plant, note, page]
        await rig.marfa.catalog.read()
        let model = try await changeType(rig, current: "app.page")
        #expect(model.selected == "app.page")
        #expect(model.choices.map(\.id) == ["app.page", "app.plant", "core.note"])
        #expect(!model.canSubmit)
    }

    @Test func aQuitWaitsForAChangeUnderWayAndStopsWhenItFails() async throws {
        let rig = try rig()
        rig.backend.typeList = [plant, note]
        rig.backend.fieldsByType["app.plant"] = [RequiredField(name: "species", label: "Species")]
        await rig.marfa.catalog.read()
        let model = try await changeType(rig)
        model.selected = "app.plant"
        try await settled(model)
        model.values["species"] = "Pteridium"
        let (gate, release) = AsyncStream.makeStream(of: Void.self)
        rig.backend.writeGate = gate
        rig.backend.organiseRefusal = "The request did not reach the server."
        let started = rig.backend.writesStarted
        let submitting = Task { await model.submit() }
        try await reach { rig.backend.writesStarted == started + 1 }

        let probe = FlushProbe(rig.model.services.unsavedText)
        let quitting = Task { await rig.model.services.unsavedText.flushAll(reportShown: true) }
        try await reach { probe.asked == 1 }
        release.yield()
        let report = await quitting.value
        await submitting.value
        #expect(report.failures.map(\.reason) == ["The request did not reach the server."])
        #expect(rig.backend.writesStarted == started + 1)
        #expect(model.values["species"] == "Pteridium")
    }

    @Test func aChangeMarfaRefusesKeepsTheTextAndSaysWhy() async throws {
        let rig = try rig()
        rig.backend.typeList = [plant]
        rig.backend.fieldsByType["app.plant"] = [RequiredField(name: "species", label: "Species")]
        await rig.marfa.catalog.read()
        let model = try await changeType(rig)
        model.selected = "app.plant"
        try await settled(model)
        model.values["species"] = "Pteridium"
        rig.backend.organiseRefusal = "Species is needed for this type."
        await model.submit()
        #expect(model.values["species"] == "Pteridium")
        #expect(model.message == "Species is needed for this type.")
        #expect(rig.model.sheets.changeTypeTarget != nil)
        #expect(rig.model.services.unsavedText.count == 1)
    }

    @Test func aRequiredFieldThatIsNotTextDoesNotHoldBackTheButtonSoMarfaGivesItsReason() async throws {
        let rig = try rig()
        rig.backend.typeList = [plant]
        rig.backend.fieldsByType["app.plant"] = [RequiredField(name: "planted", label: "Planted", isText: false)]
        await rig.marfa.catalog.read()
        let model = try await changeType(rig)
        model.selected = "app.plant"
        try await settled(model)
        #expect(model.fields.isEmpty)
        #expect(model.canSubmit)
    }

    @Test func aQuitSavesTheChangeOrStopsWhenAFieldIsEmpty() async throws {
        let rig = try rig()
        rig.backend.typeList = [plant]
        rig.backend.fieldsByType["app.plant"] = [
            RequiredField(name: "species", label: "Species"), RequiredField(name: "genus", label: "Genus"),
        ]
        await rig.marfa.catalog.read()
        let model = try await changeType(rig)
        model.selected = "app.plant"
        try await settled(model)
        #expect(await rig.model.services.unsavedText.flushAll(reportShown: true).canProceed)
        #expect(rig.backend.changedTypes.isEmpty)

        model.values["species"] = "Pteridium"
        let report = await rig.model.services.unsavedText.flushAll(reportShown: true)
        #expect(report.failures.map(\.reason) == [ShellWords.fieldNeeded("Genus")])
        #expect(model.values["species"] == "Pteridium")

        model.values["genus"] = "Pteridium"
        #expect(await rig.model.services.unsavedText.flushAll(reportShown: true).canProceed)
        #expect(rig.backend.changedTypes.count == 1)
    }

    @Test func changeTypeNeedsExactlyOneItemAndNotTheBin() throws {
        let none = try rig()
        #expect(!none.model.isEnabled(.changeType))
        none.model.page.selectAll()
        #expect(!none.model.isEnabled(.changeType))
        none.model.page.click(0, command: false, shift: false)
        none.model.page.releaseClick(0)
        #expect(none.model.isEnabled(.changeType))
    }
}
