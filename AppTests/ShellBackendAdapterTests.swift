import BrowserCore
import BrowserShell
import Foundation
import Marfa
import MarfaTesting
import Testing

/// The server-only calls, scripted, with a record of what the adapter asked.
final class ScriptedServer: ServerItems {
    /// The bin's pages, each under the cursor that asks for it. `nil` asks for the first.
    var pages: [String?: BinPage] = [:]
    /// The items the copy does not hold, which a purge with no version cannot name.
    var notHeld: Set<String> = []
    var refusedPurges: Set<String> = []
    var binFails = false

    private(set) var binReads: [String?] = []
    private(set) var purged: [Purge] = []
    private(set) var previewed: [[String]] = []

    struct Purge: Equatable {
        var id: String
        var version: Int64?
    }

    func bin(after cursor: String?, limit: Int) async throws -> BinPage {
        binReads.append(cursor)
        if binFails { throw MarfaError.noConnection(message: "The server cannot be reached.") }
        return pages[cursor] ?? BinPage(items: [], nextCursor: nil)
    }

    func purge(_ id: String, version: Int64?) async throws {
        if version == nil, notHeld.contains(id) {
            throw MarfaError.notFound(code: "not_held", message: "The copy does not hold \(id).", server: nil)
        }
        if refusedPurges.contains(id) {
            throw MarfaError.forbidden(code: "forbidden", message: "The key may not purge \(id).", server: nil)
        }
        purged.append(Purge(id: id, version: version))
    }

    func previewTrash(ids: [String]) async throws -> TrashPreview {
        previewed.append(ids)
        throw MarfaError.noConnection(message: "The server cannot be reached.")
    }

    func trash(_ preview: TrashPreview) async throws {}
}

enum Fixtures {
    static let note = ItemType(
        id: "core.note", label: "Note",
        fields: [
            TypeField(name: "title", type: "string", declaredBy: "core.note"),
            TypeField(name: "body", type: "string", declaredBy: "core.note"),
        ], titleField: "title", bodyField: "body", icon: "lucide:notebook")

    static let image = ItemType(
        id: "core.image", label: "Image", parent: "core.file",
        fields: [
            TypeField(name: "title", type: "string", declaredBy: "core.file"),
            TypeField(name: "blob_ref", type: "string", declaredBy: "core.file"),
        ], titleField: "title", creatable: false)

    static func item(
        _ id: String, title: String? = nil, body: String? = nil, type: String = "core.note",
        state: ItemState = .active, tier: Tier? = .library, version: Int64 = 1, tags: [String] = []
    ) -> Item {
        var properties: JSONObject = [:]
        if let title { properties["title"] = .string(title) }
        if let body { properties["body"] = .string(body) }
        return Item(
            id: id, type: type, properties: properties, state: state, tier: tier, version: version, schemaVersion: 1,
            source: "marfa", sourceId: nil, occurredAt: "2026-01-02T03:04:05Z", createdAt: "2026-01-02T03:04:05Z",
            updatedAt: "2026-01-03T03:04:05Z", tags: tags, title: title, body: body)
    }
}

/// The adapter over a fake copy and a scripted server.
struct Rig {
    let fake: FakeCopy
    let server = ScriptedServer()
    let backend: MarfaShellBackend

    init(items: [Item] = [], views: [SavedView] = []) throws {
        fake = WorkingCopy.fake(items: items, itemTypes: [Fixtures.note, Fixtures.image], views: views)
        backend = MarfaShellBackend(
            instanceID: "instance-a", address: try #require(URL(string: "https://marfa.example")), copy: fake.copy,
            server: server)
    }
}

struct CatalogTests {
    @Test func aTypeIsNamedAndSaysWhetherItHoldsAFileAndCanBeMade() async throws {
        let types = try await Rig().backend.types()
        let note = try #require(types.first { $0.id == "core.note" })
        #expect(note.label == "Note")
        #expect(note.plural == "Notes")
        #expect(note.icon == "lucide:notebook")
        #expect(!note.isFile)
        #expect(note.creatable)

        let image = try #require(types.first { $0.id == "core.image" })
        #expect(image.parent == "core.file")
        #expect(image.isFile)
        #expect(!image.creatable)
    }

    @Test func onlyActiveViewsAreListedByTitle() async throws {
        let rig = try Rig(views: [
            SavedView(id: "v1", version: 1, settings: ViewSettings(title: "Reading")),
            SavedView(id: "v2", version: 1, state: .archived, settings: ViewSettings(title: "Old")),
        ])
        #expect(await rig.backend.views() == [NamedItem(id: "v1", title: "Reading")])
    }

