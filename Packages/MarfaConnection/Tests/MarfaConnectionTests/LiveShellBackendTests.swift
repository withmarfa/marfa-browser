import BrowserCore
import Foundation
import Marfa
import Synchronization
import Testing

@testable import MarfaConnection

/// A Marfa to run the server-only calls against, named by the environment.
///
/// The package's fake copy cannot preview a delete, trash or purge, or send a write, so these calls are proven only
/// against a server. Set `MARFA_LIVE_URL` and `MARFA_LIVE_KEY` (a key with every owner permission, for a test instance)
/// to run the tests that make their own items and delete them for good. To run the deletes of a parent and its
/// children as well, name items made for the test: `MARFA_LIVE_PARENT`, and its children in `MARFA_LIVE_CHILDREN`,
/// separated by commas. Naming 19 or more other items in `MARFA_LIVE_FILLERS` runs the delete of all of them at once
/// instead, so the children fall in a later group than their parent. Those tests delete the named items for good.
/// `xcodebuild` passes a variable to the tests when its name starts with `TEST_RUNNER_`.
struct Live {
    let url: URL
    let key: String
    let parent: String?
    let children: [String]
    let fillers: [String]

    init?() {
        let environment = ProcessInfo.processInfo.environment
        guard let address = environment["MARFA_LIVE_URL"], let url = URL(string: address),
            let key = environment["MARFA_LIVE_KEY"], !key.isEmpty
        else { return nil }
        self.url = url
        self.key = key
        parent = environment["MARFA_LIVE_PARENT"].flatMap { $0.isEmpty ? nil : $0 }
        children = (environment["MARFA_LIVE_CHILDREN"] ?? "").split(separator: ",").map(String.init)
        fillers = (environment["MARFA_LIVE_FILLERS"] ?? "").split(separator: ",").map(String.init)
    }

    static var isConfigured: Bool { Live() != nil }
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

    @concurrent func sendNow() async -> SyncCounts {
        count.withLock { $0 += 1 }
        return await driver.sendNow()
    }

    var counts: SyncCounts { driver.counts }
    func countChanges() -> AsyncStream<SyncCounts> { driver.countChanges() }
    @concurrent func catchUpNow() async -> Date? { await driver.catchUpNow() }
}

@Suite(.enabled(if: Live.isConfigured), .serialized)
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
        if !made.isEmpty { _ = await backend.purge(await backend.purgePlan(of: made)) }
        await counting.driver.close()
        if let failure { throw failure }
    }

    private static let liveTypes = ["core.collection", "core.file"]

    private func exercise(
        _ live: Live, _ copy: WorkingCopy, _ backend: MarfaShellBackend, _ counting: CountingKeeper, folder: URL,
        made: inout [String]
    ) async throws {
        let tag = "s316-live-\(UUID().uuidString.prefix(8).lowercased())"

        let id = try await backend.createItem(type: "core.note", tier: .feed)
        made.append(id)
        #expect(try await live.serverHolds(id) { $0.tier == .feed })

        #expect(await backend.apply(.setTier(.library), to: [id]).isComplete)
        #expect(try await live.serverHolds(id) { $0.tier == .library })
        #expect(await backend.apply(.addTag(tag), to: [id]).isComplete)
        #expect(try await live.serverHolds(id) { $0.tags.contains(tag) })
        #expect(await backend.apply(.removeTag(tag), to: [id]).isComplete)
        #expect(try await live.serverHolds(id) { !$0.tags.contains(tag) })
        #expect(await backend.apply(.archive, to: [id]).isComplete)
        #expect(try await live.serverHolds(id) { $0.state == .archived })
        #expect(await backend.apply(.unarchive, to: [id]).isComplete)
        #expect(try await live.serverHolds(id) { $0.state == .active })
        #expect(await backend.apply(.moveToBin, to: [id]).isComplete)
        #expect(try await live.serverHolds(id) { $0.state == .trashed })
        #expect(await backend.apply(.restore, to: [id]).isComplete)
        #expect(try await live.serverHolds(id) { $0.state == .active })

        let file = folder.appending(path: "\(tag).txt")
        try Data("A file the live test adds and deletes.".utf8).write(to: file)
        let fileID = try await backend.addFile(file)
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

        let plan = await backend.purgePlan(of: made)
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

        let plan = await backend.purgePlan(of: live.children + [parent])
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

        let plan = await backend.purgePlan(of: named)
        #expect(plan.refused.map(\.reason) == [])
        let purged = await backend.purge(plan)
        #expect(purged.failures.map(\.reason) == [])
        await keeper.driver.close()
    }
}
