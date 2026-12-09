import BrowserCore
import Foundation
import Marfa
import MarfaTesting
import Testing

@testable import MarfaConnection

private enum MakingTypes {
    static let note = ItemType(
        id: "core.note", label: "Note", plural: "Notes",
        fields: [
            TypeField(name: "title", type: "string", declaredBy: "core.note"),
            TypeField(name: "body", type: "string", declaredBy: "core.note"),
            TypeField(name: "language", label: "Language", type: "string", declaredBy: "core.note"),
            TypeField(name: "cover", type: "thumbnail", declaredBy: "core.note"),
        ], titleField: "title", bodyField: "body")
    static let collection = ItemType(
        id: "core.collection", label: "Collection", plural: "Collections",
        fields: [
            TypeField(name: "title", label: "Title", type: "string", required: true, declaredBy: "core.collection")
        ],
        titleField: "title")
    static let plant = ItemType(
        id: "app.plant", label: "Plant", plural: "Plants",
        fields: [
            TypeField(name: "title", type: "string", declaredBy: "app.plant"),
            TypeField(name: "species", label: "Species", type: "string", required: true, declaredBy: "app.plant"),
            TypeField(name: "height", label: "Height", type: "number", declaredBy: "app.plant"),
        ], titleField: "title")
    static let album = ItemType(
        id: "app.album", label: "Album", plural: "Albums",
        fields: [
            TypeField(name: "title", type: "string", declaredBy: "app.album"),
            TypeField(name: "tracks", label: "Tracks", type: "list", required: true, declaredBy: "app.album"),
        ], titleField: "title")
    static let event = ItemType(
        id: "core.event", label: "Event", plural: "Events",
        fields: [
            TypeField(name: "title", label: "Title", type: "string", required: true, declaredBy: "core.event"),
            TypeField(name: "description", label: "Description", type: "string", declaredBy: "core.event"),
            TypeField(name: "starts_at", label: "Starts", type: "datetime", declaredBy: "core.event"),
            TypeField(name: "ends_at", label: "Ends", type: "datetime", declaredBy: "core.event"),
            TypeField(name: "place", label: "Place", type: "string", declaredBy: "core.event"),
            TypeField(
                name: "status", label: "Status", type: "enum", declaredBy: "core.event",
                definition: ["enum_values": ["tentative", "confirmed", "canceled"]]),
            TypeField(name: "attendees", label: "Attendees", type: "array", declaredBy: "core.event"),
            TypeField(name: "cover", type: "thumbnail", declaredBy: "core.event"),
        ], titleField: "title", bodyField: "description")
    static let image = ItemType(
        id: "core.file.image", label: "Image", plural: "Images",
        fields: [
            TypeField(name: "title", type: "string", declaredBy: "core.file"),
            TypeField(
                name: "blob_ref", label: "Blob Reference", type: "string", required: true, declaredBy: "core.file"),
            TypeField(name: "mime_type", label: "MIME Type", type: "string", required: true, declaredBy: "core.file"),
        ], titleField: "title")
    static let fixed = ItemType(
        id: "app.fixed", label: "Fixed", plural: "Fixed", fields: [], titleField: "title", creatable: false)

    static let parentOf = EdgeType(
        id: "parent-of", label: "Children", reverseLabel: "Parent", cardinality: "one-to-many", acyclic: true)
    static let inCollection = EdgeType(
        id: "in-collection", label: "In Collection", cardinality: "many-to-many",
        toTypeConstraints: ["core.collection"])
}

/// The adapter over a fake copy, which has no server: every write it makes is one a Mac offline makes.
@MainActor
private struct MakingRig {
    let fake: FakeCopy
    let keeper: RecordingKeeper
    let server = ScriptedServer()
    let backend: MarfaShellBackend