    @Test func anItemsWebAddressIsMadeFromTheMarfasAddress() throws {
        let id = "0190a1b2-c3d4-7e5f-8a9b-0c1d2e3f4a5b"
        #expect(try Rig().backend.webURL(of: id)?.absoluteString == "https://marfa.example/i/\(id)")
        #expect(try Rig().backend.webURL(of: "not an id") == nil)
    }

    @Test func tagsAreCountedFromTheCopy() async throws {
        let rig = try Rig(items: [
            Fixtures.item("a", tags: ["later", "plan"]), Fixtures.item("b", tags: ["later"]),
        ])
        #expect(await rig.backend.tags() == [TagUse(name: "later", count: 2), TagUse(name: "plan", count: 1)])
    }
}

struct SavedViewQueryTests {
    private func query(_ query: ViewQuery, sort: [ViewSort] = []) async throws -> ItemQuery {
        let view = SavedView(id: "v1", version: 1, settings: ViewSettings(title: "View", query: query, sort: sort))
        return try #require(await Rig(views: [view]).backend.query(forView: "v1"))
    }

    @Test func aViewThatNamesNoStatesListsActiveAndArchivedItems() async throws {
        #expect(try await query(ViewQuery()).filters.states == [.active, .archived])
    }

    @Test func aViewThatNamesItsStatesListsThose() async throws {
        #expect(try await query(ViewQuery(states: [.active])).filters.states == [.active])
        #expect(try await query(ViewQuery(states: [.archived])).filters.states == [.archived])
    }

    @Test func aViewsTypesTierFilterAndPlaceCarryOver() async throws {
        let carried = try await query(
            ViewQuery(types: ["core.note"], tier: .feed, filter: "tags eq \"x\"", beneath: "root"),
            sort: [ViewSort(by: "updated_at", direction: .ascending)])
        #expect(carried.filters.types == ["core.note"])
        #expect(carried.filters.tier == .feed)
        #expect(carried.filters.filter == "tags eq \"x\"")
        #expect(carried.filters.beneath == "root")
        #expect(carried.sort == Sort(field: .updatedAt, direction: .ascending))
    }

    @Test func aViewOfBothTiersNarrowsToNeither() async throws {
        #expect(try await query(ViewQuery(tier: .all)).filters.tier == nil)
        #expect(try await query(ViewQuery()).filters.types == nil)
    }

    @Test func aViewTheCopyDoesNotHoldHasNoQuery() async throws {
        #expect(try await Rig().backend.query(forView: "missing") == nil)
    }
}

struct ItemActionTests {
    @Test func anActionQueuesOneWriteForEachItemAndTheCopyShowsIt() async throws {
        let rig = try Rig(items: [Fixtures.item("a", tier: .feed), Fixtures.item("b")])
        #expect(await rig.backend.apply(.setTier(.library), to: ["a"]).isComplete)
        #expect(try await rig.fake.copy.items.get("a")?.tier == .library)

        #expect(await rig.backend.apply(.archive, to: ["a", "b"]).isComplete)
        #expect(try await rig.fake.copy.items.get("b")?.state == .archived)
        #expect(await rig.backend.apply(.unarchive, to: ["b"]).isComplete)
        #expect(try await rig.fake.copy.items.get("b")?.state == .active)

        #expect(await rig.backend.apply(.addTag("later"), to: ["b"]).isComplete)
        #expect(try await rig.fake.copy.items.get("b")?.tags == ["later"])
        #expect(await rig.backend.apply(.removeTag("later"), to: ["b"]).isComplete)
        #expect(try await rig.fake.copy.items.get("b")?.tags == [])
        #expect(rig.fake.writes.count == 6)
    }

    @Test func aDeleteGoesToTheBinThroughTheQueueAndComesBack() async throws {
        let rig = try Rig(items: [Fixtures.item("a")])
        #expect(await rig.backend.apply(.moveToBin, to: ["a"]).isComplete)
        let bin = try await rig.fake.copy.items.list(ListFilters(states: [.trashed]))
        #expect(bin.rows.map(\.id) == ["a"])
        #expect(await rig.backend.apply(.restore, to: ["a"]).isComplete)
        #expect(try await rig.fake.copy.items.get("a")?.state == .active)
        #expect(rig.server.purged.isEmpty)
    }

    @Test func aFailureOnOneItemIsNamedAndTheOthersStillChange() async throws {
        let rig = try Rig(items: [Fixtures.item("a"), Fixtures.item("c")])
        let result = await rig.backend.apply(.archive, to: ["a", "missing", "c"])
        #expect(result.failures.map(\.id) == ["missing"])
        #expect(result.failures.first?.reason.isEmpty == false)
        #expect(try await rig.fake.copy.items.get("c")?.state == .archived)
    }

    @Test func aNewItemIsMadeInTheTierAsked() async throws {
        let rig = try Rig()
        let id = try await rig.backend.createItem(type: "core.note", tier: .library)
        let made = try #require(try await rig.fake.copy.items.get(id))
        #expect(made.type == "core.note")
        #expect(made.tier == .library)
    }
}

