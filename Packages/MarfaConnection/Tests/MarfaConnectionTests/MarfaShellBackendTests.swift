import BrowserCore
import Foundation
import Marfa
import MarfaTesting
import Synchronization
import TestSupport
import Testing

@testable import MarfaConnection

/// The server-only calls, scripted, with a record of what the adapter asked.
@MainActor
final class ScriptedServer: ServerItems {
    var refusedPurges: Set<String> = []
    /// The version the server holds each item in the bin at, for an item a test puts there.
    ///
    /// An item a trash moved is at 1.
    var binVersions: [String: Int64] = [:]
    var binFails = false
    /// What the server counts, by type, and what it was asked to count.
    var typeGroups: [ItemStatsGroup] = []
    var statsFail = false
    private(set) var statsAsked: [ItemStatsFilters] = []
    /// How many days the Bin keeps an item, or `nil` for a setting that cannot be read.
    var retention: Int?

    func trashRetentionDays() async throws -> Int {
        guard let retention else { throw MarfaError.noConnection(message: "The server cannot be reached.") }
        return retention
    }

    /// The date the server gives each item of the Bin, or what it refuses with.
    var deletionDates: Result<[String: Date], MarfaError> = .success([:])

    func deletionDates(of ids: [String]) async throws -> [String: Date] {
        try deletionDates.get().filter { ids.contains($0.key) }
    }

    /// The core's own words for a refusal while the copy fills, which the person must never read.
    static let coreWords =
        "the working copy is not whole: wait for the hydration under way to complete, or hydrate again"

    private(set) var binAsked: [[String]] = []
    private(set) var purged: [Purge] = []
    private(set) var previewed: [[String]] = []

    struct Purge: Equatable {
        var id: String
        var version: Int64?
    }

    /// What the server answers for each file's bytes, by file name, and what it was asked.
    var fileMatches: [String: FileMatch] = [:]
    private(set) var filesAsked: [[URL]] = []

    func itemsHoldingBytes(of files: [URL]) async throws -> [FileMatch] {
        filesAsked.append(files)
        if offline { throw MarfaError.noConnection(message: "The server cannot be reached.") }
        return files.map { fileMatches[$0.lastPathComponent] ?? .held(hash: "sha256:0", items: [], more: false) }
    }

    func typeStats(_ filters: ItemStatsFilters) async throws -> [ItemStatsGroup] {
        statsAsked.append(filters)
        if statsFail { throw MarfaError.noConnection(message: "The server cannot be reached.") }
        return typeGroups
    }

    func purge(_ id: String, version: Int64?) async throws {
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

    /// Items whose trash is refused while the copy fills, until a wait for the copy ends in its being whole.
    var fillingFor: Set<String> = []
    /// Whether a wait for the copy ends with it whole.
    ///
    /// A copy that never fills, offline or with the server gone, does not.
    var fillEnds = true
    /// How many times the copy fills again just as a wait for it ends.
    var fillsAgain = 0
    /// The limit each wait for the copy was given.
    private(set) var waitedFor: [Duration] = []
    /// Called as a wait for the copy begins.
    var onWait: (() -> Void)?

    /// What a wait for the copy throws, such as the copy closing meanwhile, where set.
    var waitFailure: MarfaError?

    func untilWhole(within limit: Duration) async throws -> Bool {
        waitedFor.append(limit)
        onWait?()
        if let waitFailure { throw waitFailure }
        guard fillEnds else { return false }
        if fillsAgain > 0 {
            fillsAgain -= 1
        } else {
            fillingFor = []
        }
        return true
    }

    private(set) var inBin: Set<String> = []
    private(set) var trashed: [[String]] = []
    /// How many previews the server had answered each time the keeper sent the queue.
    private(set) var sentAfterPreviews: [Int] = []

    func previewTrash(ids: [String]) async throws -> DeletePlan {
        previewed.append(ids)
        onPreview?()
        if offline { throw MarfaError.noConnection(message: "The server cannot be reached.") }
        if let previewFailure { throw previewFailure }
        return try plan(for: ids)
    }

    /// Called when a trash is refused because the plan changed.
    var onTrashRefused: (() -> Void)?
    /// Called on every preview, before it answers.
    var onPreview: (() -> Void)?

    /// Puts items in the bin as another group or device did, which the copy does not show.
    func binElsewhere(_ ids: [String]) { inBin.formUnion(ids) }

    func trash(_ plan: DeletePlan) async throws {
        let all = plan.named + plan.takes.map(\.id)
        if all.contains(where: fillingFor.contains) {
            throw MarfaError.hydrationIncomplete(message: Self.coreWords)
        }
        let held = all.filter(waiting.contains)
        if !held.isEmpty {
            let writes = held.map { JSONValue.object(["id": .string("write-\($0)"), "item": .string($0)]) }
            throw MarfaError.validation(
                code: "writes_waiting", message: "A write waits.", details: .object(["writes": .array(writes)]),
                server: nil)
        }
        guard try self.plan(for: plan.named) == plan else {
            onTrashRefused?()
            throw MarfaError.trashPlanChanged(message: "The plan changed.", server: nil)
        }
        inBin.formUnion(all)
        trashed.append(plan.named)
    }

    func binVersions(of ids: [String]) async throws -> [String: Int64] {
        binAsked.append(ids)
        if binFails { throw MarfaError.noConnection(message: "The server cannot be reached.") }
        return Dictionary(
            uniqueKeysWithValues: ids.compactMap { id in
                (binVersions[id] ?? (inBin.contains(id) ? 1 : nil)).map { (id, $0) }
            })
    }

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
                DeletePlan.Entry(id: id, takes: descendants(of: id).map { .init(id: $0, type: "core.note") })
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
        state: ItemState = .active, tier: Tier? = .library, version: Int64 = 1, tags: [String] = [],
        extra: JSONObject = [:]
    ) -> Item {
        var properties: JSONObject = extra
        if let title { properties["title"] = .string(title) }
        if let body { properties["body"] = .string(body) }
        return Item(
            id: id, type: type, properties: properties, state: state, tier: tier, version: version, schemaVersion: 1,
            source: "marfa", sourceId: nil, occurredAt: "2026-01-02T03:04:05Z", createdAt: "2026-01-02T03:04:05Z",
            updatedAt: "2026-01-03T03:04:05Z", tags: tags, title: title, body: body)
    }
}

