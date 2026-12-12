import Foundation
import Marfa
import MarfaAPI
import Observation

/// What the owner's pages need of the folders this Mac keeps in step with the Marfa.
public protocol OwnerFolders: Sendable {
    func list() async throws -> [ListedFolder]
    /// Takes the folder off this Mac only, leaving its files as plain files.
    func remove(_ directory: URL) async throws -> FolderRemoval
    /// Stops the folder `folderID` for every computer, leaving its items and files in place.
    func revoke(_ folderID: String) async throws
}

/// One synced folder: where it is on this Mac and which folder of the Marfa it follows.
struct SyncedFolder: Hashable, Sendable, Identifiable {
    let listed: ListedFolder

    var id: String { listed.directory.path(percentEncoded: false) }
    var directory: URL { listed.directory }
}

/// The folders this Mac keeps in step with the Marfa: the list, and stopping one, on this Mac or for every computer.
///
/// ``removeFromThisMac(_:)`` takes the folder off this Mac only and leaves its files as plain files; writes still waiting to be sent
/// hold it back, and ``lastRemoval`` says which files hold changes the Marfa never received. ``stopEverywhere(_:)`` stops the
/// folder in the Marfa, so no computer follows it, and its items and files stay.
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

    /// Stops the folder for every computer, in the Marfa.
    ///
    /// It answers whether the Marfa stopped it.
    @discardableResult
    func stopEverywhere(_ folder: SyncedFolder) async -> Bool {
        problem = nil
        lastRemoval = nil
        let folderID = folder.listed.folderId
        let result = await context.callAny { _ in try await source.revoke(folderID) }
        switch result {
        case .success:
            await reload()
            return true
        case .failure(let failure):
            problem = failure
            return false
        }
    }
}
