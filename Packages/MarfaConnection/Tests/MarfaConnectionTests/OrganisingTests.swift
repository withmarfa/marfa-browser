import BrowserCore
import Foundation
import Marfa
import MarfaTesting
import Testing

@testable import MarfaConnection

private enum Types {
    static let collection = ItemType(
        id: "core.collection", label: "Collection", plural: "Collections",
        fields: [TypeField(name: "title", type: "string", required: true, declaredBy: "core.collection")],
        titleField: "title")
    static let bookmark = ItemType(
        id: "core.bookmark", label: "Bookmark", plural: "Bookmarks",
        fields: [
            TypeField(name: "title", type: "string", declaredBy: "core.bookmark"),
            // The package's fake copy cannot hold a field of kind `url`; the live test writes the real one.
            TypeField(name: "url", type: "string", declaredBy: "core.bookmark"),
        ], titleField: "title")
    static let plant = ItemType(
        id: "app.plant", label: "Plant", plural: "Plants",
        fields: [
            TypeField(name: "title", type: "string", declaredBy: "app.plant"),
            TypeField(name: "species", label: "Species", type: "string", required: true, declaredBy: "app.plant"),
        ], titleField: "title")
    static let tree = ItemType(
        id: "app.tree", label: "Tree", plural: "Trees",
        fields: [
            TypeField(name: "title", type: "string", declaredBy: "app.tree"),
            TypeField(name: "planted", label: "Planted", type: "datetime", required: true, declaredBy: "app.tree"),
        ], titleField: "title")
}

/// The adapter over a fake copy that knows the types the small sheets make and change.
@MainActor
private struct OrganisingRig {
    let fake: FakeCopy
    let keeper: RecordingKeeper
    let backend: MarfaShellBackend

    init(items: [Item] = [], edges: [Edge] = []) throws {
        fake = WorkingCopy.fake(
            items: items, edges: edges,
            itemTypes: [ShellFixtures.note, Types.collection, Types.bookmark, Types.plant, Types.tree])
        keeper = RecordingKeeper(copy: fake.copy)
        let data = MarfaData(copy: fake.copy, keeper: keeper)
        backend = MarfaShellBackend(
            instanceID: "instance-a", address: try #require(URL(string: "https://marfa.example")), data: data)
    }
}

@MainActor
struct SavedViewWriteTests {
    @Test func theCurrentListsFiltersAndSortAreSavedAsAViewThatReadsBackTheSame() async throws {
        let rig = try OrganisingRig()
        var filters = ListFilters(types: ["core.note"], tier: .library, tags: ["trip", "later"])
        filters.filter = "title contains \"x\""
        let query = ItemQuery(filters: filters, sort: Sort(field: .updatedAt, direction: .ascending))

        let saved = try await rig.backend.saveView(titled: "Trip tasks", as: query)
        #expect(saved.title == "Trip tasks")
        #expect(rig.keeper.writes == 1)
        #expect(await rig.backend.views() == [saved])

        let read = try #require(await rig.backend.query(forView: saved.id))
        #expect(read.filters.types == ["core.note"])
        #expect(read.filters.tier == .library)
        #expect(read.filters.states == [.active])
        #expect(read.sort == Sort(field: .updatedAt, direction: .ascending))
        let view = try #require(try await rig.fake.copy.items.view(saved.id))
        #expect(
            view.settings.query.filter
                == "(title contains \"x\") AND tags contains \"trip\" AND tags contains \"later\"")
    }

    @Test func aListThatShowsArchivedItemsSavesBothStates() async throws {
        let rig = try OrganisingRig()
        let query = ItemQuery(filters: ListFilters(states: [.active, .archived]))
        let saved = try await rig.backend.saveView(titled: "All", as: query)
        let view = try #require(try await rig.fake.copy.items.view(saved.id))
        #expect(view.settings.query.states == [.active, .archived])
        #expect(view.settings.sort.isEmpty)
    }

    @Test func aViewIsDeletedAndItsItemsStay() async throws {
        let rig = try OrganisingRig(items: [ShellFixtures.item("a")])
        let saved = try await rig.backend.saveView(titled: "Notes", as: ItemQuery())
        try await rig.backend.deleteView(saved.id)
        #expect(await rig.backend.views().isEmpty)
        #expect(try await rig.fake.copy.items.get("a")?.state == .active)
    }

    @Test func deletingAViewTheCopyDoesNotHoldSaysWhy() async throws {
        let rig = try OrganisingRig()
        await #expect(throws: (any Error).self) { try await rig.backend.deleteView("missing") }
    }
}

@MainActor
struct CollectionWriteTests {
    @Test func aCollectionIsMadeWithItsTitleThroughTheKeeper() async throws {
        let rig = try OrganisingRig()
        let id = try await rig.backend.createCollection(titled: "Lisbon, May 2027")
        let item = try #require(try await rig.fake.copy.items.get(id))
        #expect(item.type == "core.collection")
        #expect(item.title == "Lisbon, May 2027")
        #expect(rig.keeper.writes == 1)
    }

    @Test func aCollectionIsRenamed() async throws {
        let rig = try OrganisingRig()
        let id = try await rig.backend.createCollection(titled: "Lisbon")
        try await rig.backend.renameCollection(id, to: "Lisbon, May 2027")
        #expect(try await rig.fake.copy.items.get(id)?.title == "Lisbon, May 2027")
        #expect(rig.keeper.writes == 2)
    }

