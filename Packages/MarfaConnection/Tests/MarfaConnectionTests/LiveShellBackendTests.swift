import BrowserCore
import Foundation
import Marfa
import Synchronization
import Testing

@testable import MarfaConnection

/// A Marfa to run the server-only calls against, named by the environment.
///
/// The package's fake copy cannot preview a delete, trash or purge, or send a write, so these calls are proven only
/// against a server. Set `MARFA_API_URL` and `MARFA_API_KEY` (a key with every owner permission, for a test instance)
/// to run the tests that only read. The tests that make their own items and delete them for good also need
/// `MARFA_LIVE_DELETES` set to the same address as `MARFA_API_URL`, so a shell signed in to a Marfa that a person
/// keeps never runs them. To run the deletes of a parent and its children as well, name items made for the test:
/// `MARFA_LIVE_PARENT`, and its children in `MARFA_LIVE_CHILDREN`, separated by commas. Naming 19 or more other items
/// in `MARFA_LIVE_FILLERS` runs the delete of all of them at once instead, so the children fall in a later group than
/// their parent. Those tests delete the named items for good. The Bin test deletes for good only the items it makes,
/// and reads the Bin only until it has seen them.
/// `xcodebuild` passes a variable to the tests when its name starts with `TEST_RUNNER_`.
struct Live {
    let url: URL
    let key: String
    let parent: String?
    let children: [String]
    let fillers: [String]

    init?() {
        let environment = ProcessInfo.processInfo.environment
        guard let address = environment["MARFA_API_URL"], let url = URL(string: address),
            let key = environment["MARFA_API_KEY"], !key.isEmpty
        else { return nil }
        self.url = url
        self.key = key
        parent = environment["MARFA_LIVE_PARENT"].flatMap { $0.isEmpty ? nil : $0 }
        children = (environment["MARFA_LIVE_CHILDREN"] ?? "").split(separator: ",").map(String.init)
        fillers = (environment["MARFA_LIVE_FILLERS"] ?? "").split(separator: ",").map(String.init)
    }

    static var isConfigured: Bool { Live() != nil }
    /// Whether the environment allows the tests that delete items for good: it names a Marfa and repeats its address.
    static var mayDelete: Bool {
        let environment = ProcessInfo.processInfo.environment
        return Live() != nil && environment["MARFA_LIVE_DELETES"] == environment["MARFA_API_URL"]
    }
    static var namesOneParent: Bool { Live().map { $0.parent != nil && $0.fillers.isEmpty } ?? false }
    static var namesManyItems: Bool { Live().map { $0.parent != nil && !$0.fillers.isEmpty } ?? false }

    /// Opens a copy, the driver that keeps it, and the adapter over it, whose writes go through the driver.
    ///
    /// - Parameter types: The types to fill the copy with. With none, the copy is never filled, so it holds no item it
    ///   did not make. The package sends no write from a copy that was never filled, as the driver fills it when it
    ///   opens; the test fills it first, with types that hold few items on a test instance, so the fill is quick.
    @MainActor func backend(
        in folder: URL, filling types: [String] = []
    ) async throws -> (WorkingCopy, MarfaShellBackend, CountingKeeper) {
        let server = try Server(url: url, key: key)
        let copy = try await WorkingCopy.open(store: folder.appending(path: "store"), server: server)
        if !types.isEmpty { _ = try await copy.hydrate(types: types, tier: .all) }
        let keeper = CountingKeeper(CopyDriver(copy: copy, hydrating: CopyHydration(types: types, tier: .all)))
        let data = MarfaData(copy: copy, keeper: keeper, server: server)
        return (copy, MarfaShellBackend(instanceID: "live", address: url, data: data), keeper)
    }

    /// The item as the server holds it now, in any state, or `nil` where it holds none.
    func serverItem(_ id: String) async throws -> Item? {
        let server = try Server(url: url, key: key)
        var filters = ListFilters(states: [.active, .archived, .trashed])
        filters.filter = "id eq \"\(id)\""
        return try await server.listItems(filters).items.first
    }

    /// Each item as the window would show it in the Bin: at the version the server holds it at now.
    func shown(_ ids: [String]) async throws -> [PurgePlan.Item] {
        var shown: [PurgePlan.Item] = []
        for id in ids {
            if let item = try await serverItem(id) { shown.append(PurgePlan.Item(id: id, version: item.version)) }
        }
        return shown
    }

    /// Makes a note on the server directly, so no copy holds it, and gives its id.
    func serverNote(titled title: String) async throws -> String {
        try await serverItem("core.note", ["title": .string(title)])
    }

