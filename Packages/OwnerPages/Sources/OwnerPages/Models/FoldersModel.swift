import Foundation
import Marfa
import MarfaAPI
import Observation

/// What the owner's pages need of the folders this Mac keeps in step with the Marfa.
///
/// ``SyncedFolders`` meets it with the package's `Folders` and the working copy.
protocol OwnerFolders: Sendable {
    func list() async throws -> [ListedFolder]
    /// Takes the folder off this Mac only, leaving its files as plain files.
    func remove(_ directory: URL) async throws -> FolderRemoval
    /// Revokes the folder in the Marfa, so no device keeps it in step any more.
    func revoke(folder id: String) async throws
}

/// One synced folder: where it is on this Mac and which folder of the Marfa it follows.
struct SyncedFolder: Hashable, Sendable, Identifiable {
    let listed: ListedFolder

    var id: String { listed.directory.path(percentEncoded: false) }
    var directory: URL { listed.directory }
}

/// The folders this Mac keeps in step with the Marfa: the list, pausing and resuming, and the two ways to stop one.
///
/// ``stopEverywhere(_:)`` revokes the folder in the Marfa, as the server does, so no device keeps it in step any more.
/// ``removeFromThisMac(_:)`` takes it off this Mac only and leaves its files as plain files; writes still waiting to be sent
/// hold it back, and ``lastRemoval`` says which files hold changes the Marfa never received.
@MainActor @Observable
final class FoldersModel {
    private(set) var load: OwnerLoad = .notLoaded
    private(set) var folders: [SyncedFolder] = []
    private(set) var problem: OwnerFailure?
    private(set) var lastRemoval: FolderRemoval?

    private let context: OwnerContext
    private let source: any OwnerFolders

    init(context: OwnerContext, source: any OwnerFolders) {
        self.context = context
        self.source = source
    }

    func reload() async {
        if folders.isEmpty { load = .loading }
        let result = await context.callAny { _ in try await source.list() }
        switch result {
        case .success(let listed):
            folders = listed.map { SyncedFolder(listed: $0) }.sorted { $0.id < $1.id }
            load = .loaded
        case .failure(let failure):
            load = .failed(failure)
        }
    }

    /// Revokes the folder in the Marfa, so no device keeps it in step any more.
    ///
    /// Its items and where they were placed stay.
    ///
    /// It answers whether the Marfa revoked it.
    @discardableResult
    func stopEverywhere(_ folder: SyncedFolder) async -> Bool {
        problem = nil
        let id = folder.listed.folderId
        switch await context.callAny({ _ in try await source.revoke(folder: id) }) {
        case .success:
            await reload()
            return true
        case .failure(let failure):
            problem = failure
            await context.askForMore(failure)
            return false
        }
    }

    /// Takes the folder off this Mac only.
    ///
    /// It stays in the Marfa, and other devices keep it in step.
    ///
    /// It answers whether the folder came off this Mac.
    @discardableResult
    func removeFromThisMac(_ folder: SyncedFolder) async -> Bool {
        problem = nil
        lastRemoval = nil
        let directory = folder.directory
        let result = await context.callAny { _ in try await source.remove(directory) }
        switch result {
        case .success(let removal):
            lastRemoval = removal
            await reload()
            return removal.removed
        case .failure(let failure):
            problem = failure
            return false
        }
    }
}
