import Foundation
import Marfa
import MarfaAPI
import Observation

/// Backups and archives of the Marfa: take one, list them, restore one, and export or restore an archive file.
///
/// A restore changes the Marfa, so it is made only for a backup the owner chose and agreed to, and it answers what it did
/// and what it left for the owner to set again.
@MainActor @Observable
public final class BackupsModel {
    public private(set) var load: OwnerLoad = .notLoaded
    public private(set) var backups: [BackupSummary] = []
    public private(set) var problem: OwnerFailure?
    /// What the last backup did.
    public private(set) var lastRun: BackupRun?
    /// What the last restore did and left to set again.
    public private(set) var restored: RestoreReport?
    /// What the folder backups go to is now: the last time it was moved to a new one.
    public private(set) var adoption: BackupFolderAdoption?
    /// Which action is under way, so the page shows one at a time.
    public private(set) var working: Working?

    public enum Working: Hashable, Sendable {
        case backingUp, restoring, exporting, restoringArchive, adopting
    }

    private let context: OwnerContext

    public init(context: OwnerContext) {
        self.context = context
    }

    public var allowance: OwnerAllowance { context.allowance(of: .backupsManage) }
    public var canManage: Bool { allowance.isAllowed }

    /// The newest backups first.
    public var newestFirst: [BackupSummary] { backups.sorted { $0.createdAt > $1.createdAt } }

    public func reload() async {
        guard canManage else { return }
        if backups.isEmpty { load = .loading }
        switch await context.call({ server throws(MarfaError) in try await server.backups() }) {
        case .success(let read):
            backups = read
            load = .loaded
        case .failure(let failure):
            load = .failed(failure)
            await context.askForMore(failure)
        }
    }

    /// Takes a backup now.
    public func backUpNow() async {
        guard canManage, working == nil else { return }
        problem = nil
        working = .backingUp
        defer { working = nil }
        let instance = context.instanceID
        switch await context.call({ server throws(MarfaError) in try await server.runBackup(expecting: instance) }) {
        case .success(let run):
            lastRun = run
            await reload()
        case .failure(let failure): problem = failure
        }
    }

    /// Restores a backup the owner chose. `allowMissingFiles` goes on only when the owner agreed to restore without files the
    /// backup cannot find.
    public func restore(_ backup: BackupSummary, allowMissingFiles: Bool = false) async {
        guard canManage, working == nil else { return }
        problem = nil
        working = .restoring
        defer { working = nil }
        let instance = context.instanceID
        switch await context.call({ server throws(MarfaError) in
            try await server.restoreBackup(backup, allowMissingFiles: allowMissingFiles, expecting: instance)
        }) {
        case .success(let report): restored = report
        case .failure(let failure): problem = failure
        }
    }

    /// Writes the Marfa's items to `destination` as an archive or as lines of JSON, and answers how many bytes it wrote.
    @discardableResult
    public func export(
        to destination: URL, format: ArchiveFormat = .archive, filter: ArchiveFilter = ArchiveFilter(),
        includingFiles: Bool = true
    ) async -> Int64? {
        guard canManage, working == nil else { return nil }
        problem = nil
        working = .exporting
        defer { working = nil }
        switch await context.call({ server throws(MarfaError) in
            try await server.exportArchive(
                to: destination, format: format, filter: filter, includingFiles: includingFiles)
        }) {
        case .success(let bytes): return bytes
        case .failure(let failure):
            problem = failure
            return nil
        }
    }

    /// Restores an archive file the owner chose.
    public func restoreArchive(from file: URL) async {
        guard canManage, working == nil else { return }
        problem = nil
        working = .restoringArchive
        defer { working = nil }
        let instance = context.instanceID
        switch await context.call({ server throws(MarfaError) in
            try await server.restoreArchive(from: file, expecting: instance)
        }) {
        case .success(let report): restored = report
        case .failure(let failure): problem = failure
        }
    }

    private func adopt(expecting instance: String?) async -> Result<BackupFolderAdoption, OwnerFailure> {
        await context.call { server throws(MarfaError) in try await server.adoptBackupFolder(expecting: instance) }
    }

    /// Keeps backups in the folder the Marfa now points at, after the owner changed where they go.
    public func adoptBackupFolder() async {
        guard canManage, working == nil else { return }
        problem = nil
        working = .adopting
        defer { working = nil }
        let instance = context.instanceID
        let answer = await adopt(expecting: instance)
        switch answer {
        case .success(let adopted):
            adoption = adopted
            await reload()
        case .failure(let failure): problem = failure
        }
    }
}