    /// Makes an item on the server directly, as another app would, with its links of each type, and gives its id.
    func serverItem(_ type: String, _ properties: JSONObject, links: [String: [String]] = [:]) async throws -> String {
        var fields: JSONObject = ["type": .string(type), "properties": .object(properties)]
        if !links.isEmpty {
            fields["edges"] = .object(JSONObject(links.map { ($0.key, .array($0.value.map(JSONValue.string))) }))
        }
        let body: JSONValue = .object(fields)
        let answer = try JSONSerialization.jsonObject(with: try await send("POST", "items", body: body))
        let item = (answer as? [String: Any])?["item"] as? [String: Any]
        return try #require(item?["id"] as? String)
    }

    /// The IDs of the active items `filter` selects on the server.
    func serverIDs(_ filter: String) async throws -> Set<String> {
        let server = try Server(url: url, key: key)
        var filters = ListFilters()
        filters.filter = filter
        return Set(try await server.listItems(filters).items.map(\.id))
    }

    /// Moves the item to the Bin on the server directly, as another device would.
    func serverTrash(_ id: String) async throws {
        _ = try await send("DELETE", "items/\(id)")
    }

    /// Waits until the server holds the item as `condition` wants, and says whether it did before `timeout`.
    func serverHolds(
        _ id: String, timeout: Duration = .seconds(20), _ condition: (Item) -> Bool
    ) async throws -> Bool {
        let end = ContinuousClock.now + timeout
        while ContinuousClock.now < end {
            if let item = try await serverItem(id), condition(item) { return true }
            try await Task.sleep(for: .milliseconds(250))
        }
        return false
    }

    /// Applies `action` to the item and records why it failed, with what the copy and the server held of it then.
    ///
    /// A failure's reason is all `BatchResult` keeps of the error, so it is recorded with the state behind it.
    @MainActor func expectApplied(
        _ action: ItemAction, to id: String, by backend: MarfaShellBackend, in copy: WorkingCopy,
        sourceLocation: SourceLocation = #_sourceLocation
    ) async {
        let reasons = await backend.apply(action, to: [id]).failures.map(\.reason)
        guard !reasons.isEmpty else { return }
        let held: String
        do {
            held = try await copy.items.get(id).map { "\($0.state) at version \($0.version)" } ?? "no row"
        } catch {
            held = "a read that threw \(error)"
        }
        let waiting: String
        do {
            waiting = try await copy.queue.all().filter { $0.itemId == id }
                .map { "\($0.kind) (\($0.verdict.map { "\($0)" } ?? "unanswered"))" }.joined(separator: ", ")
        } catch {
            waiting = "a read that threw \(error)"
        }
        let server: String
        do {
            server = try await serverItem(id).map { "\($0.state) at version \($0.version)" } ?? "no item"
        } catch {
            server = "a read that threw \(error)"
        }
        Issue.record(
            "\(action) of \(id) failed: \(reasons). The copy held \(held), with writes [\(waiting)]; the server held \(server).",
            sourceLocation: sourceLocation)
    }

    /// Changes the item on the server directly, as another app would, at the version the server holds.
    func serverUpdate(_ id: String, _ properties: JSONObject, version: Int64) async throws {
        let body: JSONValue = .object(["properties": .object(properties), "version": .integer(version)])
        _ = try await send("PATCH", "items/\(id)", body: body)
    }

    /// Bins the item and deletes it for good on the server directly, where the app could not.
    func serverPurge(_ id: String) async throws {
        _ = try? await send("DELETE", "items/\(id)")
        _ = try await send("POST", "items/\(id)/purge")
    }

    struct ServerEdge: Hashable {
        let type: String
        let from: String
        let to: String
    }

    /// The edges the server lists for the item, on its first page.
    func serverEdges(of id: String) async throws -> Set<ServerEdge> {
        let answer = try JSONSerialization.jsonObject(with: try await send("GET", "items/\(id)/edges"))
        let edges = (answer as? [String: Any])?["data"] as? [[String: Any]] ?? []
        return Set(
            edges.compactMap { edge in
                guard let type = edge["edge_type"] as? String, let from = edge["from_id"] as? String,
                    let to = edge["to_id"] as? String
                else { return nil }
                return ServerEdge(type: type, from: from, to: to)
            })
    }

    private struct Failed: Error { let status: Int }

    private func send(_ method: String, _ path: String, body: JSONValue? = nil) async throws -> Data {
        var request = URLRequest(url: url.appending(path: path))
        request.httpMethod = method
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(body)
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else { throw Failed(status: status) }
        return data
    }

    /// What `read` gives once it gives something, or `nil` where it gives nothing before `timeout`.
    func readEventually<T>(
        timeout: Duration = .seconds(20), _ read: () async throws -> T?
    ) async throws -> T? {
        let end = ContinuousClock.now + timeout
        while ContinuousClock.now < end {
            if let value = try await read() { return value }
            try await Task.sleep(for: .milliseconds(250))
        }
        return nil
    }

