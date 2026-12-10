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
    static let contact = ItemType(
        id: "app.contact", label: "Contact", plural: "Contacts",
        fields: [
            TypeField(name: "title", type: "string", declaredBy: "app.contact"),
            TypeField(name: "site", label: "Site", type: "url", required: true, declaredBy: "app.contact"),
            TypeField(name: "email", label: "Email", type: "email", required: true, declaredBy: "app.contact"),
        ], titleField: "title")
}

/// The adapter over a fake copy that knows the types the small sheets make and change.
@MainActor
private struct OrganisingRig {
    let fake: FakeCopy
    let keeper: RecordingKeeper
    let backend: MarfaShellBackend

    init(items: [Item] = [], edges: [Edge] = [], reads: ScriptedReads? = nil) throws {
        fake = WorkingCopy.fake(
            items: items, edges: edges,
            itemTypes: [ShellFixtures.note, Types.collection, Types.bookmark, Types.plant, Types.tree, Types.contact])
        keeper = RecordingKeeper(copy: fake.copy)
        let data = MarfaData(copy: fake.copy, keeper: keeper)
        backend = MarfaShellBackend(
            instanceID: "instance-a", address: try #require(URL(string: "https://marfa.example")), data: data,
            server: nil, reads: reads)
    }
}

@MainActor
struct SavedViewWriteTests {
    @Test func theCurrentListsFiltersAndSortAreSavedAsAViewThatReadsBackTheSame() async throws {
        let rig = try OrganisingRig()
        var filters = ListFilters(types: ["core.note"], tier: .library, tags: ["trip", "later"])
        filters.filter = "properties.title contains \"x\""
        let query = ItemQuery(filters: filters, sort: Sort(field: .updatedAt, direction: .ascending))

        let saved = try await rig.backend.saveView(titled: "Trip tasks", as: query, idempotencyKey: "k1")
        #expect(saved.title == "Trip tasks")
        #expect(rig.keeper.writes == 1)
        #expect(try await rig.backend.views().views == [saved])

        let read = try #require(await rig.backend.query(forView: saved.id)).query
        #expect(read.filters.types == ["core.note"])
        #expect(read.filters.tier == .library)
        #expect(read.filters.states == [.active])
        #expect(read.sort == Sort(field: .updatedAt, direction: .ascending))
        let view = try #require(try await rig.fake.copy.items.view(saved.id))
        #expect(
            view.settings.query.filter
                == "properties.title contains \"x\" AND tags contains \"trip\" AND tags contains \"later\"")
    }

    @Test func aRetryUnderTheSameKeyAnswersTheFirstView() async throws {
        let rig = try OrganisingRig()
        let first = try await rig.backend.saveView(titled: "Notes", as: ItemQuery(), idempotencyKey: "same")
        let again = try await rig.backend.saveView(titled: "Notes", as: ItemQuery(), idempotencyKey: "same")
        #expect(again.id == first.id)
        #expect(try await rig.backend.views().views == [first])
    }

    @Test func tagsJoinAFilterOfAllConditionsBesideThem() throws {
        #expect(try MarfaShellBackend.viewFilter(nil, tags: ["trip"]) == "tags contains \"trip\"")
        #expect(try MarfaShellBackend.viewFilter(nil, tags: []) == nil)
        #expect(
            try MarfaShellBackend.viewFilter("type neq \"core.note\" AND tier eq \"library\"", tags: ["trip"])
                == "type neq \"core.note\" AND tier eq \"library\" AND tags contains \"trip\"")
        #expect(
            try MarfaShellBackend.viewFilter("type neq \"core.note\" AND tier eq \"library\"", tags: [])
                == "type neq \"core.note\" AND tier eq \"library\"")
    }

    @Test func tagsJoinAMatchAnyGroupWithoutPuttingItInAnother() throws {
        let any = "(tags contains \"a\" OR tags contains \"b\")"
        #expect(try MarfaShellBackend.viewFilter(any, tags: []) == any)
        #expect(
            try MarfaShellBackend.viewFilter(any, tags: ["lisbon"])
                == "(tags contains \"a\" OR tags contains \"b\") AND tags contains \"lisbon\"")
        #expect(
            try MarfaShellBackend.viewFilter("tags contains \"a\" OR tags contains \"b\"", tags: ["lisbon"])
                == "(tags contains \"a\" OR tags contains \"b\") AND tags contains \"lisbon\"")
    }

    @Test func aMatchAnyFilterThatHoldsAGroupCannotTakeATag() {
        let error = #expect(throws: (any Error).self) {
            try MarfaShellBackend.viewFilter(
                "(tier eq \"feed\" AND type eq \"core.note\") OR tags contains \"a\"", tags: ["b"])
        }
        #expect(error?.localizedDescription == Words.organiseFilterGroups.string)
    }

    @Test func aTagWithAQuoteIsSpelledSoTheFilterSelectsIt() throws {
        let filter = try #require(try MarfaShellBackend.viewFilter(nil, tags: ["say \"hi\""]))
        #expect(
            try FilterExpression(decoding: filter).conditions == [
                .condition(FilterCondition(field: .tags, operator: .contains, value: .text("say \"hi\"")))
            ])
    }

    @Test func aListThatShowsArchivedItemsSavesBothStates() async throws {
        let rig = try OrganisingRig()
        let query = ItemQuery(filters: ListFilters(states: [.active, .archived]))
        let saved = try await rig.backend.saveView(titled: "All", as: query, idempotencyKey: "k1")
        let view = try #require(try await rig.fake.copy.items.view(saved.id))
        #expect(view.settings.query.states == [.active, .archived])
        #expect(view.settings.sort.isEmpty)
    }

    @Test func aViewIsDeletedAndItsItemsStay() async throws {
        let rig = try OrganisingRig(items: [ShellFixtures.item("a")])
        let saved = try await rig.backend.saveView(titled: "Notes", as: ItemQuery(), idempotencyKey: "k1")
        try await rig.backend.deleteView(saved.id)
        #expect(try await rig.backend.views().views.isEmpty)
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
        let id = ItemID.make()
        try await rig.backend.createCollection(titled: "Lisbon, May 2027", id: id)
        let item = try #require(try await rig.fake.copy.items.get(id))
        #expect(item.type == "core.collection")
        #expect(item.title == "Lisbon, May 2027")
        #expect(rig.keeper.writes == 1)
    }

    @Test func aCollectionSentTwiceWithOneIDIsMadeOnce() async throws {
        let rig = try OrganisingRig()
        let id = ItemID.make()
        try await rig.backend.createCollection(titled: "352 Lisbon", id: id)
        try await rig.backend.createCollection(titled: "352 Lisbon", id: id)
        let collections = try await rig.fake.copy.items.list(ListFilters(types: ["core.collection"]))
        #expect(collections.rows.map(\.id) == [id])
        #expect(try await rig.fake.copy.items.get(id)?.title == "352 Lisbon")
    }

    @Test func aCollectionIsRenamedAtTheVersionRead() async throws {
        let rig = try OrganisingRig()
        let id = ItemID.make()
        try await rig.backend.createCollection(titled: "Lisbon", id: id)
        let basis = try await rig.backend.basis(of: id)
        #expect(basis.type == "core.collection")
        #expect(basis.title == "Lisbon")
        try await rig.backend.renameCollection(id, to: "Lisbon, May 2027", at: basis.version)
        #expect(try await rig.fake.copy.items.get(id)?.title == "Lisbon, May 2027")
        #expect(rig.keeper.writes == 2)
    }

    @Test func aRenameAtAnOlderVersionIsRefusedAndKeepsTheNewerName() async throws {
        // The sheet opened at version 1; the copy has since synced version 2 from another device.
        let rig = try OrganisingRig(items: [
            ShellFixtures.item("c", title: "Porto", type: "core.collection", version: 2)
        ])
        let error = await #expect(throws: (any Error).self) {
            try await rig.backend.renameCollection("c", to: "Faro", at: 1)
        }
        #expect(error?.localizedDescription == Words.organiseRenamedElsewhere.string)
        #expect(try await rig.fake.copy.items.get("c")?.title == "Porto")
        #expect(rig.keeper.writes == 0)
    }

    @Test func renamingAnItemThatIsGoneSaysWhy() async throws {
        let rig = try OrganisingRig()
        await #expect(throws: (any Error).self) { try await rig.backend.basis(of: "gone") }
        let error = await #expect(throws: (any Error).self) {
            try await rig.backend.renameCollection("gone", to: "New", at: 1)
        }
        #expect(error != nil)
    }

    @Test func aDeleteMovesTheCollectionToTheBinAndLeavesItsItemsWhereTheyAre() async throws {
        let rig = try OrganisingRig(items: [ShellFixtures.item("a")])
        let id = ItemID.make()
        try await rig.backend.createCollection(titled: "Trip", id: id)
        #expect(await rig.backend.apply(.moveToBin, to: [id]).failures.isEmpty)
        let bin = try await rig.fake.copy.items.list(ListFilters(states: [.trashed]))
        #expect(bin.rows.map(\.id) == [id])
        #expect(try await rig.fake.copy.items.get("a")?.state == .active)
    }
}

