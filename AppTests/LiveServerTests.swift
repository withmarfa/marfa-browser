import BrowserShell
import Foundation
import Marfa
import Testing

/// A Marfa to run the server-only calls against, named by the environment.
///
/// The package's fake copy cannot preview a delete, trash or purge, so these calls are proven only against a server.
/// Set `MARFA_LIVE_URL` and `MARFA_LIVE_KEY` (a key with every owner permission, for a test instance), and name items
/// made for the test: `MARFA_LIVE_PARENT`, and its children in `MARFA_LIVE_CHILDREN`, separated by commas. Naming 19 or
/// more other items in `MARFA_LIVE_FILLERS` runs the delete of all of them at once instead, so the children fall in a
/// later group than their parent. The test deletes them for good. `xcodebuild` passes a variable to the tests when its
/// name starts with `TEST_RUNNER_`.
nonisolated struct Live {
    let url: URL
    let key: String
    let parent: String
    let children: [String]
    let fillers: [String]

    init?() {
        let environment = ProcessInfo.processInfo.environment
        guard let address = environment["MARFA_LIVE_URL"], let url = URL(string: address),
            let key = environment["MARFA_LIVE_KEY"], !key.isEmpty,
            let parent = environment["MARFA_LIVE_PARENT"], !parent.isEmpty
        else { return nil }
        self.url = url
        self.key = key
        self.parent = parent
        children = (environment["MARFA_LIVE_CHILDREN"] ?? "").split(separator: ",").map(String.init)
        fillers = (environment["MARFA_LIVE_FILLERS"] ?? "").split(separator: ",").map(String.init)
    }

    static var isConfigured: Bool { Live() != nil }
    static var namesOneParent: Bool { Live()?.fillers.isEmpty == true }
    static var namesManyItems: Bool { Live()?.fillers.isEmpty == false }

    /// Opens a copy that is never filled, so it holds none of the items, and the adapter over it.
    @MainActor func backend(in folder: URL) async throws -> (WorkingCopy, MarfaShellBackend) {
        let server = try Server(url: url, key: key)
        let copy = try await WorkingCopy.open(store: folder.appending(path: "store"), server: server)
        return (copy, MarfaShellBackend(instanceID: "live", address: url, copy: copy))
    }

    /// A folder of its own for a copy, because the copy keeps a lock file beside its store.
    static func folder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: "marfa-browser-live-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }
}

@Suite(.enabled(if: Live.isConfigured))
struct LiveServerTests {
    /// The copy holds none of the items, so the purge can only succeed from the version the server's bin gives.
    @Test(.enabled(if: Live.namesOneParent))
    func aDeleteIsPreviewedTrashedAndPurgedForItemsTheCopyDoesNotHold() async throws {
        let live = try #require(Live())
        let folder = try Live.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let (copy, backend) = try await live.backend(in: folder)

        let preview = try await backend.deletePreview(of: [live.parent]) { _ in }
        #expect(preview.named == [live.parent])
        #expect(Set(preview.taken.map(\.id)) == Set(live.children))
        #expect(preview.othersCount == live.children.count)
        #expect(preview.takenIsWhole)
        #expect(preview.countIsExact)

        let deleted = await backend.delete(preview) { _ in }
        #expect(deleted.failures.map(\.reason) == [])

        let plan = await backend.purgePlan(of: live.children + [live.parent])
        #expect(plan.refused.map(\.reason) == [])
        let purged = await backend.purge(plan)
        #expect(purged.failures.map(\.reason) == [])
        await copy.close()
    }

    /// The parent is named in the first group and its children in a later one, which the first group's trash takes.
    @Test(.enabled(if: Live.namesManyItems))
    func aDeleteOfManyItemsWithAParentAndItsChildrenInDifferentGroupsTakesThemAll() async throws {
        let live = try #require(Live())
        let folder = try Live.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let (copy, backend) = try await live.backend(in: folder)
        let named = [live.parent] + live.fillers + live.children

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
        await copy.close()
    }
}
