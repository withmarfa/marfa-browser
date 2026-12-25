import Foundation
import Marfa
import MarfaAPI
import Synchronization
import Testing

@testable import OwnerPages

/// Folders this Mac keeps, which records what it was asked to do.
private final class Kept: OwnerFolders {
    enum Call: Hashable {
        case remove(String)
    }

    private let calls = Mutex<[Call]>([])
    private let listed: [ListedFolder]
    private let stopped: StoppedFolder?

    init(_ listed: [ListedFolder], stopped: StoppedFolder? = nil) {
        self.listed = listed
        self.stopped = stopped
    }

    var asked: [Call] { calls.withLock { $0 } }

    func list() async throws -> [ListedFolder] { listed }
    func remove(_ directory: URL) async throws -> StoppedFolder {
        calls.withLock { $0.append(.remove(directory.lastPathComponent)) }
        guard let stopped else { throw MarfaError.invalid(message: "not removed in this test") }
        return stopped
    }
}

@Suite(.timeLimit(.minutes(1)))
@MainActor
struct FoldersModelTests {
    private let notes = ListedFolder(
        directory: URL(filePath: "/tmp/Notes", directoryHint: .isDirectory), folderId: "f-1")

    private func model(_ kept: Kept, _ scripted: ScriptedMarfa) throws -> FoldersModel {
        FoldersModel(
            context: OwnerContext(server: try scripted.server(), grants: FixedGrants.everything), source: kept)
    }

    @Test func removingFromThisMacOnlyTakesItOffThisMac() async throws {
        let scripted = try await ScriptedMarfa.start { _ in .refusal(404, "not_found") }
        defer { scripted.stop() }
        let kept = Kept([notes])
        let folders = try model(kept, scripted)
        await folders.reload()
        let folder = try #require(folders.folders.first)

        await folders.removeFromThisMac(folder)

        #expect(kept.asked == [.remove("Notes")])
        #expect(folders.stopped == nil)
        #expect(folders.problem != nil)
    }

    /// The Marfa may go on listing this Mac's copy however the folder came off, and nothing here asks it again.
    @Test(arguments: [
        (true, 0, "Stopped. Its files stay where they are."),
        (true, 1, "Stopped. 1 change did not reach your Marfa."),
        (true, 3, "Stopped. 3 changes did not reach your Marfa."),
        (false, 0, "Stopped. This Mac no longer lists the folder, and nothing was deleted."),
    ])
    func aStoppedFolderSaysWhatWasDoneAndTheCopyTheMarfaMayStillList(
        removed: Bool, unsent: Int, message: String
    ) async throws {
        let scripted = try await ScriptedMarfa.start { _ in .refusal(404, "not_found") }
        defer { scripted.stop() }
        let copy = StoppedFolder.Copy(folder: "f-1", id: "c-1")
        let folders = try model(
            Kept([notes], stopped: StoppedFolder(removed: removed, unsent: unsent, listedCopy: copy)), scripted)
        await folders.reload()

        await folders.removeFromThisMac(try #require(folders.folders.first))

        let stopped = try #require(folders.stopped)
        #expect(stopped.message == message)
        #expect(stopped.listedCopy == copy)
        #expect(
            Words.foldersCopyListed(folder: copy.folder, copy: copy.id)
                == "Your Marfa may still list this Mac’s copy of the folder. The command marfa folders withdraw f-1 c-1 "
                + "takes it off the list.")
    }
}
