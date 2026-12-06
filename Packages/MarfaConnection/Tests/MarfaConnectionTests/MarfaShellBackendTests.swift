import BrowserCore
import Foundation
import Marfa
import MarfaTesting
import Testing

@testable import MarfaConnection

/// The server-only calls, scripted, with a record of what the adapter asked.
@MainActor
final class ScriptedServer: ServerItems {
    /// The bin's pages, each under the cursor that asks for it. `nil` asks for the first.
    var pages: [String?: BinPage] = [:]
    /// The items the copy does not hold, which a purge with no version cannot name.
    var notHeld: Set<String> = []
    var refusedPurges: Set<String> = []
    /// The items the copy holds in the Bin, at their versions.
    var heldInBin: [String: Int64] = [:]
    /// The version the server holds each item in the bin at, where a test sets one.
    var binVersions: [String: Int64] = [:]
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
        if let version, let current = binVersions[id], version != current {
            throw MarfaError.versionConflict(message: "\(id) is at version \(current).", server: nil)
        }
        if refusedPurges.contains(id) {
            throw MarfaError.forbidden(code: "forbidden", message: "The key may not purge \(id).", server: nil)
        }
        purged.append(Purge(id: id, version: version))
    }

    // The trash, as the server answers it.

    /// Each item's children, which a trash takes with it.
    var children: [String: [String]] = [:]
    /// Items with a write still waiting to be sent, which the package refuses a trash of.
    var waiting: Set<String> = []
    /// Whether the keeper sending the waiting writes clears them.
    var sendClears = true
    /// What else changes when the waiting writes are sent, such as a child added on another device.
    var onSend: (() -> Void)?
    /// Items deleted for good elsewhere.
    var gone: Set<String> = []
    var offline = false
    /// What every preview throws, where set.
    var previewFailure: MarfaError?

    private(set) var inBin: Set<String> = []
    private(set) var trashed: [[String]] = []
    /// How many previews the server had answered each time the keeper sent the queue.
    private(set) var sentAfterPreviews: [Int] = []

    func previewTrash(ids: [String]) async throws -> DeletePlan {
        previewed.append(ids)
        if offline { throw MarfaError.noConnection(message: "The server cannot be reached.") }
        if let previewFailure { throw previewFailure }
        return try plan(for: ids)
    }

    func trash(_ plan: DeletePlan) async throws {
        let all = plan.named + plan.takes.map(\.id)
        let held = all.filter(waiting.contains)
        if !held.isEmpty {
            let writes = held.map { JSONValue.object(["id": .string("write-\($0)"), "item": .string($0)]) }
            throw MarfaError.validation(
                code: "writes_waiting", message: "A write waits.", details: .object(["writes": .array(writes)]),
                server: nil)
        }
        guard try self.plan(for: plan.named) == plan else {
            throw MarfaError.trashPlanChanged(message: "The plan changed.", server: nil)
        }
        inBin.formUnion(all)
        trashed.append(plan.named)
    }

    func heldBinVersion(of id: String) async -> Int64? { heldInBin[id] }

    /// What the keeper sending the queue does to the server.
    func keeperSent() {
        sentAfterPreviews.append(previewed.count)
        if sendClears { waiting = [] }
        onSend?()
    }

    private func plan(for ids: [String]) throws -> DeletePlan {
        if let missing = ids.first(where: { inBin.contains($0) || gone.contains($0) }) {
            throw MarfaError.notFound(code: "item_not_found", message: "No item \(missing).", server: nil)
        }
        return DeletePlan(
            entries: ids.map { id in
                DeletePlan.Entry(
                    id: id, type: "core.note", takes: descendants(of: id).map { .init(id: $0, type: "core.note") })
            })
    }

    private func descendants(of id: String) -> [String] {
        (children[id] ?? []).filter { !inBin.contains($0) && !gone.contains($0) }.flatMap { [$0] + descendants(of: $0) }
    }
}

enum ShellFixtures {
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

/// The adapter over a fake copy, a scripted server and a keeper that records each send.
@MainActor
struct Rig {
    let fake: FakeCopy
    let server = ScriptedServer()
    let reads = ScriptedReads()
    let keeper = RecordingKeeper()
    let backend: MarfaShellBackend

