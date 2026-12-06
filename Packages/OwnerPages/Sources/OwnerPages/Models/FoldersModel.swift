import Foundation
import Marfa
import MarfaAPI
import Observation

/// What the owner's pages need of the folders this Mac keeps in step with the Marfa.
///
/// The package's `Folders` meets it.
public protocol OwnerFolders: Sendable {
    func list() async throws -> [ListedFolder]
    func pause(_ directory: URL) async throws -> Bool
    func resume(_ directory: URL) async throws -> Bool
    func remove(_ directory: URL) async throws -> FolderRemoval
}

extension Folders: OwnerFolders {}

/// One synced folder: where it is on this Mac and which folder of the Marfa it follows.
public struct SyncedFolder: Hashable, Sendable, Identifiable {
    public let listed: ListedFolder
    /// The folder's name in the Marfa, where the credential may read it.
    public let title: String?

    public var id: String { listed.directory.path(percentEncoded: false) }
    public var directory: URL { listed.directory }
    public var isPaused: Bool { listed.syncPaused }
}

/// The folders this Mac keeps in step with the Marfa: the list, pausing and resuming, and stopping one.
///
/// Stopping takes the folder off this Mac and leaves its files as plain files. Writes still waiting to be sent hold it back,
/// and ``lastRemoval`` says which files hold changes the Marfa never received.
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

    /// Stops keeping the folder in step.
    ///
    /// It answers whether the folder came off this Mac.
    @discardableResult
    public func stop(_ folder: SyncedFolder) async -> Bool {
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
