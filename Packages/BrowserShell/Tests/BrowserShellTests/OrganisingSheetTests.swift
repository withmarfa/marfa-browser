import BrowserCore
import Foundation
import Marfa
import Testing

@testable import BrowserShell

@MainActor
struct OrganisingSheetTests {
    private func rig(_ place: Place = .allItems, views: [NamedItem] = []) -> Rig {
        let rig = Rig(world: [.make("a"), .make("b")], place: place)
        rig.backend.viewList = views
        rig.model.sync()
        return rig
    }

    private func sheet(_ rig: Rig, _ kind: NameSheetKind, text: String) -> NameSheetModel {
        let sheet = rig.model.nameSheetModel(for: kind)
        sheet.appear()
        sheet.text = text
        return sheet
    }

    // MARK: Save as View

    @Test func saveAsViewSavesTheListsFiltersAndSortAndOpensTheView() async throws {
        let rig = rig()
        var narrowing = rig.model.narrowing
        narrowing.tags = ["lisbon"]
        rig.model.setNarrowing(narrowing)
        rig.model.perform(.saveAsView)
        #expect(rig.model.nameSheet == .saveAsView)

        let sheet = sheet(rig, .saveAsView, text: "  Trip tasks ")
        await sheet.submit()
        let saved = try #require(rig.backend.savedViews.first)
        #expect(saved.title == "Trip tasks")
        #expect(saved.query.filters.tags == ["lisbon"])
        #expect(rig.model.place == .view("view-1"))
        #expect(rig.model.savedViews.map(\.title) == ["Trip tasks"])
        #expect(rig.model.nameSheet == nil)
        #expect(rig.model.services.unsavedText.count == 0)
    }

    @Test func aViewThatCannotBeSavedKeepsTheTextAndSaysWhy() async {
        let rig = rig()
        rig.backend.organiseRefusal = "Marfa can’t be reached."
        let sheet = sheet(rig, .saveAsView, text: "Trip tasks")
        await sheet.submit()
        #expect(sheet.text == "Trip tasks")
        #expect(sheet.message == "Marfa can’t be reached.")
        #expect(rig.model.services.unsavedText.count == 1)
        #expect(rig.model.place == .allItems)
        #expect(rig.model.savedViews.isEmpty)
    }

    @Test func theBinCannotBeSavedAsAView() {
        let rig = rig(.bin)
        #expect(!rig.model.isEnabled(.saveAsView))
        #expect(self.rig(.allItems).model.isEnabled(.saveAsView))
    }

    // MARK: Collections

    @Test func aNewCollectionIsMadeWithItsNameAndOpened() async {
        let rig = rig()
        rig.model.perform(.newCollection)
        #expect(rig.model.nameSheet == .newCollection)
        await sheet(rig, .newCollection, text: " Lisbon, May 2027 ").submit()
        #expect(rig.backend.collectionsMade == ["Lisbon, May 2027"])
        #expect(rig.model.place == .collection("collection-1"))
    }

    @Test func aCollectionThatCannotBeMadeKeepsTheName() async {
        let rig = rig()
        rig.backend.organiseRefusal = "No."
        let sheet = sheet(rig, .newCollection, text: "Lisbon")
        await sheet.submit()
        #expect(sheet.text == "Lisbon")
        #expect(sheet.message == "No.")
        #expect(rig.model.place == .allItems)
    }

    @Test func renameAndDeleteApplyOnlyOnACollectionsPage() {
        #expect(!rig().model.isEnabled(.renameCollection))
        #expect(!rig().model.isEnabled(.deleteCollection))
        let onCollection = rig(.collection("c1"))
        #expect(onCollection.model.isEnabled(.renameCollection))
        #expect(onCollection.model.isEnabled(.deleteCollection))
    }

    @Test func aCollectionIsRenamedWithTheTrimmedName() async {
        let rig = rig(.collection("c1"))
        rig.model.perform(.renameCollection)
        #expect(rig.model.nameSheet == .renameCollection(current: ""))
        await sheet(rig, .renameCollection(current: "Lisbon"), text: " Lisbon, May 2027 ").submit()
        #expect(rig.backend.renamedCollections.map(\.id) == ["c1"])
        #expect(rig.backend.renamedCollections.map(\.title) == ["Lisbon, May 2027"])
        #expect(rig.model.nameSheet == nil)
    }

    @Test func aRenameThatFailsKeepsTheNewName() async {
        let rig = rig(.collection("c1"))
        rig.backend.organiseRefusal = "Changed elsewhere."
        let sheet = sheet(rig, .renameCollection(current: "Lisbon"), text: "Porto")
        await sheet.submit()
        #expect(sheet.text == "Porto")
        #expect(sheet.message == "Changed elsewhere.")
    }