    init(items: [Item] = [], edges: [Edge] = [], views: [SavedView] = []) throws {
        fake = WorkingCopy.fake(
            items: items, edges: edges, itemTypes: [ShellFixtures.note, ShellFixtures.image], views: views)
        let data = MarfaData(copy: fake.copy, keeper: keeper)
        backend = MarfaShellBackend(
            instanceID: "instance-a", address: try #require(URL(string: "https://marfa.example")), data: data,
            server: server, reads: reads)
        keeper.whenSending { [server] in server.keeperSent() }
    }
}

@MainActor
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
            ShellFixtures.item("a", tags: ["later", "plan"]), ShellFixtures.item("b", tags: ["later"]),
        ])
        #expect(await rig.backend.tags() == [TagUse(name: "later", count: 2), TagUse(name: "plan", count: 1)])
    }
}

@MainActor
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

@MainActor
struct ItemActionTests {
    @Test func anActionQueuesOneWriteForEachItemAndTheCopyShowsIt() async throws {
        let rig = try Rig(items: [ShellFixtures.item("a", tier: .feed), ShellFixtures.item("b")])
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
        let rig = try Rig(items: [ShellFixtures.item("a")])
        #expect(await rig.backend.apply(.moveToBin, to: ["a"]).isComplete)
        let bin = try await rig.fake.copy.items.list(ListFilters(states: [.trashed]))
        #expect(bin.rows.map(\.id) == ["a"])
        #expect(await rig.backend.apply(.restore, to: ["a"]).isComplete)
        #expect(try await rig.fake.copy.items.get("a")?.state == .active)
        #expect(rig.server.purged.isEmpty)
    }