    /// A folder of its own for a copy, because the copy keeps a lock file beside its store.
    static func folder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: "marfa-browser-live-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }
}

/// The package's driver, counting how often the app asks it to send at once.
final class CountingKeeper: CopyKeeping {
    let driver: CopyDriver
    private let count = Mutex(0)

    init(_ driver: CopyDriver) {
        self.driver = driver
    }

    var sends: Int { count.withLock { $0 } }

    @concurrent func write<T: Sendable>(_ body: @concurrent @Sendable (WorkingCopy) async throws -> T) async throws -> T
    {
        try await driver.write(body)
    }

    @concurrent func writeKeepingAnswer(_ body: @concurrent @Sendable (WorkingCopy) async throws -> QueuedWrite)
        async throws -> QueuedWrite
    {
        try await driver.writeKeepingAnswer(body)
    }

    @concurrent func stopKeepingAnswers(for ids: some Sequence<String>) async {
        await driver.stopKeepingAnswers(for: ids)
    }

    @concurrent func sendNow() async -> SyncCounts {
        count.withLock { $0 += 1 }
        return await driver.sendNow()
    }

    var counts: SyncCounts { driver.counts }
    func countChanges() -> AsyncStream<SyncCounts> { driver.countChanges() }
    func standings(of writes: [QueuedWrite]) -> [String: WriteStanding] { driver.standings(of: writes) }
    @concurrent func catchUpNow() async -> Date? { await driver.catchUpNow() }
}

@Suite(.enabled(if: Live.mayDelete), .serialized)
@MainActor
struct LiveServerTests {
    /// Each write reaches the server with no editor open, no sign-out and no Sync Now.
    ///
    /// The items it makes are deleted for good, even when a step fails, so the Marfa is left as it was.
    @Test func eachWriteTheBrowserMakesReachesTheMarfaWithNothingElseSendingIt() async throws {
        let live = try #require(Live())
        let folder = try Live.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let (copy, backend, counting) = try await live.backend(in: folder, filling: Self.liveTypes)
        var made: [String] = []
        var failure: (any Error)?
        do {
            try await exercise(live, copy, backend, counting, folder: folder, made: &made)
        } catch {
            failure = error
        }
        if !made.isEmpty, let preview = try? await backend.deletePreview(of: made, progress: { _ in }) {
            _ = await backend.delete(preview) { _ in }
        }
        if !made.isEmpty {
            _ = await backend.purge(await backend.purgePlan(of: (try? await live.shown(made)) ?? []))
        }
        // A copy still filling refuses the trash and the purge, so what is left is deleted on the server directly.
        for id in made where (try? await live.serverItem(id)) != nil { try? await live.serverPurge(id) }
        await counting.driver.close()
        if let failure { throw failure }
    }

    private static let liveTypes = ["core.collection", "core.file"]

    private func exercise(
        _ live: Live, _ copy: WorkingCopy, _ backend: MarfaShellBackend, _ counting: CountingKeeper, folder: URL,
        made: inout [String]
    ) async throws {
        let tag = "s316-live-\(UUID().uuidString.prefix(8).lowercased())"

        let id = try await backend.make(NewItemDraft(type: "core.note", title: tag, tier: .feed)).id
        made.append(id)
        #expect(try await live.serverHolds(id) { $0.tier == .feed && $0.properties["title"] == .string(tag) })

        await live.expectApplied(.setTier(.library), to: id, by: backend, in: copy)
        #expect(try await live.serverHolds(id) { $0.tier == .library })
        await live.expectApplied(.addTag(tag), to: id, by: backend, in: copy)
        #expect(try await live.serverHolds(id) { $0.tags.contains(tag) })
        await live.expectApplied(.removeTag(tag), to: id, by: backend, in: copy)
        #expect(try await live.serverHolds(id) { !$0.tags.contains(tag) })
        await live.expectApplied(.archive, to: id, by: backend, in: copy)
        #expect(try await live.serverHolds(id) { $0.state == .archived })
        await live.expectApplied(.unarchive, to: id, by: backend, in: copy)
        #expect(try await live.serverHolds(id) { $0.state == .active })
        await live.expectApplied(.moveToBin, to: id, by: backend, in: copy)
        #expect(try await live.serverHolds(id) { $0.state == .trashed })
        await live.expectApplied(.restore, to: id, by: backend, in: copy)
        #expect(try await live.serverHolds(id) { $0.state == .active })

        let file = folder.appending(path: "\(tag).txt")
        try Data("A file the live test adds and deletes.".utf8).write(to: file)
        let fileID = try await backend.addFile(file, to: nil).id
        made.append(fileID)
        #expect(try await live.serverHolds(fileID) { $0.state == .active })

        // A write made straight on the copy schedules no send, so the package refuses the trash until the delete has
        // the driver send it, once.
        _ = try await copy.tags.add(tag, to: id)
        let before = counting.sends
        let preview = try await backend.deletePreview(of: [id, fileID]) { _ in }
        #expect(preview.refused.map(\.reason) == [])
        let deleted = await backend.delete(preview) { _ in }
        #expect(deleted.failures.map(\.reason) == [])
        #expect(counting.sends == before + 1)
        #expect(try await live.serverHolds(id) { $0.state == .trashed && $0.tags.contains(tag) })
        #expect(try await live.serverHolds(fileID) { $0.state == .trashed })

        let plan = await backend.purgePlan(of: try await live.shown(made))
        #expect(plan.refused.map(\.reason) == [])
        #expect(await backend.purge(plan).failures.map(\.reason) == [])
        #expect(try await live.serverItem(id) == nil)
        #expect(try await live.serverItem(fileID) == nil)
        made = []
    }