@MainActor
struct WebAddressWriteTests {
    @Test func aWebAddressIsSavedAsABookmarkWithItsAddressAndItsName() async throws {
        let rig = try OrganisingRig()
        let address = try #require(URL(string: "https://www.timeout.com/lisbon"))
        let id = ItemID.make()
        try await rig.backend.addWebAddress(address, titled: "Lisbon guide", id: id)
        let item = try #require(try await rig.fake.copy.items.get(id))
        #expect(item.type == "core.bookmark")
        #expect(item.properties["url"]?.string == "https://www.timeout.com/lisbon")
        #expect(item.properties["title"]?.string == "Lisbon guide")
        #expect(rig.keeper.writes == 1)
    }

    @Test func aBookmarkIsAskedOfTheCopyByEverySpellingOfItsAddressForOneRow() async throws {
        let reads = ScriptedReads()
        let rig = try OrganisingRig(reads: reads)
        #expect(try await rig.backend.bookmark(holding: try #require(WebAddress(typed: "example.com/a"))) == nil)
        reads.firstItems = [bookmark("b1", url: "http://example.com/a/", title: "Example")]
        let found = try await rig.backend.bookmark(holding: try #require(WebAddress(typed: "example.com/a")))
        #expect(found == NamedItem(id: "b1", title: "Example"))

        let asked = try #require(reads.listed.last)
        #expect(asked.types == ["core.bookmark"])
        #expect(asked.states == [.active, .archived])
        #expect(asked.limit == 1)
        let filter = try FilterExpression(decoding: try #require(asked.filter))
        guard case .condition(let condition)? = filter.conditions.first, case .list(let values)? = condition.value
        else {
            Issue.record("The filter is \(filter)")
            return
        }
        #expect(condition.field == .property("url"))
        #expect(condition.operator == .in)
        let spellings = [
            "https://example.com/a", "https://example.com/a/", "http://example.com/a", "http://example.com/a/",
        ]
        #expect(Set(values) == Set(spellings.map(FilterValue.text)))
    }

    @Test func aBookmarkWithNoTitleIsNamedByItsHost() async throws {
        let reads = ScriptedReads()
        reads.firstItems = [bookmark("b1", url: "https://www.example.com", title: nil)]
        let rig = try OrganisingRig(reads: reads)
        let found = try await rig.backend.bookmark(holding: try #require(WebAddress(typed: "www.example.com/")))
        #expect(found?.title == "example.com")
    }

    private func bookmark(_ id: String, url: String, title: String?) -> Item {
        ShellFixtures.item(id, title: title, type: "core.bookmark", extra: ["url": .string(url)])
    }

    @Test func aWebAddressSentTwiceWithOneIDIsSavedOnce() async throws {
        let rig = try OrganisingRig()
        let address = try #require(URL(string: "https://www.timeout.com/lisbon"))
        let id = ItemID.make()
        try await rig.backend.addWebAddress(address, titled: "Lisbon", id: id)
        try await rig.backend.addWebAddress(address, titled: "Lisbon", id: id)
        let bookmarks = try await rig.fake.copy.items.list(ListFilters(types: ["core.bookmark"]))
        #expect(bookmarks.rows.map(\.id) == [id])
    }

    @Test func anAddressWithNoHostIsRefusedBeforeAnythingIsWritten() async throws {
        let rig = try OrganisingRig()
        let address = try #require(URL(string: "mailto:a@b.example"))
        let error = await #expect(throws: (any Error).self) {
            try await rig.backend.addWebAddress(address, titled: "b.example", id: ItemID.make())
        }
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

    @Test func aWebAddressOrAnEmailAddressIsAskedForInALine() async throws {
        let rig = try OrganisingRig(items: [ShellFixtures.item("a", title: "Ana")])
        let needed = try await rig.backend.fieldsNeeded(by: "app.contact", for: "a")
        #expect(needed == [RequiredField(name: "site", label: "Site"), RequiredField(name: "email", label: "Email")])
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
