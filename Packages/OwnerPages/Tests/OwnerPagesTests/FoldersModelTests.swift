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
        case revoke(String)
    }

    private let calls = Mutex<[Call]>([])
    private let listed: [ListedFolder]
    private let revokeRefusal: MarfaError?

    init(_ listed: [ListedFolder], revokeRefusal: MarfaError? = nil) {
        self.listed = listed
        self.revokeRefusal = revokeRefusal
    }

    var asked: [Call] { calls.withLock { $0 } }

    func list() async throws -> [ListedFolder] { listed }
    func remove(_ directory: URL) async throws -> FolderRemoval {
        calls.withLock { $0.append(.remove(directory.lastPathComponent)) }
        throw MarfaError.invalid(message: "not removed in this test")
    }
    func revoke(_ folderID: String) async throws {
        calls.withLock { $0.append(.revoke(folderID)) }
        if let revokeRefusal { throw revokeRefusal }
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

        _ = await folders.removeFromThisMac(folder)

        #expect(kept.asked == [.remove("Notes")])
    }

    @Test func stoppingEverywhereSendsTheRevokeForThatFolderAndNothingOnThisMac() async throws {
        let scripted = try await ScriptedMarfa.start { _ in .refusal(404, "not_found") }
        defer { scripted.stop() }
        let kept = Kept([notes])
        let folders = try model(kept, scripted)
        await folders.reload()
        let folder = try #require(folders.folders.first)

        let stopped = await folders.stopEverywhere(folder)

        #expect(stopped)
        #expect(folders.problem == nil)
        #expect(kept.asked == [.revoke("f-1")])
    }

    @Test func aRefusedStopEverywhereSaysWhyAndLeavesTheFolderInPlace() async throws {
        let scripted = try await ScriptedMarfa.start { _ in .refusal(404, "not_found") }
        defer { scripted.stop() }
        let kept = Kept([notes], revokeRefusal: MarfaError.invalid(message: "the folder is busy"))
        let folders = try model(kept, scripted)
        await folders.reload()
        let folder = try #require(folders.folders.first)

        let stopped = await folders.stopEverywhere(folder)

        #expect(!stopped)
        #expect(folders.problem != nil)
        #expect(kept.asked == [.revoke("f-1")])
        #expect(folders.folders.count == 1)
    }
}