    /// The copy holds none of the items, so the purge can only succeed from the version the server's bin gives.
    @Test(.enabled(if: Live.namesOneParent))
    func aDeleteIsPreviewedTrashedAndPurgedForItemsTheCopyDoesNotHold() async throws {
        let live = try #require(Live())
        let parent = try #require(live.parent)
        let folder = try Live.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let (_, backend, keeper) = try await live.backend(in: folder)

        let preview = try await backend.deletePreview(of: [parent]) { _ in }
        #expect(preview.named == [parent])
        #expect(Set(preview.taken.map(\.id)) == Set(live.children))
        #expect(preview.othersCount == live.children.count)
        #expect(preview.takenIsWhole)
        #expect(preview.countIsExact)

        let deleted = await backend.delete(preview) { _ in }
        #expect(deleted.failures.map(\.reason) == [])

        let plan = await backend.purgePlan(of: try await live.shown(live.children + [parent]))
        #expect(plan.refused.map(\.reason) == [])
        let purged = await backend.purge(plan)
        #expect(purged.failures.map(\.reason) == [])
        await keeper.driver.close()
    }

    /// The parent is named in the first group and its children in a later one, which the first group's trash takes.
    @Test(.enabled(if: Live.namesManyItems))
    func aDeleteOfManyItemsWithAParentAndItsChildrenInDifferentGroupsTakesThemAll() async throws {
        let live = try #require(Live())
        let parent = try #require(live.parent)
        let folder = try Live.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let (_, backend, keeper) = try await live.backend(in: folder)
        let named = [parent] + live.fillers + live.children

        let preview = try await backend.deletePreview(of: named) { _ in }
        #expect(preview.named == named)
        #expect(preview.refused.map(\.reason) == [])
        #expect(preview.plans.count > 1)

        let deleted = await backend.delete(preview) { _ in }
        #expect(deleted.failures.map(\.reason) == [])

        let plan = await backend.purgePlan(of: try await live.shown(named))
        #expect(plan.refused.map(\.reason) == [])
        let purged = await backend.purge(plan)
        #expect(purged.failures.map(\.reason) == [])
        await keeper.driver.close()
    }
}

/// The small sheets' writes, against a test Marfa.
///
/// Each makes its own items, views and collections and removes them.
@Suite(.enabled(if: Live.mayDelete), .serialized)
@MainActor
struct LiveOrganisingTests {
    private static let types = ["core.collection", "core.bookmark", "core.note", "system.view"]

    /// The view as a second copy, filled from the server, holds it, or `nil` where the server holds none.
    private func serverView(_ id: String, _ live: Live) async throws -> SavedView? {
        let folder = try Live.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let server = try Server(url: live.url, key: live.key)
        let other = try await WorkingCopy.open(store: folder.appending(path: "store"), server: server)
        _ = try await other.hydrate(types: ["system.view"], tier: .all)
        return try await other.items.view(id)
    }