    @Test func renamingAnItemThatIsGoneSaysWhy() async throws {
        let rig = try OrganisingRig()
        let error = await #expect(throws: (any Error).self) {
            try await rig.backend.renameCollection("gone", to: "New")
        }
        #expect(error != nil)
        #expect(rig.keeper.writes == 0)
    }

    @Test func aDeleteMovesTheCollectionToTheBinAndLeavesItsItemsWhereTheyAre() async throws {
        let rig = try OrganisingRig(items: [ShellFixtures.item("a")])
        let id = try await rig.backend.createCollection(titled: "Trip")
        #expect(await rig.backend.apply(.moveToBin, to: [id]).isComplete)
        let bin = try await rig.fake.copy.items.list(ListFilters(states: [.trashed]))
        #expect(bin.rows.map(\.id) == [id])
        #expect(try await rig.fake.copy.items.get("a")?.state == .active)
    }

    @Test func whatACollectionHoldsIsUnknownWhereTheCopyCannotAnswer() async throws {
        let rig = try OrganisingRig()
        let id = try await rig.backend.createCollection(titled: "Trip")
        // The fake copy answers no edge filter, so a count it cannot make is not claimed. The live test counts.
        #expect(await rig.backend.contents(ofCollection: id) == nil)
        #expect(await rig.backend.contents(ofCollection: "a\"b") == nil)
    }
}

@MainActor
struct WebAddressWriteTests {
    @Test func aWebAddressIsSavedAsABookmarkWithItsAddress() async throws {
        let rig = try OrganisingRig()
        let address = try #require(URL(string: "https://www.timeout.com/lisbon"))
        let id = try await rig.backend.addWebAddress(address)
        let item = try #require(try await rig.fake.copy.items.get(id))
        #expect(item.type == "core.bookmark")
        #expect(item.properties["url"]?.string == "https://www.timeout.com/lisbon")
        #expect(rig.keeper.writes == 1)
    }

    @Test func anAddressWithNoHostIsRefusedBeforeAnythingIsWritten() async throws {
        let rig = try OrganisingRig()
        let address = try #require(URL(string: "mailto:a@b.example"))
        let error = await #expect(throws: (any Error).self) { try await rig.backend.addWebAddress(address) }
        #expect(error?.localizedDescription == Words.organiseAddressInvalid.string)
        #expect(rig.keeper.writes == 0)
    }
}

@MainActor
struct ChangeTypeWriteTests {
    @Test func aTypeAsksOnlyForTheRequiredFieldsTheItemLacks() async throws {
        let rig = try OrganisingRig(items: [ShellFixtures.item("a", title: "Fern")])
        let needed = try await rig.backend.fieldsNeeded(by: "app.plant", for: "a")
        #expect(needed == [RequiredField(name: "species", label: "Species")])
        #expect(try await rig.backend.fieldsNeeded(by: "core.collection", for: "a").isEmpty)
    }

    @Test func aRequiredFieldTheItemAlreadyHoldsIsNotAskedFor() async throws {
        let item = ShellFixtures.item("a", title: "Fern", extra: ["species": .string("Pteridium")])
        let rig = try OrganisingRig(items: [item])
        #expect(try await rig.backend.fieldsNeeded(by: "app.plant", for: "a").isEmpty)
    }

    @Test func aFieldThatIsNotTextIsMarkedSo() async throws {
        let rig = try OrganisingRig(items: [ShellFixtures.item("a", title: "Oak")])
        let needed = try await rig.backend.fieldsNeeded(by: "app.tree", for: "a")
        #expect(needed == [RequiredField(name: "planted", label: "Planted", isText: false)])
    }

    @Test func theTypeChangesWithTheFieldsGivenAndKeepsTheTitle() async throws {
        let rig = try OrganisingRig(items: [ShellFixtures.item("a", title: "Fern")])
        try await rig.backend.changeType(of: "a", to: "app.plant", supplying: ["species": "Pteridium"])
        let item = try #require(try await rig.fake.copy.items.get("a"))
        #expect(item.type == "app.plant")
        #expect(item.properties["species"]?.string == "Pteridium")
        #expect(item.title == "Fern")
        #expect(rig.keeper.writes == 1)
    }

    @Test func aMissingRequiredFieldRefusesTheChangeAndWritesNothing() async throws {
        let rig = try OrganisingRig(items: [ShellFixtures.item("a", title: "Fern")])
        let error = await #expect(throws: (any Error).self) {
            try await rig.backend.changeType(of: "a", to: "app.plant", supplying: [:])
        }
        #expect(error?.localizedDescription == Words.organiseNeedsField("Species"))
        #expect(rig.keeper.writes == 0)
        #expect(try await rig.fake.copy.items.get("a")?.type == "core.note")
    }

    @Test func aRequiredFieldThatIsNotTextRefusesTheChangeWithItsReason() async throws {
        let rig = try OrganisingRig(items: [ShellFixtures.item("a", title: "Oak")])
        let error = await #expect(throws: (any Error).self) {
            try await rig.backend.changeType(of: "a", to: "app.tree", supplying: [:])
        }
        #expect(error?.localizedDescription == Words.organiseFieldNotText("Planted"))
        #expect(rig.keeper.writes == 0)
    }

    @Test func aTypeTheMarfaDoesNotHaveIsRefused() async throws {
        let rig = try OrganisingRig(items: [ShellFixtures.item("a")])
        let error = await #expect(throws: (any Error).self) {
            try await rig.backend.changeType(of: "a", to: "app.nothing", supplying: [:])
        }
        #expect(error?.localizedDescription == Words.organiseTypeUnknown.string)
    }
}
