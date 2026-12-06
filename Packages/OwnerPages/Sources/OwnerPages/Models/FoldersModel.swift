import Foundation
import Marfa
import MarfaAPI
import Observation

/// What the owner's pages need of the folders this Mac keeps in step with the Marfa.
///
/// ``SyncedFolders`` meets it with the package's `Folders` and the working copy.
public protocol OwnerFolders: Sendable {
    func list() async throws -> [ListedFolder]
    func pause(_ directory: URL) async throws -> Bool
    func resume(_ directory: URL) async throws -> Bool
    /// Takes the folder off this Mac only, leaving its files as plain files.
    func remove(_ directory: URL) async throws -> FolderRemoval
    /// Revokes the folder in the Marfa, so no device keeps it in step any more.
    func revoke(folder id: String) async throws
}

/// The folders this Mac keeps, through the package: the Mac's registry from `Folders`, and the revoke from the working
/// copy, which sends it to the Marfa.
public struct SyncedFolders: OwnerFolders {
    private let folders: Folders
    private let copy: WorkingCopy

    public init(folders: Folders, copy: WorkingCopy) {
        self.folders = folders
        self.copy = copy
    }

    public func list() async throws -> [ListedFolder] { try await folders.list() }
    public func pause(_ directory: URL) async throws -> Bool { try await folders.pause(directory) }
    public func resume(_ directory: URL) async throws -> Bool { try await folders.resume(directory) }
    public func remove(_ directory: URL) async throws -> FolderRemoval { try await folders.remove(directory) }
    public func revoke(folder id: String) async throws { _ = try await copy.revokeFolder(id) }
}

/// One synced folder: where it is on this Mac and which folder of the Marfa it follows.
public struct SyncedFolder: Hashable, Sendable, Identifiable {
    public let listed: ListedFolder
    /// The folder's name in the Marfa, where the credential may read it.
    public let title: String?

    public var id: String { listed.directory.path(percentEncoded: false) }
    public var directory: URL { listed.directory }
    public var isPaused: Bool { listed.syncPaused }
}

/// The folders this Mac keeps in step with the Marfa: the list, pausing and resuming, and the two ways to stop one.
///
/// ``stopEverywhere(_:)`` revokes the folder in the Marfa, as the server does, so no device keeps it in step any more.
/// ``removeFromThisMac(_:)`` takes it off this Mac only and leaves its files as plain files; writes still waiting to be sent
/// hold it back, and ``lastRemoval`` says which files hold changes the Marfa never received.
@MainActor @Observable
public final class FoldersModel {
    public private(set) var load: OwnerLoad = .notLoaded
    public private(set) var folders: [SyncedFolder] = []
    public private(set) var problem: OwnerFailure?
    public private(set) var lastRemoval: FolderRemoval?

    private let context: OwnerContext
    private let source: any OwnerFolders

    public init(context: OwnerContext, source: any OwnerFolders) {
        self.context = context
        self.source = source
    }

    public func reload() async {
        if folders.isEmpty { load = .loading }
        let result = await context.callAny { _ in try await source.list() }
        switch result {
        case .success(let listed):
            var titles: [String: String] = [:]
            if case .success(let overview) = await context.call({ server throws(MarfaError) in
                try await server.overview()
            }) {
                titles = Dictionary(overview.folders.map { ($0.id, $0.title) }, uniquingKeysWith: { first, _ in first })
            }
            folders = listed.map { SyncedFolder(listed: $0, title: titles[$0.folderId]) }
                .sorted { $0.id < $1.id }
            load = .loaded
        case .failure(let failure):
            load = .failed(failure)
        }
    }

    @discardableResult
    public func setPaused(_ paused: Bool, for folder: SyncedFolder) async -> Bool {
        problem = nil
        let directory = folder.directory
        let result = await context.callAny { _ in
            paused ? try await source.pause(directory) : try await source.resume(directory)
        }
        switch result {
        case .success:
            await reload()
            return true
        case .failure(let failure):
            problem = failure
            return false
        }
    }

    /// Revokes the folder in the Marfa, so no device keeps it in step any more.
    ///
    /// Its items and where they were placed stay.
    ///
    /// It answers whether the Marfa revoked it.
    @discardableResult
    public func stopEverywhere(_ folder: SyncedFolder) async -> Bool {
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
    public func removeFromThisMac(_ folder: SyncedFolder) async -> Bool {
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

/// The page for this Mac's own settings: what stays on this Mac and does not belong to the Marfa.
///
/// Another piece fills it, and until then the page shows that nothing is here yet.
@MainActor @Observable
public final class ThisMacModel {
    public init() {}
    public var isEmpty: Bool { true }
}