    @Test func eachSheetsWriteReachesTheMarfa() async throws {
        let live = try #require(Live())
        let folder = try Live.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let server = try Server(url: live.url, key: live.key)
        let copy = try await WorkingCopy.open(store: folder.appending(path: "store"), server: server)
        _ = try await copy.hydrate(
            types: Self.types, tier: .all, edgeTypes: ["in-collection", "parent-of", "comments-on"])
        let keeper = CountingKeeper(
            CopyDriver(copy: copy, hydrating: CopyHydration(types: Self.types, tier: .all)))
        let backend = MarfaShellBackend(
            instanceID: "live", address: live.url, data: MarfaData(copy: copy, keeper: keeper, server: server))
        var made: [String] = []
        var viewIDs: [String] = []
        var failure: (any Error)?
        do {
            try await exercise(live, copy, backend, keeper, folder: folder, made: &made, views: &viewIDs)
        } catch {
            failure = error
        }
        for view in viewIDs { try? await backend.deleteView(view) }
        if !made.isEmpty, let preview = try? await backend.deletePreview(of: made, progress: { _ in }) {
            _ = await backend.delete(preview) { _ in }
        }
        if !made.isEmpty {
            _ = await backend.purge(await backend.purgePlan(of: (try? await live.shown(made)) ?? []))
        }
        // A copy still filling refuses the trash and the purge, so what is left is deleted on the server directly.
        for id in made where (try? await live.serverItem(id)) != nil { try? await live.serverPurge(id) }
        await keeper.driver.close()
        if let failure { throw failure }
    }

    private func exercise(
        _ live: Live, _ copy: WorkingCopy, _ backend: MarfaShellBackend, _ keeper: CountingKeeper, folder: URL,
        made: inout [String], views: inout [String]
    ) async throws {
        let tag = "s321-live-\(UUID().uuidString.prefix(8).lowercased())"

        // Save as View, then Delete View.
        var filters = ListFilters(types: ["core.note"], tier: .library, tags: [tag])
        filters.states = [.active, .archived]
        let query = ItemQuery(filters: filters, sort: Sort(field: .updatedAt, direction: .ascending))
        let key = UUID().uuidString
        let saved = try await backend.saveView(titled: "Live \(tag)", as: query, idempotencyKey: key)
        views.append(saved.id)
        #expect(try await backend.saveView(titled: "Live \(tag)", as: query, idempotencyKey: key).id == saved.id)
        let onServer = try #require(try await serverView(saved.id, live))
        #expect(onServer.settings.title == "Live \(tag)")
        #expect(onServer.settings.query.types == ["core.note"])
        #expect(onServer.settings.query.tier == .library)
        #expect(onServer.settings.query.states == [.active, .archived])
        #expect(onServer.settings.query.filter == "tags contains \"\(tag)\"")
        #expect(onServer.settings.sort == [ViewSort(by: "updated_at", direction: .ascending)])
        try await backend.deleteView(saved.id)
        views = []
        #expect(try await serverView(saved.id, live) == nil)

        // Save as View on a tag page whose filters match any: the group stands beside the tag, not inside another.
        var any = ListFilters(tags: [tag])
        any.filter = "(tags contains \"\(tag)-a\" OR tags contains \"\(tag)-b\")"
        let anyView = try await backend.saveView(
            titled: "Live any \(tag)", as: ItemQuery(filters: any), idempotencyKey: UUID().uuidString)
        views.append(anyView.id)
        #expect(
            try await serverView(anyView.id, live)?.settings.query.filter
                == "(tags contains \"\(tag)-a\" OR tags contains \"\(tag)-b\") AND tags contains \"\(tag)\"")
        try await backend.deleteView(anyView.id)
        views = []