    init(items: [Item] = []) throws {
        fake = WorkingCopy.fake(
            items: items,
            itemTypes: [
                MakingTypes.note, MakingTypes.collection, MakingTypes.plant, MakingTypes.album, MakingTypes.fixed,
                MakingTypes.event, MakingTypes.image,
            ],
            edgeTypes: [MakingTypes.parentOf, MakingTypes.inCollection])
        keeper = RecordingKeeper(copy: fake.copy)
        backend = MarfaShellBackend(
            instanceID: "instance-a", address: try #require(URL(string: "https://marfa.example")),
            data: MarfaData(copy: fake.copy, keeper: keeper), server: server)
    }

    var creates: [QueuedWrite] { fake.writes.filter { $0.kind == .createItem } }
}

@MainActor
struct NewItemFormTests {
    @Test func theFormNamesTheTitleTheTextAndTheOtherFieldsTheAppCanSet() async throws {
        let form = try await MakingRig().backend.form(for: "core.note")
        #expect(form.titleField == "title")
        #expect(form.bodyField == "body")
        #expect(!form.titleRequired)
        #expect(form.fields == [NewItemField(name: "language", label: "Language", kind: .text)])
        #expect(form.unsettable.isEmpty)
    }

    @Test func theNewPageForAnEventOffersItsStartItsEndItsPlaceAndItsStatus() async throws {
        let form = try await MakingRig().backend.form(for: "core.event")
        #expect(form.titleField == "title")
        #expect(form.bodyField == "description")
        #expect(form.fields.map(\.name) == ["starts_at", "ends_at", "place", "status"])
        #expect(form.fields.first?.kind == .dateTime)
        #expect(form.unsettable.isEmpty)
    }

    @Test func theCatalogListsEveryFieldOfATypeBesideItsTitleAndTextInOrder() async throws {
        let types = try await MakingRig().backend.types()
        let event = try #require(types.first { $0.id == "core.event" })
        #expect(event.properties.map(\.name) == ["starts_at", "ends_at", "place", "status", "attendees"])
        #expect(event.properties.map(\.label) == ["Starts", "Ends", "Place", "Status", "Attendees"])
        #expect(event.properties.last?.change == nil)
        #expect(event.properties.first?.change?.kind == .dateTime)
    }

    @Test func aRequiredFieldTheAppCannotSetIsNamed() async throws {
        let form = try await MakingRig().backend.form(for: "app.album")
        #expect(form.unsettable == ["Tracks"])
    }

    @Test func theCatalogSaysWhichTypesCanBeMadeHere() async throws {
        let types = try await MakingRig().backend.types()
        let album = try #require(types.first { $0.id == "app.album" })
        #expect(album.unsettable == ["Tracks"])
        #expect(!album.makeable)
        #expect(types.first { $0.id == "app.plant" }?.makeable == true)
        #expect(types.first { $0.id == "app.fixed" }?.makeable == false)
    }

    @Test func aFileTypeIsMadeOnlyByAddingAFile() async throws {
        let rig = try MakingRig()
        let image = try #require(try await rig.backend.types().first { $0.id == "core.file.image" })
        #expect(image.unsettable == ["Blob Reference"])
        #expect(!image.makeable)
        let form = try await rig.backend.form(for: "core.file.image")
        #expect(form.unsettable == ["Blob Reference"])
        #expect(form.field("blob_ref") == nil)
    }

    @Test func aTypeThatCannotBeMadeOrIsUnknownIsRefused() async throws {
        let rig = try MakingRig()
        let fixed = await #expect(throws: (any Error).self) { try await rig.backend.form(for: "app.fixed") }
        #expect(fixed?.localizedDescription == Words.makingNotCreatable.string)
        let unknown = await #expect(throws: (any Error).self) { try await rig.backend.form(for: "app.none") }
        #expect(unknown?.localizedDescription == Words.organiseTypeUnknown.string)
    }
}

