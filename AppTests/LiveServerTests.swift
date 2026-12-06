import BrowserShell
import Foundation
import Marfa
import Testing

/// A Marfa to run the server-only calls against, named by the environment.
///
/// The package's fake copy cannot preview a delete, trash or purge, so these calls are proven only against a server.
/// Set `MARFA_LIVE_URL` and `MARFA_LIVE_KEY` (a key with every owner permission, for a test instance), and name items
/// made for the test: `MARFA_LIVE_PARENT`, and its children in `MARFA_LIVE_CHILDREN`, separated by commas. The test
/// deletes them for good. `xcodebuild` passes a variable to the tests when its name starts with `TEST_RUNNER_`.
nonisolated struct Live {
    let url: URL
    let key: String
    let parent: String
    let children: [String]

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
    }

    static var isConfigured: Bool { Live() != nil }
}

@Suite(.enabled(if: Live.isConfigured))
struct LiveServerTests {
    /// The copy is opened empty and never filled, so it holds none of the items: the purge can only succeed from the
    /// version the server's bin gives.
    @Test func aDeleteIsPreviewedTrashedAndPurgedForItemsTheCopyDoesNotHold() async throws {
        let live = try #require(Live())
        // The copy keeps a lock file beside its store, so the store has a folder of its own to remove afterwards.
        let folder = FileManager.default.temporaryDirectory.appending(path: "marfa-browser-live-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let server = try Server(url: live.url, key: live.key)
        let copy = try await WorkingCopy.open(store: folder.appending(path: "store"), server: server)
        let backend = MarfaShellBackend(instanceID: "live", address: live.url, copy: copy)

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
}