        // New View: every item, and every item that meets its conditions, as All Items asks for them.
        let newest = Sort(field: .createdAt, direction: .descending)
        let everything = try await backend.saveView(
            titled: "Live every \(tag)", as: ItemQuery(filters: ListFilters(), sort: newest),
            idempotencyKey: UUID().uuidString)
        views.append(everything.id)
        let everyOnServer = try #require(try await serverView(everything.id, live))
        #expect(everyOnServer.settings.query.types.isEmpty)
        #expect(everyOnServer.settings.query.tier == nil)
        #expect(everyOnServer.settings.query.states == [.active])
        #expect(everyOnServer.settings.query.filter == nil)
        var met = ListFilters(tags: [tag])
        met.filter = "type neq \"core.file\""
        let conditions = try await backend.saveView(
            titled: "Live conditions \(tag)", as: ItemQuery(filters: met, sort: newest),
            idempotencyKey: UUID().uuidString)
        views.append(conditions.id)
        #expect(
            try await serverView(conditions.id, live)?.settings.query.filter
                == "type neq \"core.file\" AND tags contains \"\(tag)\"")
        for view in views { try await backend.deleteView(view) }
        views = []

        // New Collection and Rename Collection.
        let trip = ItemID.make()
        try await backend.createCollection(titled: "Live trip \(tag)", id: trip)
        made.append(trip)
        #expect(
            try await live.serverHolds(trip) {
                $0.type == "core.collection" && $0.properties["title"]?.string == "Live trip \(tag)"
            })
        let opened = try await backend.basis(of: trip)
        try await backend.renameCollection(trip, to: "Live Lisbon \(tag)", at: opened.version)
        #expect(try await live.serverHolds(trip) { $0.properties["title"]?.string == "Live Lisbon \(tag)" })
        // A new item's Collections menu finds it among the collections, and a search of other types does not.
        let collections = try await backend.search("Lisbon", types: ["core.collection"], limit: 100)
        #expect(collections.contains { $0.row.id == trip })
        #expect(collections.allSatisfy { $0.row.type == "core.collection" })
        #expect(try await !backend.search("Lisbon", types: ["core.note"], limit: 100).contains { $0.row.id == trip })
        // A second rename from the sheet opened before the first is refused, and the newer name stays.
        let stale = await #expect(throws: (any Error).self) {
            try await backend.renameCollection(trip, to: "Live stale \(tag)", at: opened.version)
        }
        #expect(stale?.localizedDescription == Words.organiseRenamedElsewhere.string)
        while await keeper.sendNow().unsent > 0 { try await Task.sleep(for: .milliseconds(250)) }
        #expect(try await live.serverHolds(trip) { $0.properties["title"]?.string == "Live Lisbon \(tag)" })

        // Delete Collection: the preview names every depth of `parent-of` and the comment on it, and its member stays.
        let member = try await backend.make(NewItemDraft(type: "core.note", tier: .library)).id
        made.append(member)
        let nested = ItemID.make()
        try await backend.createCollection(titled: "Live nested \(tag)", id: nested)
        made.append(nested)
        let deeper = ItemID.make()
        try await backend.createCollection(titled: "Live deeper \(tag)", id: deeper)
        made.append(deeper)
        let comment = try await backend.make(NewItemDraft(type: "core.note", tier: .library)).id
        made.append(comment)
        _ = try await keeper.write { copy in
            _ = try await copy.edges.create(from: member, to: trip, type: "in-collection")
            _ = try await copy.edges.create(from: trip, to: nested, type: "parent-of")
            _ = try await copy.edges.create(from: nested, to: deeper, type: "parent-of")
            _ = try await copy.edges.create(from: comment, to: trip, type: "comments-on")
        }
        // A write still queued would change the collection after the preview was read, which the server refuses.
        while await keeper.sendNow().unsent > 0 { try await Task.sleep(for: .milliseconds(250)) }
        let preview = try await backend.deletePreview(of: [trip]) { _ in }
        #expect(Set(preview.taken.map(\.id)) == [nested, deeper, comment])
        #expect(preview.othersCount == 3)
        #expect(preview.takenIsWhole && preview.countIsExact)
        #expect(await backend.delete(preview) { _ in }.failures.map(\.reason) == [])
        #expect(try await live.serverHolds(trip) { $0.state == .trashed })
        #expect(try await live.serverHolds(member) { $0.state == .active })
        #expect(try await live.serverHolds(nested) { $0.state == .trashed })
        #expect(try await live.serverHolds(deeper) { $0.state == .trashed })
        #expect(try await live.serverHolds(comment) { $0.state == .trashed })

        // Add Web Address.
        let address = try #require(URL(string: "https://example.com/\(tag)"))
        let bookmark = ItemID.make()
        try await backend.addWebAddress(address, titled: "Live bookmark \(tag)", id: bookmark)
        made.append(bookmark)
        #expect(
            try await live.serverHolds(bookmark) {
                $0.type == "core.bookmark" && $0.properties["url"]?.string == address.absoluteString
                    && $0.properties["title"]?.string == "Live bookmark \(tag)"
            })
        let again = try #require(WebAddress(typed: "http://example.com/\(tag)/"))
        #expect(try await backend.bookmark(holding: again)?.id == bookmark)

        // Making an item: one create with the ID made here, its text as typed, its tags, tier and collection, then
        // the parent's edge; and a file added to a collection joins it.
        let shelf = ItemID.make()
        try await backend.createCollection(titled: "Live shelf \(tag)", id: shelf)
        made.append(shelf)
        let parentNote = try await backend.make(NewItemDraft(type: "core.note", title: "Live parent \(tag)")).id
        made.append(parentNote)
        let text = "  Line one\r\n\tcafe\u{301}  \n"
        let child = try await backend.make(
            NewItemDraft(
                type: "core.note", title: "Live made \(tag)", body: text, tags: [tag], tier: .feed,
                collections: [shelf], parent: parentNote))
        made.append(child.id)
        #expect(child.parentRefusal == nil)
        #expect(
            try await live.serverHolds(child.id) {
                $0.tier == .feed && $0.tags.contains(tag) && sameBytes(string(of: $0.properties["body"]), text)
                    && $0.properties["title"] == .string("Live made \(tag)")
            })
        while await keeper.sendNow().unsent > 0 { try await Task.sleep(for: .milliseconds(250)) }
        #expect(try await live.serverIDs("edge[in-collection] eq \"\(shelf)\"") == [child.id])
        #expect(try await live.serverIDs("backref[parent-of] eq \"\(parentNote)\"") == [child.id])
        let file = folder.appending(path: "live-\(tag).txt")
        try Data("Live file \(tag)".utf8).write(to: file)
        #expect(try await backend.copies(of: [file]) == [.notHeld])
        let added = try await backend.addFile(file, to: shelf)
        made.append(added.id)
        #expect(added.collectionRefusal == nil)
        while await keeper.sendNow().unsent > 0 { try await Task.sleep(for: .milliseconds(250)) }
        #expect(try await live.serverIDs("edge[in-collection] eq \"\(shelf)\"") == [child.id, added.id])
        #expect(try await backend.copies(of: [file]) == [.held(count: 1)])

        // Change Type: a note with no title becomes a collection once it has one.
        let plain = try await backend.make(NewItemDraft(type: "core.note", tier: .library)).id
        made.append(plain)
        let needed = try await backend.fieldsNeeded(by: "core.collection", for: plain)
        #expect(needed.map(\.name) == ["title"])
        await #expect(throws: (any Error).self) {
            try await backend.changeType(of: plain, to: "core.collection", supplying: [:])
        }
        #expect(try await live.serverHolds(plain) { $0.type == "core.note" })
        try await backend.changeType(of: plain, to: "core.collection", supplying: ["title": "Live changed \(tag)"])
        #expect(
            try await live.serverHolds(plain) {
                $0.type == "core.collection" && $0.properties["title"]?.string == "Live changed \(tag)"
            })
    }
}