/// The adapter over a fake copy, a scripted server and a keeper that records each write and send.
@MainActor
struct Rig {
    let fake: FakeCopy
    let server = ScriptedServer()
    let reads = ScriptedReads()
    let keeper: RecordingKeeper
    let backend: MarfaShellBackend

    init(items: [Item] = [], edges: [Edge] = [], views: [SavedView] = []) throws {
        fake = WorkingCopy.fake(
            items: items, edges: edges, itemTypes: [ShellFixtures.note, ShellFixtures.image], views: views)
        keeper = RecordingKeeper(copy: fake.copy)
        let data = MarfaData(copy: fake.copy, keeper: keeper)
        backend = MarfaShellBackend(
            instanceID: "instance-a", address: try #require(URL(string: "https://marfa.example")), data: data,
            server: server, reads: reads)
        reads.copy = fake.copy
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
        #expect(try await rig.backend.views().views == [NamedItem(id: "v1", title: "Reading")])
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
        #expect(try await rig.backend.tags() == [TagUse(name: "later", count: 2), TagUse(name: "plan", count: 1)])
    }

    /// The counts carry the copy's completeness, so a copy still filling or gone stale says so with its counts.
    @Test func aTagReadingCarriesTheCopysCompleteness() {
        let whole = TagReading(rows: Rows([TagCount(tag: "plan", count: 1)]))
        let filling = TagReading(rows: Rows([TagCount(tag: "plan", count: 1)], completeness: .partial))
        let stale = TagReading(rows: Rows([TagCount(tag: "plan", count: 1)], completeness: .stale))
        #expect(whole == TagReading(tags: [TagUse(name: "plan", count: 1)], completeness: .complete))
        #expect(filling.completeness == .partial)
        #expect(stale.completeness == .stale)
        #expect(filling.tags == whole.tags)
    }
}

