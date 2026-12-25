import Foundation
import Marfa
import MarfaAPI
import Observation

/// What the owner's pages need of the folders this Mac keeps in step with the Marfa.
public protocol OwnerFolders: Sendable {
    func list() async throws -> [ListedFolder]
    /// Takes the folder off this Mac, leaving its files as plain files, and asks the Marfa to drop this copy's status
    /// report.
    func remove(_ directory: URL) async throws -> StoppedFolder
}

/// What taking a folder off this Mac did, as the page tells it.
public struct StoppedFolder: Hashable, Sendable {
    /// What the Marfa calls one Mac's copy of a folder.
    struct Copy: Hashable {
        let folder: String
        let id: String
    }

    /// `false` where the directory no longer held the folder, so it only came off this Mac's list.
    let removed: Bool
    /// How many changes the Marfa never received.
    let unsent: Int
    /// This Mac's copy, where the Marfa may still list it.
    ///
    /// Nothing on this Mac asks the Marfa to drop it again.
    let listedCopy: Copy?

    init(removed: Bool = true, unsent: Int = 0, listedCopy: Copy? = nil) {
        self.removed = removed
        self.unsent = unsent
        self.listedCopy = listedCopy
    }

    public init(_ removal: FolderRemoval) {
        let copy: Copy? =
            if removal.reportKept != nil, let folder = removal.folderId, let id = removal.copy {
                Copy(folder: folder, id: id)
            } else {
                nil
            }
        self.init(removed: removal.removed, unsent: Int(removal.unsent), listedCopy: copy)
    }

    /// What stopping it did, for the person.
    var message: String {
        if !removed { return Words.foldersUnlisted.string }
        return unsent > 0 ? Words.unsentChanges(unsent) : Words.foldersStopped.string
    }
}

/// One synced folder: where it is on this Mac and which folder of the Marfa it follows.
struct SyncedFolder: Hashable, Sendable, Identifiable {
    let listed: ListedFolder

    var id: String { listed.directory.path(percentEncoded: false) }
    var directory: URL { listed.directory }
}

/// The folders this Mac keeps in step with the Marfa: the list, and stopping one on this Mac.
///
/// ``removeFromThisMac(_:)`` takes the folder off this Mac only and leaves its files as plain files. Writes still waiting
/// to be sent hold it back, and ``stopped`` says how many the Marfa never received.
@MainActor @Observable
final class FoldersModel {
    private(set) var load: OwnerLoad = .notLoaded
    private(set) var folders: [SyncedFolder] = []
    private(set) var problem: OwnerFailure?
    /// What the last stop did.
    private(set) var stopped: StoppedFolder?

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
    func removeFromThisMac(_ folder: SyncedFolder) async {
        problem = nil
        stopped = nil
        let directory = folder.directory
        let result = await context.callAny { _ in try await source.remove(directory) }
        switch result {
        case .success(let stopped):
            self.stopped = stopped
            await reload()
        case .failure(let failure):
            problem = failure
        }
    }
}