@Suite(.enabled(if: Live.mayDelete), .serialized)
@MainActor
struct LivePropertyTests {
    /// A property changed in the panel reaches the Marfa.
    ///
    /// It is written at the version read, leaves the item's other values alone, and is not written over a newer
    /// version. Where the server moved the item after the copy read it, the server refuses the exact write, and the
    /// refused change keeps its value to copy, named by its property. The item it makes is deleted for good, even
    /// when a step fails.
    @Test func aPropertyIsWrittenAtTheVersionReadAndANewerVersionIsNotOverwritten() async throws {
        let live = try #require(Live())
        let folder = try Live.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let (copy, backend, counting) = try await live.backend(in: folder, filling: ["core.collection"])
        var made: [String] = []
        var failure: (any Error)?
        do {
            let id = try await backend.make(NewItemDraft(type: "core.note", tier: .library)).id
            made.append(id)
            #expect(try await live.serverHolds(id) { _ in true })
            let first = try #require(try await live.serverItem(id))
            let body = "  Line one\r\n\tcafe\u{301}  \n"
            #expect(await backend.setProperty("body", to: .string(body), of: id, readAt: first.version) == .saved)
            #expect(try await live.serverHolds(id) { sameBytes(string(of: $0.properties["body"]), body) })
            let tag = "s321-live-\(UUID().uuidString.prefix(8).lowercased())"
            await live.expectApplied(.addTag(tag), to: id, by: backend, in: copy)
            #expect(try await live.serverHolds(id) { $0.tags.contains(tag) })
            let read = try #require(try await live.serverItem(id))

            let answer = await backend.setProperty(
                "title", to: .string("Changed in the panel"), of: id, readAt: read.version)
            #expect(answer == .saved)
            #expect(
                try await live.serverHolds(id) {
                    $0.properties["title"] == .string("Changed in the panel") && $0.tags.contains(tag)
                        && $0.tier == first.tier && sameBytes(string(of: $0.properties["body"]), body)
                })

            let stale = await backend.setProperty("title", to: .string("Written over"), of: id, readAt: read.version)
            guard case .newer(let value, let version) = stale else {
                Issue.record("A newer version was written over: \(stale)")
                throw CancellationError()
            }
            #expect(value == .string("Changed in the panel"))
            #expect(version > read.version)
            let after = try #require(try await live.serverItem(id))
            #expect(after.properties["title"] == .string("Changed in the panel"))

            #expect(await backend.setProperty("title", to: nil, of: id, readAt: version) == .saved)
            #expect(try await live.serverHolds(id) { $0.properties["title"] == nil && $0.tags.contains(tag) })

            // The copy takes the change as the panel makes it, but a write made straight on the copy schedules no send,
            // so another writer moves the item on the server before the queue sends it, and the server refuses it.
            let held = try #require(try await copy.items.get(id))
            _ = try await copy.items.updateAsRead(
                id, Edit(properties: ["place": .string("Porto")], baseVersion: held.version, exact: true))
            let moved = try #require(try await live.serverItem(id))
            try await live.serverUpdate(id, ["place": .string("Lisbon")], version: moved.version)
            _ = await counting.sendNow()
            let changes = MarfaChanges(copy: copy, keeper: counting, sync: SyncStatus(copy: copy, keeper: counting))
            let refused = try await live.readEventually {
                try await changes.heldChanges().first { $0.itemID == id && $0.standing == .refused }
            }
            let change = try #require(refused)
            #expect(change.what.localizedCaseInsensitiveContains("place"))
            #expect(change.text?.combined?.contains("Porto") == true)
            #expect(try await live.serverItem(id)?.properties["place"] == .string("Lisbon"))
            let stored = try await live.serverItem(id)?.properties["body"]
            #expect(sameBytes(string(of: stored), body))
        } catch {
            failure = error
        }
        if !made.isEmpty, let preview = try? await backend.deletePreview(of: made, progress: { _ in }) {
            _ = await backend.delete(preview) { _ in }
        }
        if !made.isEmpty {
            _ = await backend.purge(await backend.purgePlan(of: (try? await live.shown(made)) ?? []))
        }
        for id in made where (try? await live.serverItem(id)) != nil { try? await live.serverPurge(id) }
        await counting.driver.close()
        if let failure { throw failure }
    }
}