    // MARK: Web addresses

    @Test func aWebAddressIsSavedAsABookmarkAndOpened() async {
        let rig = rig()
        rig.model.perform(.addWebAddress)
        #expect(rig.model.nameSheet == .addWebAddress)
        await sheet(rig, .addWebAddress, text: " https://www.timeout.com/lisbon ").submit()
        #expect(rig.backend.addresses.map(\.absoluteString) == ["https://www.timeout.com/lisbon"])
        #expect(rig.model.navigation.openItemID == "bookmark-1")
    }

    @Test func anAddressMarfaRefusesKeepsTheText() async {
        let rig = rig()
        rig.backend.organiseRefusal = "That is not a web address."
        let sheet = sheet(rig, .addWebAddress, text: "https://x.example")
        await sheet.submit()
        #expect(sheet.text == "https://x.example")
        #expect(sheet.message == "That is not a web address.")
        #expect(rig.model.navigation.openItemID == nil)
    }

    // MARK: Delete View

    @Test func deletingAViewAsksFirstAndSaysItsItemsStay() async throws {
        let rig = rig(.view("v1"), views: [NamedItem(id: "v1", title: "Trip tasks")])
        await rig.model.loadCatalog()
        rig.model.perform(.deleteView)
        let asked = try #require(rig.model.confirmation)
        #expect(asked.kind == .deleteView)
        #expect(Words.confirmTitle(asked) == "Delete the view “Trip tasks”?")
        #expect(
            Words.confirmMessage(asked, names: rig.model.typeNames) == "It’s deleted for every app. Its items stay.")
        #expect(Words.confirmButton(asked.kind) == "Delete View")
        #expect(rig.backend.deletedViews.isEmpty)