@MainActor
struct MakingWriteTests {
    @Test func oneCreateCarriesAnIDMadeOnThisMacAndEverythingTyped() async throws {
        let rig = try MakingRig()
        let text = "  Line one\r\n\tcafe\u{301}  \n"
        let made = try await rig.backend.make(
            NewItemDraft(
                type: "core.note", title: "Ask about the tile workshop ", properties: ["language": .text("Portuguese")],
                body: text, tags: ["azulejos", "lisbon-2027", "azulejos"], tier: .feed))
        #expect(rig.keeper.writes == 1)
        let create = try #require(rig.creates.first)
        #expect(rig.creates.count == 1)
        #expect(create.itemId == made.id)
        #expect(UUID(uuidString: made.id) != nil)
        let item = try #require(try await rig.fake.copy.items.get(made.id))
        #expect(item.properties["title"] == .string("Ask about the tile workshop "))
        #expect(sameBytes(string(of: item.properties["body"]), text))
        #expect(item.properties["language"] == .string("Portuguese"))
        #expect(item.tier == .feed)
        #expect(item.tags.sorted() == ["azulejos", "lisbon-2027"])
    }

    @Test func eachMakeHasAnIDOfItsOwn() async throws {
        let rig = try MakingRig()
        let first = try await rig.backend.make(NewItemDraft(type: "core.note", title: "One"))
        let second = try await rig.backend.make(NewItemDraft(type: "core.note", title: "One"))
        #expect(first.id != second.id)
    }

    @Test func aCollectionGoesInTheCreateAsAnEdgeFromTheItem() async throws {
        let lisbon = ItemID.make()
        let rig = try MakingRig(items: [MakingFixtures.collection(lisbon, "Lisbon, May 2027")])
        let made = try await rig.backend.make(NewItemDraft(type: "core.note", title: "Tram 28", collections: [lisbon]))
        #expect(rig.keeper.writes == 1)
        let create = try #require(rig.creates.first)
        #expect(create.body["edges"] == .object(["in-collection": .array([.string(lisbon)])]))
        let edges = try await rig.fake.copy.edges.from(made.id)
        #expect(edges.map(\.toId) == [lisbon])
        #expect(edges.map(\.edgeType) == ["in-collection"])
    }

    @Test func aParentIsLinkedAfterTheCreateFromTheParentToTheNewItem() async throws {
        let rig = try MakingRig(items: [MakingFixtures.note("p", "Lisbon in May: what we decided")])
        let made = try await rig.backend.make(NewItemDraft(type: "core.note", title: "Tiles", parent: "p"))
        #expect(made.parentRefusal == nil)
        #expect(rig.keeper.writes == 2)
        let kinds = rig.fake.writes.map(\.kind)
        #expect(kinds.first == .createItem)
        #expect(kinds.count == 2)
        let edge = try #require(try await rig.fake.copy.edges.from("p").first)
        #expect(edge.edgeType == "parent-of")
        #expect(edge.toId == made.id)
        let link = try #require(rig.fake.writes.last)
        #expect(link.dependsOn.contains(try #require(rig.creates.first).id))
    }

    @Test func aParentTheCopyRefusesLeavesTheItemMadeAndSaysWhy() async throws {
        let rig = try MakingRig(items: [MakingFixtures.note("p", "Gone", state: .trashed)])
        let made = try await rig.backend.make(NewItemDraft(type: "core.note", title: "Tiles", parent: "p"))
        #expect(made.parentRefusal != nil)
        #expect(try await rig.fake.copy.items.get(made.id)?.title == "Tiles")
        #expect(rig.creates.count == 1)
    }