    @Test func aFailureOnOneItemIsNamedAndTheOthersStillChange() async throws {
        let rig = try Rig(items: [ShellFixtures.item("a"), ShellFixtures.item("c")])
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

@MainActor
struct DeletePreviewTests {
    @Test func aPreviewNamesEachItemOnceAndAsksForTwentyAtATime() {
        let ids = (0..<45).map { "i\($0)" } + ["i0", "i44"]
        let chunks = MarfaShellBackend.previewChunks(of: ids)
        #expect(chunks.map(\.count) == [20, 20, 5])
        #expect(chunks.flatMap { $0 } == (0..<45).map { "i\($0)" })
    }

    @Test func aPreviewTheServerCannotGiveIsAnErrorAndChangesNothing() async throws {
        let rig = try Rig(items: [ShellFixtures.item("a")])
        rig.server.offline = true
        await #expect(throws: MarfaError.self) { try await rig.backend.deletePreview(of: ["a"]) { _ in } }
        #expect(rig.server.previewed == [["a"]])
        #expect(rig.fake.writes.isEmpty)
        #expect(try await rig.fake.copy.items.get("a")?.state == .active)
    }
}

/// A delete of more items than one preview names, made of groups the server previews and trashes one at a time.
@MainActor
struct GroupedDeleteTests {
    private let ids = (0..<25).map { "i\($0)" }

    private func deleted(_ rig: Rig, change: () -> Void = {}) async throws -> BatchResult {
        let preview = try await rig.backend.deletePreview(of: ids) { _ in }
        change()
        return await rig.backend.delete(preview) { _ in }
    }

    @Test func aChildNamedInALaterGroupGoesWithItsParentAndNothingFails() async throws {
        let rig = try Rig()
        rig.server.children = ["i0": ["i24"]]
        let result = try await deleted(rig)
        #expect(result.failures == [])
        #expect(rig.server.inBin == Set(ids))
    }

    @Test func aParentNamedInALaterGroupGoesAfterItsChildAndNothingFails() async throws {
        let rig = try Rig()
        rig.server.children = ["i24": ["i0"]]
        let result = try await deleted(rig)
        #expect(result.failures == [])
        #expect(rig.server.inBin == Set(ids))
    }

    @Test func anItemThatNowTakesMoreThanWasShownStaysAndTheOthersGo() async throws {
        let rig = try Rig()
        let result = try await deleted(rig) { rig.server.children = ["i22": ["new"]] }
        #expect(result.failures.map(\.id) == ["i22"])
        #expect(rig.server.inBin == Set(ids).subtracting(["i22"]))
    }

    @Test func aPreviewNamingAnItemDeletedElsewhereLeavesItOutAndSaysWhy() async throws {
        let rig = try Rig()
        rig.server.gone = ["i3"]
        let preview = try await rig.backend.deletePreview(of: ids) { _ in }
        #expect(preview.named == ids.filter { $0 != "i3" })
        #expect(preview.refused.map(\.id) == ["i3"])
        #expect(preview.refused.first?.reason.isEmpty == false)

        #expect(await rig.backend.delete(preview) { _ in }.failures == [])
        #expect(rig.server.inBin == Set(ids).subtracting(["i3"]))
    }

    @Test func aPreviewFailureThatIsNotAboutAnItemIsThrown() async throws {
        let rig = try Rig()
        rig.server.previewFailure = MarfaError.server(
            status: 500, code: "internal_error", message: "The server failed.", details: nil, server: nil)
        await #expect(throws: MarfaError.self) { try await rig.backend.deletePreview(of: ids) { _ in } }
        #expect(rig.server.previewed.count == 1)
    }

    @Test func anItemDeletedElsewhereIsNamedAndTheOthersInItsGroupStillGo() async throws {
        let rig = try Rig()
        let result = try await deleted(rig) { rig.server.gone = ["i3"] }
        #expect(result.failures.map(\.id) == ["i3"])
        #expect(rig.server.inBin == Set(ids).subtracting(["i3"]))
    }
}

/// A delete of many items, which says how far it has got and stops when asked.
@MainActor
struct LongDeleteTests {
    private let ids = (0..<45).map { "i\($0)" }

    @Test func readingWhatGoesSaysHowManyItemsAreReadAfterEachRequest() async throws {
        let rig = try Rig()
        var told: [Int] = []
        _ = try await rig.backend.deletePreview(of: ids + ["i0"]) { told.append($0) }
        #expect(told == [20, 40, 45])
    }

    @Test func readingStopsWhenItsTaskIsCancelled() async throws {
        let rig = try Rig()
        let task = Task { @MainActor in
            try await rig.backend.deletePreview(of: ids) { _ in withUnsafeCurrentTask { $0?.cancel() } }
        }
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(rig.server.previewed.count == 1)
    }

    @Test func deletingSaysHowManyItemsAreDoneAfterEachRequest() async throws {
        let rig = try Rig()
        let preview = try await rig.backend.deletePreview(of: ids) { _ in }
        var told: [Int] = []
        #expect(await rig.backend.delete(preview) { told.append($0) }.isComplete)
        #expect(told == [20, 40, 45])
    }

    @Test func aCancelledDeleteStopsBetweenRequestsAndNamesWhatItDidNotReach() async throws {
        let rig = try Rig()
        let preview = try await rig.backend.deletePreview(of: ids) { _ in }
        let task = Task { @MainActor in
            await rig.backend.delete(preview) { _ in withUnsafeCurrentTask { $0?.cancel() } }
        }
        let result = await task.value
        #expect(result.failures.map(\.id) == Array(ids[20...]))
        #expect(rig.server.inBin == Set(ids[..<20]))
    }
}

/// A delete the package refuses while a write to one of its items still waits to be sent.
@MainActor
struct WaitingWriteDeleteTests {
    private func deleted(_ rig: Rig, _ ids: [String]) async throws -> BatchResult {
        let preview = try await rig.backend.deletePreview(of: ids) { _ in }
        return await rig.backend.delete(preview) { _ in }
    }

    @Test func theWaitingWritesAreSentAndTheDeleteGoesAsShown() async throws {
        let rig = try Rig()
        rig.server.children = ["a": ["c"]]
        rig.server.waiting = ["c"]
        let result = try await deleted(rig, ["a", "b"])
        #expect(result.failures == [])
        #expect(rig.keeper.sends == 1)
        #expect(rig.server.inBin == ["a", "b", "c"])
        let sentAfter = try #require(rig.server.sentAfterPreviews.first)
        #expect(rig.server.previewed.count > sentAfter, "The group is previewed again after the send.")
    }

    @Test func anItemThatTakesMoreOnceTheWritesAreSentStaysAndTheOthersGo() async throws {
        let rig = try Rig()
        rig.server.waiting = ["a"]
        rig.server.onSend = { rig.server.children = ["a": ["late"]] }
        let result = try await deleted(rig, ["a", "b"])
        #expect(result.failures.map(\.id) == ["a"])
        #expect(rig.server.inBin == ["b"])
    }

    @Test func anItemWhoseWriteStillWaitsStaysAndTheOthersGo() async throws {
        let rig = try Rig()
        rig.server.waiting = ["a"]
        rig.server.sendClears = false
        let result = try await deleted(rig, ["a", "b"])
        #expect(result.failures.map(\.id) == ["a"])
        #expect(rig.server.inBin == ["b"])
        #expect(rig.keeper.sends == 1)
    }
}

@MainActor
struct BinTests {
    private func page(_ ids: [String], version: Int64 = 7, next: String? = nil) -> BinPage {
        BinPage(items: ids.map { ShellFixtures.item($0, state: .trashed, version: version) }, nextCursor: next)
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

    @Test func anItemTheCopyHoldsIsDeletedForGoodAtTheVersionShown() async throws {
        let rig = try Rig()
        rig.server.heldInBin = ["a": 3]
        let plan = await rig.backend.purgePlan(of: ["a"])
        #expect(plan.items == [.init(id: "a", version: 3)])
        #expect(plan.refused.isEmpty)
        #expect(rig.server.binReads.isEmpty)

        #expect(await rig.backend.purge(plan).isComplete)
        #expect(rig.server.purged == [.init(id: "a", version: 3)])
    }

    @Test func anItemTheCopyDoesNotHoldIsShownAtTheVersionInTheServersBin() async throws {
        let rig = try Rig()
        rig.server.notHeld = ["far"]
        rig.server.pages = [nil: page(["x"], next: "c1"), "c1": page(["far"], version: 12, next: "c2")]
        let plan = await rig.backend.purgePlan(of: ["far"])
        #expect(plan.items == [.init(id: "far", version: 12)])
        #expect(rig.server.binReads == [nil, "c1"])

        #expect(await rig.backend.purge(plan).isComplete)
        #expect(rig.server.purged == [.init(id: "far", version: 12)])
    }

    @Test func anItemThatChangedAfterItWasShownIsNotDeletedForGoodAndSaysSo() async throws {
        let rig = try Rig()
        rig.server.notHeld = ["far"]
        rig.server.pages = [nil: page(["far"], version: 12)]
        let plan = await rig.backend.purgePlan(of: ["far"])

        rig.server.pages = [nil: page(["far"], version: 13)]
        rig.server.binVersions = ["far": 13]
        let result = await rig.backend.purge(plan)
        #expect(result.failures.map(\.id) == ["far"])
        #expect(result.failures.first?.reason.contains("changed") == true)
        #expect(rig.server.purged.isEmpty)
    }

    @Test func anItemThatIsNotInTheBinIsSetApartBeforeTheQuestion() async throws {
        let rig = try Rig()
        rig.server.notHeld = ["gone"]
        rig.server.pages = [nil: page(["x"])]
        let plan = await rig.backend.purgePlan(of: ["gone"])
        #expect(plan.items.isEmpty)
        #expect(plan.refused.map(\.id) == ["gone"])
        #expect(rig.server.purged.isEmpty)
    }
}

@MainActor
struct SearchTests {
    @Test func aHitCarriesItsRowAndItsExcerptWithATypedTagAsText() async throws {
        let rig = try Rig(items: [
            ShellFixtures.item("a", title: "Weekly", body: "The plan for <next> week"),
            ShellFixtures.item("b", title: "Other"),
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

/// Each write the browser window makes is sent through the keeper, with no editor open, no sign-out and no Sync
/// Now.
@MainActor
struct ShellWriteSendingTests {
    /// Each action, and an item it can apply to.
    nonisolated static let actions: [(ItemAction, Item)] = [
        (.setTier(.feed), ShellFixtures.item("a")),
        (.archive, ShellFixtures.item("a")),
        (.unarchive, ShellFixtures.item("a", state: .archived)),
        (.moveToBin, ShellFixtures.item("a")),
        (.restore, ShellFixtures.item("a", state: .trashed)),
        (.addTag("later"), ShellFixtures.item("a")),
        (.removeTag("later"), ShellFixtures.item("a", tags: ["later"])),
    ]

    @Test(arguments: actions)
    func eachActionIsSentThroughTheKeeper(action: ItemAction, item: Item) async throws {
        let rig = try Rig(items: [item])
        #expect(await rig.backend.apply(action, to: ["a"]).isComplete)
        #expect(rig.fake.writes.count == 1)
        #expect(await eventually { rig.keeper.sends == 1 })
    }

    @Test func anActionOnSeveralItemsIsSentOnce() async throws {
        let rig = try Rig(items: [ShellFixtures.item("a"), ShellFixtures.item("b"), ShellFixtures.item("c")])
        #expect(await rig.backend.apply(.archive, to: ["a", "b", "c"]).isComplete)
        #expect(await eventually { rig.keeper.sends == 1 })
        try await Task.sleep(for: .milliseconds(100))
        #expect(rig.keeper.sends == 1)
    }

    @Test func anActionThatChangedNothingSendsNothing() async throws {
        let rig = try Rig()
        #expect(await rig.backend.apply(.archive, to: ["missing"]).failures.map(\.id) == ["missing"])
        try await Task.sleep(for: .milliseconds(100))
        #expect(rig.keeper.sends == 0)
    }

    @Test func aNewItemIsSentThroughTheKeeper() async throws {
        let rig = try Rig()
        _ = try await rig.backend.createItem(type: "core.note", tier: .feed)
        #expect(await eventually { rig.keeper.sends == 1 })
    }

    /// Writes made while a send runs start one more send once it ends, not one each, and that send carries the last
    /// of them.
    @Test func writesWhileASendRunsAreSentOnceMore() async throws {
        let rig = try Rig()
        let gate = Gate()
        rig.keeper.hold(until: gate)
        let seen = SeenWrites()
        rig.keeper.whenSending { [fake = rig.fake] in seen.counts.append(fake.writes.count) }

        for _ in 0..<5 { _ = try await rig.backend.createItem(type: "core.note", tier: .feed) }
        #expect(await eventually { rig.keeper.sends == 1 })
        try await Task.sleep(for: .milliseconds(100))
        #expect(rig.keeper.sends == 1)

        gate.open()
        #expect(await eventually { rig.keeper.sends == 2 })
        try await Task.sleep(for: .milliseconds(100))
        #expect(rig.keeper.sends == 2)
        #expect(rig.keeper.mostRunning == 1)
        #expect(seen.counts.last == 5)
    }

    /// A send still running holds neither the adapter nor anything that would fail once the adapter is gone.
    @Test func aRunningSendDoesNotKeepTheAdapter() async throws {
        var rig: Rig? = try Rig()
        let keeper = try #require(rig?.keeper)
        let gate = Gate()
        keeper.hold(until: gate)
        _ = try await rig?.backend.createItem(type: "core.note", tier: .feed)
        #expect(await eventually { keeper.sends == 1 })
        _ = try await rig?.backend.createItem(type: "core.note", tier: .feed)

        weak let backend = rig?.backend
        rig = nil
        #expect(backend == nil)

        gate.open()
        try await Task.sleep(for: .milliseconds(100))
        #expect(keeper.sends == 1)
    }

    /// A delete that the package refuses for a waiting write sends at once, even while another send runs.
    @Test func aDeleteSendsWhileAnotherSendRuns() async throws {
        let rig = try Rig(items: [ShellFixtures.item("a")])
        let gate = Gate()
        rig.keeper.hold(until: gate)
        _ = try await rig.backend.createItem(type: "core.note", tier: .feed)
        #expect(await eventually { rig.keeper.sends == 1 })
        rig.server.waiting = ["a"]

        let preview = try await rig.backend.deletePreview(of: ["a"]) { _ in }
        let deleting = Task { await rig.backend.delete(preview) { _ in } }
        #expect(await eventually { rig.keeper.sends == 2 })
        gate.open()
        #expect(await deleting.value.isComplete)
    }

    /// A write the copy refused asks for no send.
    ///
    /// The fake copy cannot add a file, so the send of a file that is added is shown by the live tests.
    @Test func aFileTheCopyRefusedSendsNothing() async throws {
        let rig = try Rig()
        let file = FileManager.default.temporaryDirectory.appending(path: "shell-\(UUID().uuidString).txt")
        try Data("hello".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        await #expect(throws: (any Error).self) { try await rig.backend.addFile(file) }
        try await Task.sleep(for: .milliseconds(100))
        #expect(rig.keeper.sends == 0)
    }

    @Test func aDeleteWithNoWaitingWriteSendsNothing() async throws {
        let rig = try Rig()
        let preview = try await rig.backend.deletePreview(of: ["a", "b"]) { _ in }
        #expect(await rig.backend.delete(preview) { _ in }.isComplete)
        #expect(rig.keeper.sends == 0)
    }
}

/// The number of writes the copy held each time a send began.
@MainActor
final class SeenWrites {
    var counts: [Int] = []
}