/// The Bin as the window lists and empties it, against a test Marfa.
@Suite(.enabled(if: Live.mayDelete), .serialized)
@MainActor
struct LiveBinTests {
    /// Deleting for good the Bin items the list showed, at the versions shown, leaves an item binned later.
    ///
    /// It names only the notes it made, never the rest of the Bin. Restore puts back an item the copy does not hold.
    /// The notes it makes are deleted for good, even when a step fails.
    @Test func emptyingTheBinDeletesWhatWasShownAndAnItemBinnedLaterStays() async throws {
        let live = try #require(Live())
        let folder = try Live.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        // The copy is filled with collections only, so it holds none of the notes the test makes.
        let (copy, backend, keeper) = try await live.backend(in: folder, filling: ["core.collection"])
        let data = MarfaData(copy: copy, keeper: keeper, server: try Server(url: live.url, key: live.key))
        let tag = "s321-bin-\(UUID().uuidString.prefix(8).lowercased())"
        var made: [String] = []
        var failure: (any Error)?
        do {
            for name in ["first", "second"] {
                let id = try await live.serverNote(titled: "\(tag) \(name)")
                made.append(id)
                try await live.serverTrash(id)
            }

            let listing = data.listing(for: .bin)
            // The Bin lists the newest first, so the test's own items are on the first pages; it reads no further.
            let read = try await live.readEventually(timeout: .seconds(60)) { () -> [PurgePlan.Item]? in
                if listing.isLoading { return nil }
                let loaded = (0..<listing.count).compactMap { index -> PurgePlan.Item? in
                    guard let id = listing.id(at: index), let version = listing.version(at: index) else { return nil }
                    return PurgePlan.Item(id: id, version: version)
                }
                let own = loaded.filter { made.contains($0.id) }
                if own.count == made.count || !listing.hasMore { return own }
                listing.prefetch(0..<listing.count)
                return nil
            }
            #expect(listing.error == nil)
            let shown = try #require(read)
            #expect(Set(shown.map(\.id)) == Set(made))
            #expect(try await copy.items.get(made[0]) == nil, "The copy holds no item in the Bin.")

            let late = try await live.serverNote(titled: "\(tag) late")
            made.append(late)
            try await live.serverTrash(late)

            let plan = await backend.purgePlan(of: shown)
            #expect(plan.refused.map(\.reason) == [])
            #expect(Set(plan.items.map(\.id)) == Set(shown.map(\.id)))
            #expect(!plan.items.contains { $0.id == late })
            #expect(await backend.purge(plan).failures.map(\.reason) == [])
            for item in shown { #expect(try await live.serverItem(item.id) == nil) }
            #expect(try await live.serverItem(late)?.state == .trashed, "An item binned after the list was read stays.")

            // Restore, from a copy that does not hold the item, queues a restore by id that reaches the Marfa.
            #expect(try await copy.items.get(late) == nil)
            await live.expectApplied(.restore, to: late, by: backend, in: copy)
            _ = await keeper.sendNow()
            #expect(try await live.serverHolds(late) { $0.state == .active })
        } catch {
            failure = error
        }
        for id in made where (try? await live.serverItem(id)) != nil { try? await live.serverPurge(id) }
        await keeper.driver.close()
        if let failure { throw failure }
    }
}