    @Test func aRequiredFieldWithNoValueWritesNothing() async throws {
        let rig = try MakingRig()
        await #expect(throws: NewItemProblem.needs(label: "Species")) {
            try await rig.backend.make(NewItemDraft(type: "app.plant", title: "Fern"))
        }
        await #expect(throws: NewItemProblem.needs(label: "Species")) {
            try await rig.backend.make(
                NewItemDraft(type: "app.plant", title: "Fern", properties: ["species": .text("  ")]))
        }
        #expect(rig.keeper.writes == 0)
        #expect(rig.fake.writes.isEmpty)
    }

    @Test func aRequiredTitleWithNoValueWritesNothing() async throws {
        let rig = try MakingRig()
        await #expect(throws: NewItemProblem.needsTitle) {
            try await rig.backend.make(NewItemDraft(type: "core.collection", title: " \n"))
        }
        #expect(rig.fake.writes.isEmpty)
    }

    @Test func aTypeThatNeedsAFieldTheAppCannotSetWritesNothing() async throws {
        let rig = try MakingRig()
        await #expect(throws: NewItemProblem.cannotSet(label: "Tracks")) {
            try await rig.backend.make(NewItemDraft(type: "app.album", title: "Pink Moon"))
        }
        #expect(rig.fake.writes.isEmpty)
    }

    @Test func aRequiredFieldWithAValueIsSentAsItsKindStoresIt() async throws {
        let rig = try MakingRig()
        let made = try await rig.backend.make(
            NewItemDraft(
                type: "app.plant", title: "Fern", properties: ["species": .text("Pteridium"), "height": .text("40")]))
        let item = try #require(try await rig.fake.copy.items.get(made.id))
        #expect(item.properties["species"] == .string("Pteridium"))
        #expect(item.properties["height"] == .integer(40))
    }

    @Test func aCollectionTheCopyNoLongerHoldsWritesNothing() async throws {
        let rig = try MakingRig(items: [MakingFixtures.note("n", "Not a collection")])
        for gone in ["missing", "n"] {
            let error = await #expect(throws: (any Error).self) {
                try await rig.backend.make(NewItemDraft(type: "core.note", title: "Tiles", collections: [gone]))
            }
            #expect(error?.localizedDescription == Words.makingCollectionGone.string)
        }
        #expect(rig.fake.writes.isEmpty)
    }

    /// The fake copy has no server, as a Mac offline has none: the create is queued and the item can be opened.
    @Test func anItemIsMadeOfflineAndHeldAtOnce() async throws {
        let rig = try MakingRig()
        let made = try await rig.backend.make(NewItemDraft(type: "core.note", title: "On the train"))
        #expect(try await rig.fake.copy.items.get(made.id)?.title == "On the train")
        #expect(rig.creates.first?.verdict == nil)
    }
}

@MainActor
struct FileCopiesTests {
    @Test func eachFileSaysWhetherTheMarfaHoldsItsBytesInTheOrderAsked() async throws {
        let rig = try MakingRig()
        rig.server.fileMatches = [
            "azulejos.jpg": .held(
                hash: "sha256:1", items: [FileHolder(id: "f1", type: "core.image", title: "azulejos.jpg")],
                more: false),
            "ferry-times.pdf": .held(hash: "sha256:2", items: [], more: false),
            "folder": .notAFile,
            "locked.heic": .unreadable,
        ]
        let files = ["azulejos.jpg", "ferry-times.pdf", "folder", "locked.heic"].map { URL(filePath: "/tmp/\($0)") }
        let copies = try await rig.backend.copies(of: files)
        #expect(copies == [.held(count: 1), .notHeld, .unreadable, .unreadable])
        #expect(rig.server.filesAsked == [files])
    }

    @Test func offlineTheCheckThrows() async throws {
        let rig = try MakingRig()
        rig.server.offline = true
        await #expect(throws: (any Error).self) { try await rig.backend.copies(of: [URL(filePath: "/tmp/a.jpg")]) }
    }
}

private enum MakingFixtures {
    static func note(_ id: String, _ title: String, state: ItemState = .active) -> Item {
        item(id, title, type: "core.note", state: state)
    }

    static func collection(_ id: String, _ title: String) -> Item {
        item(id, title, type: "core.collection")
    }

    private static func item(_ id: String, _ title: String, type: String, state: ItemState = .active) -> Item {
        Item(
            id: id, type: type, properties: ["title": .string(title)], state: state, tier: .library, version: 1,
            schemaVersion: 1, source: "marfa", sourceId: nil, occurredAt: "2026-01-02T03:04:05Z",
            createdAt: "2026-01-02T03:04:05Z", updatedAt: "2026-01-03T03:04:05Z", tags: [], title: title, body: nil)
    }
}