        await rig.model.confirm(asked)
        #expect(rig.backend.deletedViews == ["v1"])
        #expect(rig.model.place == .home)
        #expect(rig.model.savedViews.isEmpty)
        #expect(rig.model.notice?.text == Words.viewDeleted)
    }

    @Test func aViewThatCannotBeDeletedSaysWhyAndStaysOpen() async throws {
        let rig = rig(.view("v1"), views: [NamedItem(id: "v1", title: "Trip tasks")])
        await rig.model.loadCatalog()
        rig.model.perform(.deleteView)
        rig.backend.organiseRefusal = "No access."
        await rig.model.confirm(try #require(rig.model.confirmation))
        #expect(rig.model.notice?.kind == .problem)
        #expect(rig.model.notice?.text.contains("No access.") == true)
        #expect(rig.model.place == .view("v1"))
    }

    // MARK: Delete Collection

    @Test func deletingACollectionSaysWhatStaysAndWhatGoesWithIt() async throws {
        let rig = rig(.collection("c1"))
        rig.backend.collectionContents = CollectionContents(items: 23, collections: 2)
        await rig.model.requestDeleteCollection()
        let asked = try #require(rig.model.confirmation)
        #expect(asked.kind == .deleteCollection)
        #expect(asked.contents == CollectionContents(items: 23, collections: 2))
        #expect(Words.confirmButton(asked.kind) == "Delete Collection")
        #expect(
            Words.confirmMessage(asked, names: rig.model.typeNames)
                == "Its 23 items stay. The 2 collections in it go to the Bin with it.")
        #expect(rig.backend.deleted.isEmpty)
    }

    @Test func theWordsForACollectionNameWhatIsHeld() {
        #expect(Words.collectionTakes(CollectionContents(items: 0, collections: 0)) == "It has no items.")
        #expect(
            Words.collectionTakes(CollectionContents(items: 1, collections: 1))
                == "Its 1 item stays. The collection in it goes to the Bin with it.")
        #expect(Words.collectionTakes(nil) == "Its items stay. The collections in it go to the Bin with it.")
    }

    @Test func confirmingMovesTheCollectionToTheBinAndLeavesThePage() async throws {
        let rig = rig(.collection("c1"))
        rig.backend.takenWithDelete = [.init(id: "c2", type: "core.collection")]
        await rig.model.requestDeleteCollection()
        await rig.model.confirm(try #require(rig.model.confirmation))
        #expect(rig.backend.deleted.map(\.named) == [["c1"]])
        #expect(rig.backend.deleted.first?.taken.map(\.id) == ["c2"])
        #expect(rig.model.place == .home)
    }

    // MARK: Change Type

    private let plant = TypeEntry(id: "app.plant", label: "Plant", plural: "Plants")
    private let note = TypeEntry(id: "core.note", label: "Note", plural: "Notes")

    private func changeType(_ rig: Rig) async throws -> ChangeTypeModel {
        rig.model.sync()
        rig.model.click(0, command: false, shift: false)
        rig.model.perform(.changeType)
        let target = try #require(rig.model.changeTypeTarget)
        let model = rig.model.changeTypeModel(for: target)
        model.appear()
        try await settled(model)
        return model
    }

    private func settled(_ model: ChangeTypeModel) async throws {
        for _ in 0..<200 where model.isReading { try await Task.sleep(for: .milliseconds(10)) }
        try #require(!model.isReading)
    }

    @Test func changeTypeOpensForTheOneSelectedItemAndAsksForTheFieldsTheTypeRequires() async throws {
        let rig = rig()
        rig.backend.typeList = [plant, note]
        rig.backend.fieldsByType["app.plant"] = [RequiredField(name: "species", label: "Species")]
        await rig.model.loadCatalog()
        let model = try await changeType(rig)
        #expect(model.selected == "app.plant")
        #expect(model.fields.map(\.label) == ["Species"])
        #expect(!model.canSubmit)

        model.values["species"] = "  Pteridium "
        #expect(model.canSubmit)
        await model.submit()
        #expect(rig.backend.changedTypes.first?.id == "a")
        #expect(rig.backend.changedTypes.first?.type == "app.plant")
        #expect(rig.backend.changedTypes.first?.fields == ["species": "Pteridium"])
        #expect(rig.model.changeTypeTarget == nil)
        #expect(rig.model.notice?.text == "Changed to Plant.")
        #expect(rig.model.services.unsavedText.count == 0)
    }

    @Test func aTypeWithNoRequiredFieldCanBeChosenAtOnce() async throws {
        let rig = rig()
        rig.backend.typeList = [plant, note]
        await rig.model.loadCatalog()
        let model = try await changeType(rig)
        model.selected = "core.note"
        try await settled(model)
        #expect(model.fields.isEmpty)
        #expect(model.canSubmit)
    }

    @Test func aChangeMarfaRefusesKeepsTheTextAndSaysWhy() async throws {
        let rig = rig()
        rig.backend.typeList = [plant]
        rig.backend.fieldsByType["app.plant"] = [RequiredField(name: "species", label: "Species")]
        await rig.model.loadCatalog()
        let model = try await changeType(rig)
        model.values["species"] = "Pteridium"
        rig.backend.organiseRefusal = "Species is needed for this type."
        await model.submit()
        #expect(model.values["species"] == "Pteridium")
        #expect(model.message == "Species is needed for this type.")
        #expect(rig.model.changeTypeTarget != nil)
        #expect(rig.model.services.unsavedText.count == 1)
    }

    @Test func aRequiredFieldThatIsNotTextDoesNotHoldBackTheButtonSoMarfaGivesItsReason() async throws {
        let rig = rig()
        rig.backend.typeList = [plant]
        rig.backend.fieldsByType["app.plant"] = [RequiredField(name: "planted", label: "Planted", isText: false)]
        await rig.model.loadCatalog()
        let model = try await changeType(rig)
        #expect(model.fields.isEmpty)
        #expect(model.canSubmit)
    }

    @Test func aQuitSavesTheChangeOrStopsWhenAFieldIsEmpty() async throws {
        let rig = rig()
        rig.backend.typeList = [plant]
        rig.backend.fieldsByType["app.plant"] = [
            RequiredField(name: "species", label: "Species"), RequiredField(name: "genus", label: "Genus"),
        ]
        await rig.model.loadCatalog()
        let model = try await changeType(rig)
        #expect(await rig.model.services.unsavedText.flushAll().canProceed)
        #expect(rig.backend.changedTypes.isEmpty)

        model.values["species"] = "Pteridium"
        let report = await rig.model.services.unsavedText.flushAll()
        #expect(report.failures.map(\.reason) == [Words.fieldNeeded("Genus")])
        #expect(model.values["species"] == "Pteridium")

        model.values["genus"] = "Pteridium"
        #expect(await rig.model.services.unsavedText.flushAll().canProceed)
        #expect(rig.backend.changedTypes.count == 1)
    }

    @Test func changeTypeNeedsExactlyOneItemAndNotTheBin() {
        let none = rig()
        #expect(!none.model.isEnabled(.changeType))
        none.model.selectAll()
        #expect(!none.model.isEnabled(.changeType))
        none.model.click(0, command: false, shift: false)
        #expect(none.model.isEnabled(.changeType))
    }
}