@MainActor
struct SavedViewQueryTests {
    private func query(_ query: ViewQuery, sort: [ViewSort] = []) async throws -> ItemQuery {
        let view = SavedView(id: "v1", version: 1, settings: ViewSettings(title: "View", query: query, sort: sort))
        return try #require(await Rig(views: [view]).backend.query(forView: "v1")).query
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

    @Test func aViewSortedByAPropertyKeepsThatPropertyAndDirection() async throws {
        let sorted = try await query(ViewQuery(), sort: [ViewSort(by: "properties.due", direction: .ascending)])
        #expect(sorted.sort == Sort(field: .property(name: "due"), direction: .ascending))
    }

    @Test func aViewKeyThisAppCannotApplyListsInTheDefaultOrderAndSaysSo() async throws {
        let view = SavedView(
            id: "v1", version: 1,
            settings: ViewSettings(
                title: "View", query: ViewQuery(), sort: [ViewSort(by: "rank", direction: .ascending)]))
        let backend = try Rig(views: [view]).backend
        let read = try #require(await backend.query(forView: "v1"))
        #expect(read.query.sort == nil)
        #expect(read.orderApplied == false)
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
        #expect(await rig.backend.apply(.setTier(.library), to: ["a"]).failures.isEmpty)
        #expect(try await rig.fake.copy.items.get("a")?.tier == .library)

        #expect(await rig.backend.apply(.archive, to: ["a", "b"]).failures.isEmpty)
        #expect(try await rig.fake.copy.items.get("b")?.state == .archived)
        #expect(await rig.backend.apply(.unarchive, to: ["b"]).failures.isEmpty)
        #expect(try await rig.fake.copy.items.get("b")?.state == .active)

        #expect(await rig.backend.apply(.addTag("later"), to: ["b"]).failures.isEmpty)
        #expect(try await rig.fake.copy.items.get("b")?.tags == ["later"])
        #expect(await rig.backend.apply(.removeTag("later"), to: ["b"]).failures.isEmpty)
        #expect(try await rig.fake.copy.items.get("b")?.tags == [])
        #expect(rig.fake.writes.count == 6)
    }

    @Test func aDeleteGoesToTheBinThroughTheQueueAndComesBack() async throws {
        let rig = try Rig(items: [ShellFixtures.item("a")])
        #expect(await rig.backend.apply(.moveToBin, to: ["a"]).failures.isEmpty)
        let bin = try await rig.fake.copy.items.list(ListFilters(states: [.trashed]))
        #expect(bin.rows.map(\.id) == ["a"])
        #expect(await rig.backend.apply(.restore, to: ["a"]).failures.isEmpty)
        #expect(try await rig.fake.copy.items.get("a")?.state == .active)
        #expect(rig.server.purged.isEmpty)
    }

    @Test func aFailureOnOneItemIsNamedAndTheOthersStillChange() async throws {
        let rig = try Rig(items: [ShellFixtures.item("a"), ShellFixtures.item("c")])
        let result = await rig.backend.apply(.archive, to: ["a", "missing", "c"])
        #expect(result.failures == [.init(id: "missing", reason: Words.deleteGone.string)])
        #expect(try await rig.fake.copy.items.get("c")?.state == .archived)
    }

    /// A selection can hold items another device, or the person, already put where the action takes them.
    @Test(arguments: [
        (ItemAction.archive, ItemState.archived), (.unarchive, .active), (.moveToBin, .trashed),
    ])
    func anItemAlreadyWhereAnActionTakesItNeedsNoWrite(action: ItemAction, state: ItemState) async throws {
        let rig = try Rig(items: [ShellFixtures.item("a", state: state)])
        let result = await rig.backend.apply(action, to: ["a"])
        #expect(result == BatchResult(unchanged: ["a"]))
        #expect(rig.fake.writes.isEmpty)
    }

    /// A tier move is a write of a new version, so an item already in the tier is left out of it.
    @Test(arguments: [Tier.library, .feed])
    func anItemAlreadyInTheTierNeedsNoWrite(tier: Tier) async throws {
        let other: Tier = tier == .library ? .feed : .library
        let rig = try Rig(items: [
            ShellFixtures.item("a", tier: tier), ShellFixtures.item("b", tier: other),
            ShellFixtures.item("c", tier: tier),
        ])
        let result = await rig.backend.apply(.setTier(tier), to: ["a", "b", "c"])
        #expect(result == BatchResult(unchanged: ["a", "c"]))
        #expect(rig.fake.writes.count == 1, "Only the item in the other tier is written.")
        #expect(try await rig.fake.copy.items.get("a")?.version == 1)
        #expect(try await rig.fake.copy.items.get("b")?.tier == tier)
    }

    @Test(arguments: [
        (ItemAction.archive, ItemState.archived, ItemState.active),
        (.unarchive, .active, .archived),
        (.moveToBin, .trashed, .active),
    ])
    func aMixedSelectionNamesTheItemsAlreadyThereAndWritesOnlyForTheOthers(
        action: ItemAction, there: ItemState, elsewhere: ItemState
    ) async throws {
        let rig = try Rig(items: [
            ShellFixtures.item("a", state: elsewhere), ShellFixtures.item("b", state: there),
            ShellFixtures.item("c", state: elsewhere), ShellFixtures.item("d", state: there),
        ])
        let result = await rig.backend.apply(action, to: ["a", "b", "c", "d"])
        #expect(result == BatchResult(unchanged: ["b", "d"]))
        #expect(rig.fake.writes.count == 2)
    }

    @Test func aRealFailureAmongMovedAndAlreadyThereItemsIsTheOnlyFailure() async throws {
        let rig = try Rig(items: [
            ShellFixtures.item("a"), ShellFixtures.item("b", state: .archived), ShellFixtures.item("d"),
        ])
        let result = await rig.backend.apply(.archive, to: ["a", "b", "missing", "d"])
        #expect(result.failures == [.init(id: "missing", reason: Words.deleteGone.string)])
        #expect(result.unchanged == ["b"])
        #expect(rig.fake.writes.count == 2)
    }

    @Test(arguments: [ItemAction.archive, .addTag("later"), .removeTag("later"), .setTier(.feed)])
    func anItemInTheBinIsNotChangedAndSaysSo(action: ItemAction) async throws {
        let rig = try Rig(items: [ShellFixtures.item("a", state: .trashed)])
        let result = await rig.backend.apply(action, to: ["a"])
        #expect(result.failures == [.init(id: "a", reason: Words.saveInBin.string)])
        #expect(rig.fake.writes.isEmpty)
    }

    @Test func aNewItemIsMadeInTheTierAsked() async throws {
        let rig = try Rig()
        let id = try await rig.backend.make(NewItemDraft(type: "core.note", title: "Fern", tier: .library)).id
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
        var told: [DeleteStep] = []
        #expect(await rig.backend.delete(preview) { told.append($0) }.failures.isEmpty)
        #expect(told == [.dealtWith(20), .dealtWith(40), .dealtWith(45)])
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

/// A delete that is cancelled inside a group, between the requests that group makes.
@MainActor
struct CancelWithinGroupTests {
    @Test func aCancelAfterTheWaitingWritesAreSentMakesNoMoreRequestsForTheGroup() async throws {
        let rig = try Rig()
        rig.server.waiting = ["a"]
        let preview = try await rig.backend.deletePreview(of: ["a", "b"]) { _ in }
        let previewed = rig.server.previewed.count
        let task = Task { @MainActor in
            rig.server.onSend = { withUnsafeCurrentTask { $0?.cancel() } }
            return await rig.backend.delete(preview) { _ in }
        }
        let result = await task.value
        #expect(rig.keeper.sends == 1)
        #expect(rig.server.previewed.count == previewed, "No preview follows the Cancel.")
        #expect(rig.server.trashed.isEmpty)
        #expect(result.failures.map(\.id) == ["a", "b"])
    }

    @Test func aCancelDuringAFreshPreviewSendsNoTrash() async throws {
        let rig = try Rig()
        let preview = try await rig.backend.deletePreview(of: ["a", "b"]) { _ in }
        // The first trash is refused, so the group is previewed again, and Cancel comes while that preview runs.
        rig.server.children = ["a": ["late"]]
        let task = Task { @MainActor in
            rig.server.onTrashRefused = {
                rig.server.children = [:]
                rig.server.onPreview = { withUnsafeCurrentTask { $0?.cancel() } }
            }
            return await rig.backend.delete(preview) { _ in }
        }
        let result = await task.value
        #expect(rig.server.trashed.isEmpty)
        #expect(Set(result.failures.map(\.id)) == ["a", "b"])
    }

    @Test func aCancelAfterAPlanChangedMakesNoMoreRequestsForTheGroup() async throws {
        let rig = try Rig()
        let preview = try await rig.backend.deletePreview(of: ["a", "b"]) { _ in }
        // The server's plan moves on, so the first trash is refused and the group would be previewed again.
        rig.server.children = ["a": ["late"]]
        let previewed = rig.server.previewed.count
        let task = Task { @MainActor in
            rig.server.onTrashRefused = { withUnsafeCurrentTask { $0?.cancel() } }
            return await rig.backend.delete(preview) { _ in }
        }
        let result = await task.value
        #expect(rig.server.previewed.count == previewed)
        #expect(rig.server.trashed.isEmpty)
        #expect(Set(result.failures.map(\.id)) == ["a", "b"])
    }
}

/// An item that is already in the Bin where a delete would put it.
@MainActor
struct AlreadyBinnedTests {
    @Test func anItemTheServerAlreadyHoldsInTheBinIsNotReportedAsGoneWhileTheCopyLags() async throws {
        let rig = try Rig()
        let preview = try await rig.backend.deletePreview(of: ["a", "b"]) { _ in }
        // Another group, or another device, binned "b"; the copy does not show it yet.
        rig.server.binElsewhere(["b"])
        let result = await rig.backend.delete(preview) { _ in }
        #expect(result.failures == [])
        #expect(rig.server.inBin == ["a", "b"])
    }

    @Test func anItemBinnedElsewhereSinceThePreviewIsNamedAsAlreadyThereNotAsMoved() async throws {
        let rig = try Rig()
        let preview = try await rig.backend.deletePreview(of: ["a", "b", "c"]) { _ in }
        rig.server.binElsewhere(["b"])
        let result = await rig.backend.delete(preview) { _ in }
        #expect(result == BatchResult(unchanged: ["b"]))
        #expect(rig.server.trashed == [["a", "c"]])
    }

    @Test func aBinThatCannotBeReadIsNotReportedAsAGoneItem() async throws {
        let rig = try Rig()
        rig.server.binElsewhere(["b"])
        rig.server.binFails = true
        let sorted = await rig.backend.stillHere(["b"], binIsDone: true)
        #expect(sorted.here == [])
        #expect(sorted.failures.map(\.id) == ["b"])
        #expect(sorted.failures.first?.reason != Words.deleteGone.string)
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

/// A delete asked for while the copy fills, which the core refuses until it is whole.
@MainActor
struct DeleteWhileFillingTests {
    private func deleted(_ rig: Rig, _ ids: [String]) async throws -> BatchResult {
        let preview = try await rig.backend.deletePreview(of: ids) { _ in }
        return await rig.backend.delete(preview) { _ in }
    }

    @Test func aDeleteWaitsForTheFillAndThenGoes() async throws {
        let rig = try Rig()
        rig.server.fillingFor = ["a", "b"]
        let result = try await deleted(rig, ["a", "b"])
        #expect(result.failures == [])
        #expect(rig.server.inBin == ["a", "b"])
        #expect(rig.server.waitedFor.count == 1)
    }

    @Test func aFillThatStartsAgainDuringTheWaitIsWaitedForAgain() async throws {
        let rig = try Rig()
        rig.server.fillingFor = ["a"]
        rig.server.fillsAgain = 2
        let result = try await deleted(rig, ["a"])
        #expect(result.failures == [])
        #expect(rig.server.inBin == ["a"])
        #expect(rig.server.waitedFor.count == 3)
    }

    @Test func aFillThatKeepsStartingAgainEndsInWordsNotAnEndlessWait() async throws {
        let rig = try Rig()
        rig.server.fillingFor = ["a"]
        rig.server.fillsAgain = .max
        let result = try await deleted(rig, ["a"])
        #expect(result.failures.map(\.id) == ["a"])
        #expect(result.failures.first?.reason == ErrorWords.copyUpdating)
        #expect(rig.server.inBin.isEmpty)
    }

    @Test func aFillThatNeverEndsSaysMarfaIsUpdatingForEachItemItHeld() async throws {
        let rig = try Rig()
        rig.server.fillingFor = ["a", "b"]
        rig.server.fillEnds = false
        let result = try await deleted(rig, ["a", "b"])
        #expect(Set(result.failures.map(\.id)) == ["a", "b"])
        for failure in result.failures {
            #expect(failure.reason == ErrorWords.copyUpdating)
            #expect(!failure.reason.contains("hydrat"))
        }
    }

    @Test func theItemsOfOneGroupGoWhileTheOnesOfTheGroupTheFillHoldsFail() async throws {
        let rig = try Rig()
        let ids = (0..<25).map { "n\($0)" }
        rig.server.fillingFor = Set(ids[20...])
        rig.server.fillEnds = false
        let result = try await deleted(rig, ids)
        #expect(Set(result.failures.map(\.id)) == Set(ids[20...]))
        #expect(rig.server.inBin == Set(ids[..<20]))
        #expect(result.failures.allSatisfy { $0.reason == ErrorWords.copyUpdating })
    }

    @Test func theWaitHasOneBoundForTheWholeDeleteNotOneForEachGroup() async throws {
        let rig = try Rig()
        let ids = (0..<45).map { "n\($0)" }
        rig.server.fillingFor = Set(ids)
        rig.server.fillEnds = false
        rig.backend.fillPatience = .seconds(30)
        let result = try await deleted(rig, ids)
        #expect(result.failures.count == 45)
        let limits = rig.server.waitedFor
        #expect(limits.count == 3)
        #expect(limits.allSatisfy { $0 <= .seconds(30) })
        #expect(limits[2] <= limits[0])
    }

    @Test func aWaitForTheCopyIsToldAsItBeginsAndAsItEnds() async throws {
        let rig = try Rig()
        rig.server.fillingFor = ["a"]
        let preview = try await rig.backend.deletePreview(of: ["a"]) { _ in }
        var told: [DeleteStep] = []
        let result = await rig.backend.delete(preview) { told.append($0) }
        #expect(result.failures == [])
        #expect(told == [.waitingForCopy, .copyReady, .dealtWith(1)])
    }

    @Test func aCopyClosedDuringTheWaitEndsItAtOnceWithTheClosedWords() async throws {
        let rig = try Rig()
        rig.server.fillingFor = ["a", "b"]
        rig.server.waitFailure = .closed(message: "the working copy is closed")
        let result = try await deleted(rig, ["a", "b"])
        #expect(Set(result.failures.map(\.id)) == ["a", "b"])
        #expect(result.failures.allSatisfy { $0.reason == ErrorWords.copyClosed })
        #expect(rig.server.waitedFor.count == 1)
        #expect(rig.server.inBin.isEmpty)
    }

    @Test func aCancelEndsTheWaitWithTheStoppedWords() async throws {
        let rig = try Rig()
        rig.server.fillingFor = ["a"]
        rig.server.fillEnds = false
        let preview = try await rig.backend.deletePreview(of: ["a"]) { _ in }
        let task = Task { @MainActor in
            rig.server.onWait = { withUnsafeCurrentTask { $0?.cancel() } }
            return await rig.backend.delete(preview) { _ in }
        }
        let result = await task.value
        #expect(rig.server.waitedFor.count == 1)
        #expect(result.failures.map(\.id) == ["a"])
        #expect(result.failures.first?.reason == Words.deleteStopped.string)
    }

    @Test func aLookThatIsCancelledWhileQueuedEndsTheWaitWithTheStoppedWordsNotTheCores() async throws {
        let rig = try Rig()
        rig.server.fillingFor = ["a", "b"]
        rig.server.waitFailure = .canceled(message: "the call was canceled")
        let preview = try await rig.backend.deletePreview(of: ["a", "b"]) { _ in }
        let task = Task { @MainActor in
            rig.server.onWait = { withUnsafeCurrentTask { $0?.cancel() } }
            return await rig.backend.delete(preview) { _ in }
        }
        let result = await task.value
        #expect(Set(result.failures.map(\.id)) == ["a", "b"])
        #expect(result.failures.allSatisfy { $0.reason == Words.deleteStopped.string })
        #expect(rig.server.inBin.isEmpty)
    }
}

/// A wait for the copy to be whole.
struct WaitForWholeTests {
    @Test func itEndsAsSoonAsTheCopyIsWhole() async {
        let looks = Mutex(0)
        let whole = try? await CopyServerItems.waiting(within: .seconds(30), looking: .milliseconds(5)) {
            looks.withLock {
                $0 += 1
                return $0 == 3 ? .whole : .filling
            }
        }
        #expect(whole == true)
        #expect(looks.withLock { $0 } == 3)
    }

    @Test(.timeLimit(.minutes(1)))
    func aCopyThatNeverFillsEndsTheWaitAtItsLimit() async {
        let start = ContinuousClock.now
        let whole = try? await CopyServerItems.waiting(within: .milliseconds(100), looking: .milliseconds(10)) {
            .filling
        }
        #expect(whole == false)
        expectWithinSpeedLimit(ContinuousClock.now - start, .seconds(5))
    }

    @Test func aWaitWithNoTimeLeftStillLooksOnce() async {
        let looks = Mutex(0)
        let whole = try? await CopyServerItems.waiting(within: .zero, looking: .milliseconds(5)) {
            looks.withLock { $0 += 1 }
            return .whole
        }
        #expect(whole == true)
        #expect(looks.withLock { $0 } == 1)
    }

    @Test func aCancelEndsTheWait() async throws {
        let task = Task {
            try await CopyServerItems.waiting(within: .seconds(60), looking: .milliseconds(5)) { .filling }
        }
        task.cancel()
        #expect(try await task.value == false)
    }

    @Test(.timeLimit(.minutes(1)))
    func aCopyThatIsNotFillingEndsTheWaitAtOnce() async throws {
        let looks = Mutex(0)
        let whole = try await CopyServerItems.waiting(within: .seconds(60), looking: .milliseconds(5)) {
            looks.withLock { $0 += 1 }
            return .idle
        }
        #expect(!whole)
        #expect(looks.withLock { $0 } == 1)
    }

    @Test(.timeLimit(.minutes(1)))
    func aCopyThatCannotSayHowItIsEndsTheWaitWithTheError() async {
        await #expect(throws: MarfaError.self) {
            try await CopyServerItems.waiting(within: .seconds(60), looking: .milliseconds(5)) {
                throw MarfaError.closed(message: "the working copy is closed")
            }
        }
    }

    @Test func aFillUnderWayOrYetToBeginIsWaitedForAndAnEndedCopyIsNot() {
        #expect(CopyServerItems.fill(of: .complete) == .whole)
        #expect(CopyServerItems.fill(of: .inProgress) == .filling)
        #expect(CopyServerItems.fill(of: .stale) == .filling)
        #expect(CopyServerItems.fill(of: .never) == .filling, "Just after sign-in the copy has not begun to fill.")
        #expect(CopyServerItems.fill(of: .expired) == .idle, "An ended copy is not refilled by itself.")
    }
}

/// The Marfa's own Bin, read a page at a time, which items reach while the list is on screen.
private final class ScriptedBin: Sendable {
    private let held: Mutex<[Item]>
    static let pageSize = 2

    init(_ items: [Item]) { held = Mutex(items) }

    /// An item moved to the Bin elsewhere, newest first, as the server lists it.
    func arrives(_ item: Item) { held.withLock { $0.insert(item, at: 0) } }

    func page(after cursor: String?) -> ItemPage {
        held.withLock { items in
            let start = cursor.flatMap(Int.init) ?? 0
            let end = min(start + Self.pageSize, items.count)
            return ItemPage(items: Array(items[start..<end]), next: end < items.count ? String(end) : nil)
        }
    }
}

@MainActor
struct BinTests {
    private func trashed(_ id: String, version: Int64 = 7) -> Item {
        ShellFixtures.item(id, state: .trashed, version: version)
    }

    /// The Bin's list over `bin`, as the window shows it, with what it has read so far.
    private func binList(_ rig: Rig, _ bin: ScriptedBin) -> PagedListing {
        PagedListing(
            copy: rig.fake.copy, query: ItemQuery(),
            details: RowDetails(copy: rig.fake.copy, sources: SourceNames(load: nil)), following: .bin,
            showing: MarfaData.binError
        ) { _, cursor in bin.page(after: cursor) }
    }

    /// What the window names when the person empties the Bin: each item the list shows, at the version it shows.
    private func shown(_ listing: PagedListing) -> [PurgePlan.Item] {
        (0..<listing.count).compactMap { index in
            guard let id = listing.id(at: index), let version = listing.version(at: index) else { return nil }
            return PurgePlan.Item(id: id, version: version)
        }
    }

    @Test func emptyingTheBinPurgesNoItemOutsideTheShownSet() async throws {
        let rig = try Rig()
        let bin = ScriptedBin([trashed("a"), trashed("b", version: 9), trashed("c")])
        rig.server.binVersions = ["a": 7, "b": 9, "c": 7, "late": 7]
        let listing = binList(rig, bin)
        #expect(await eventually { listing.count == 2 })
        #expect(listing.hasMore, "One page of two is read, and the Bin holds a third item.")

        let plan = PurgePlan(items: shown(listing))
        bin.arrives(trashed("late"))
        let result = await rig.backend.purge(plan)

        #expect(result.failures.isEmpty)
        #expect(rig.server.purged == [.init(id: "a", version: 7), .init(id: "b", version: 9)])
        #expect(!rig.server.purged.contains { $0.id == "late" }, "An item that reached the Bin later stays.")
        #expect(!rig.server.purged.contains { $0.id == "c" }, "An item the list had not read stays.")
    }

    @Test func anItemThatChangedAfterTheBinWasShownIsSkippedAndTheOthersGo() async throws {
        let rig = try Rig()
        rig.server.binVersions = ["a": 7, "b": 7]
        let plan = PurgePlan(items: [.init(id: "a", version: 7), .init(id: "b", version: 7)])

        rig.server.binVersions["b"] = 8
        let result = await rig.backend.purge(plan)
        #expect(result.failures.map(\.id) == ["b"])
        #expect(result.failures.first?.reason.contains("changed") == true)
        #expect(rig.server.purged == [.init(id: "a", version: 7)])
    }

    @Test func aPurgeIsCheckedAtTheVersionShownAndOneThatChangedIsSetApartBeforeTheQuestion() async throws {
        let rig = try Rig()
        rig.server.binVersions = ["a": 3, "b": 5]
        let plan = await rig.backend.purgePlan(of: [.init(id: "a", version: 3), .init(id: "b", version: 4)])
        #expect(plan.items == [.init(id: "a", version: 3)])
        #expect(plan.refused.map(\.id) == ["b"])
        #expect(plan.refused.first?.reason.contains("changed") == true)

        #expect(await rig.backend.purge(plan).failures.isEmpty)
        #expect(rig.server.purged == [.init(id: "a", version: 3)])
    }

    @Test func thePurgePreviewAsksForTheChosenItemsOnly() async throws {
        let rig = try Rig()
        let shown = (0..<120).map { PurgePlan.Item(id: "i\($0)", version: 12) }
        rig.server.binVersions = Dictionary(uniqueKeysWithValues: shown.map { ($0.id, 12) })
        let plan = await rig.backend.purgePlan(of: shown + [.init(id: "i0", version: 12)])
        #expect(plan.items == shown)
        #expect(rig.server.binAsked == [shown.map(\.id)])
    }

    @Test func anItemThatChangedAfterItWasAskedAboutIsNotDeletedForGoodAndSaysSo() async throws {
        let rig = try Rig()
        rig.server.binVersions = ["far": 12]
        let plan = await rig.backend.purgePlan(of: [.init(id: "far", version: 12)])

        rig.server.binVersions = ["far": 13]
        let result = await rig.backend.purge(plan)
        #expect(result.failures.map(\.id) == ["far"])
        #expect(result.failures.first?.reason.contains("changed") == true)
        #expect(rig.server.purged.isEmpty)
    }

    @Test func anItemThatIsNotInTheBinIsSetApartBeforeTheQuestion() async throws {
        let rig = try Rig()
        rig.server.binVersions = ["x": 1]
        let plan = await rig.backend.purgePlan(of: [.init(id: "gone", version: 1)])
        #expect(plan.items.isEmpty)
        #expect(plan.refused.map(\.id) == ["gone"])
        #expect(rig.server.purged.isEmpty)
    }

    @Test func aBinThatCannotBeReadRefusesEveryItemAndSaysWhy() async throws {
        let rig = try Rig()
        rig.server.binFails = true
        let plan = await rig.backend.purgePlan(of: [.init(id: "a", version: 1), .init(id: "b", version: 1)])
        #expect(plan.items.isEmpty)
        #expect(plan.refused.map(\.id) == ["a", "b"])
    }

    @Test func restoringAnItemTheCopyDoesNotHoldQueuesARestoreByIDThroughTheKeeper() async throws {
        let rig = try Rig()
        #expect(try await rig.fake.copy.items.get("far") == nil)

        #expect(await rig.backend.apply(.restore, to: ["far"]).failures.isEmpty)
        let write = try #require(rig.fake.writes.last)
        #expect(write.kind == .restoreItem)
        #expect(write.itemId == "far")
        #expect(rig.keeper.writes == 1)
        #expect(rig.server.purged.isEmpty)
    }

    @Test func theBinListReadsPastAnEmptyPageThatHasMoreToFollow() async throws {
        let rig = try Rig()
        let listing = PagedListing(
            copy: rig.fake.copy, query: ItemQuery(),
            details: RowDetails(copy: rig.fake.copy, sources: SourceNames(load: nil)), following: .bin
        ) { [trashed = trashed("a")] _, cursor in
            cursor == nil ? ItemPage(items: [], next: "1") : ItemPage(items: [trashed], next: nil)
        }
        #expect(await eventually { listing.count == 1 })
        #expect(listing.version(at: 0) == 7)
        #expect(listing.updated(at: 0) != nil)
        #expect(listing.updated(at: 0) == listing.row(at: 0)?.updated)
        #expect(!listing.hasMore)
    }
}

@MainActor
struct SearchTests {
    @Test func aHitCarriesItsRowAndItsExcerptWithATypedTagAsText() async throws {
        let rig = try Rig(items: [
            ShellFixtures.item("a", title: "Weekly", body: "The plan for <next> week"),
            ShellFixtures.item("b", title: "Other"),
        ])
        let hits = try await rig.backend.search("plan", in: nil, limit: 10)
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

    @Test func aSearchInOneTierFindsOnlyItsItems() async throws {
        let rig = try Rig(items: [
            ShellFixtures.item("a", title: "Tram passes", tier: .library),
            ShellFixtures.item("b", title: "Tram route", tier: .feed),
        ])
        #expect(Set(try await rig.backend.search("tram", in: nil, limit: 10).map(\.id)) == ["a", "b"])
        #expect(try await rig.backend.search("tram", in: .library, limit: 10).map(\.id) == ["a"])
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
    func eachActionIsWrittenThroughTheKeeper(action: ItemAction, item: Item) async throws {
        let rig = try Rig(items: [item])
        #expect(await rig.backend.apply(action, to: ["a"]).failures.isEmpty)
        #expect(rig.fake.writes.count == 1)
        #expect(rig.keeper.writes == 1)
        #expect(rig.keeper.sends == 0, "The driver sends a moment after a write; the adapter does not send.")
    }

    @Test func anActionOnSeveralItemsIsOneWriteCallThatQueuesOneWriteEach() async throws {
        let rig = try Rig(items: [ShellFixtures.item("a"), ShellFixtures.item("b"), ShellFixtures.item("c")])
        #expect(await rig.backend.apply(.archive, to: ["a", "b", "c"]).failures.isEmpty)
        #expect(rig.keeper.writes == 1)
        #expect(rig.fake.writes.count == 3)
    }

    @Test func aFailureInsideTheOneWriteCallIsNamedAndTheOthersStillChange() async throws {
        let rig = try Rig(items: [ShellFixtures.item("a"), ShellFixtures.item("c")])
        let result = await rig.backend.apply(.archive, to: ["a", "missing", "c"])
        #expect(result.failures.map(\.id) == ["missing"])
        #expect(rig.keeper.writes == 1)
        #expect(rig.fake.writes.count == 2)
    }

    @Test func anActionThatChangedNothingQueuesNothing() async throws {
        let rig = try Rig()
        #expect(await rig.backend.apply(.archive, to: ["missing"]).failures.map(\.id) == ["missing"])
        #expect(rig.fake.writes.isEmpty)
    }

    /// A keeper that is closing or signing out refuses the whole batch, and each item says so in the app's words.
    @Test func aBatchTheKeeperRefusesNamesEveryItemInTheAppsWords() async throws {
        let fake = WorkingCopy.fake(
            items: [ShellFixtures.item("a"), ShellFixtures.item("b")], itemTypes: [ShellFixtures.note])
        let driver = driver(fake)
        let backend = MarfaShellBackend(
            instanceID: "instance-a", address: try #require(URL(string: "https://marfa.example")),
            data: MarfaData(copy: fake.copy, keeper: driver))
        await driver.close()
        let result = await backend.apply(.archive, to: ["a", "b"])
        #expect(result.failures.map(\.id) == ["a", "b"])
        #expect(result.failures.allSatisfy { $0.reason == ErrorWords.copyClosed })
        #expect(result.unchanged.isEmpty, "A batch the keeper refused found nothing as asked.")
        #expect(fake.writes.isEmpty)
    }

    @Test func aNewItemIsWrittenThroughTheKeeper() async throws {
        let rig = try Rig()
        _ = try await rig.backend.make(NewItemDraft(type: "core.note", title: "Fern", tier: .feed))
        #expect(rig.keeper.writes == 1)
        #expect(rig.fake.writes.count == 1)
    }

    /// The driver sends what the adapter wrote on its own, with no send of the adapter's.
    @Test func theDriverSendsWhatTheAdapterWroteSoonAfter() async throws {
        let fake = WorkingCopy.fake(items: [ShellFixtures.item("a")], itemTypes: [ShellFixtures.note])
        let driver = driver(fake)
        let backend = MarfaShellBackend(
            instanceID: "instance-a", address: try #require(URL(string: "https://marfa.example")),
            data: MarfaData(copy: fake.copy, keeper: driver))
        #expect(await backend.apply(.archive, to: ["a"]).failures.isEmpty)
        // The driver may send before its counts report the write, so only the queued write and its answer are checked.
        #expect(fake.writes.count == 1)
        #expect(await eventually { driver.counts.unsent == 0 && fake.writes.allSatisfy { $0.verdict != nil } })
        #expect(fake.writes.allSatisfy { $0.verdict != nil })
        await driver.close()
    }

    /// A write the copy refused is not counted as written.
    ///
    /// The fake copy cannot add a file, so a file that is added is shown by the live tests.
    @Test func aFileTheCopyRefusedWritesNothing() async throws {
        let rig = try Rig()
        let file = FileManager.default.temporaryDirectory.appending(path: "shell-\(UUID().uuidString).txt")
        try Data("hello".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        await #expect(throws: (any Error).self) { try await rig.backend.addFile(file, to: nil) }
        #expect(rig.keeper.writes == 0)
    }

    @Test func aDeleteWithNoWaitingWriteSendsNothing() async throws {
        let rig = try Rig()
        let preview = try await rig.backend.deletePreview(of: ["a", "b"]) { _ in }
        #expect(await rig.backend.delete(preview) { _ in }.failures.isEmpty)
        #expect(rig.keeper.sends == 0)
    }
}