struct DeletePreviewTests {
    @Test func aPreviewNamesEachItemOnceAndAsksForTwentyAtATime() {
        let ids = (0..<45).map { "i\($0)" } + ["i0", "i44"]
        let chunks = MarfaShellBackend.previewChunks(of: ids)
        #expect(chunks.map(\.count) == [20, 20, 5])
        #expect(chunks.flatMap { $0 } == (0..<45).map { "i\($0)" })
    }

    @Test func aPreviewTheServerCannotGiveIsAnErrorAndChangesNothing() async throws {
        let rig = try Rig(items: [Fixtures.item("a")])
        await #expect(throws: MarfaError.self) { try await rig.backend.deletePreview(of: ["a"]) }
        #expect(rig.server.previewed == [["a"]])
        #expect(rig.fake.writes.isEmpty)
        #expect(try await rig.fake.copy.items.get("a")?.state == .active)
    }
}

struct BinTests {
    private func page(_ ids: [String], version: Int64 = 7, next: String? = nil) -> BinPage {
        BinPage(items: ids.map { Fixtures.item($0, state: .trashed, version: version) }, nextCursor: next)
    }

    @Test func emptyingTheBinPurgesEveryPageAtTheVersionTheServerGave() async throws {
        let rig = try Rig()
        rig.server.pages = [nil: page(["a", "b"], next: "c1"), "c1": page(["c"], version: 9)]
        rig.server.notHeld = ["a", "b", "c"]

        let result = await rig.backend.emptyBin()
        #expect(result.isComplete)
        #expect(rig.server.binReads == [nil, "c1"])
        #expect(
            rig.server.purged == [
                .init(id: "a", version: 7), .init(id: "b", version: 7), .init(id: "c", version: 9),
            ])
    }

    @Test func emptyingTheBinGoesOnPastAnItemTheServerRefuses() async throws {
        let rig = try Rig()
        rig.server.pages = [nil: page(["a", "b"], next: "c1"), "c1": page(["c"])]
        rig.server.refusedPurges = ["b"]

        let result = await rig.backend.emptyBin()
        #expect(result.failures.map(\.id) == ["b"])
        #expect(rig.server.purged.map(\.id) == ["a", "c"])
    }

    @Test func emptyingTheBinSaysWhenTheServerCannotBeRead() async throws {
        let rig = try Rig()
        rig.server.binFails = true
        let result = await rig.backend.emptyBin()
        #expect(result.failures.count == 1)
        #expect(rig.server.purged.isEmpty)
    }

    @Test func deletingForGoodAnItemTheCopyHoldsSendsItOnce() async throws {
        let rig = try Rig(items: [Fixtures.item("a", state: .trashed)])
        #expect(await rig.backend.apply(.purge, to: ["a"]).isComplete)
        #expect(rig.server.purged == [.init(id: "a", version: nil)])
        #expect(rig.server.binReads.isEmpty)
    }

    @Test func deletingForGoodAnItemTheCopyDoesNotHoldUsesTheServersVersion() async throws {
        let rig = try Rig()
        rig.server.notHeld = ["far"]
        rig.server.pages = [nil: page(["x"], next: "c1"), "c1": page(["far"], version: 12, next: "c2")]

        let result = await rig.backend.apply(.purge, to: ["far"])
        #expect(result.isComplete)
        #expect(rig.server.purged == [.init(id: "far", version: 12)])
        #expect(rig.server.binReads == [nil, "c1"])
    }

    @Test func deletingForGoodAnItemThatIsNotInTheBinSaysSo() async throws {
        let rig = try Rig()
        rig.server.notHeld = ["gone"]
        rig.server.pages = [nil: page(["x"])]
        let result = await rig.backend.apply(.purge, to: ["gone"])
        #expect(result.failures.map(\.id) == ["gone"])
        #expect(rig.server.purged.isEmpty)
    }
}

struct SearchTests {
    @Test func aHitCarriesItsRowAndItsExcerptWithATypedTagAsText() async throws {
        let rig = try Rig(items: [
            Fixtures.item("a", title: "Weekly", body: "The plan for <next> week"), Fixtures.item("b", title: "Other"),
        ])
        let hits = try await rig.backend.search("plan", limit: 10)
        let hit = try #require(hits.first)
        #expect(hits.count == 1)
        #expect(hit.row.id == "a")
        #expect(hit.row.title == "Weekly")
        #expect(hit.row.type == "core.note")
        let excerpt = try #require(hit.excerpt)
        #expect(excerpt.runs.contains { $0.isMatch && $0.text.lowercased() == "plan" })
        #expect(excerpt.text.contains("<next>"))
        #expect(!excerpt.text.contains("<mark>"))
    }
}
