import AuthenticationServices
import Foundation
import Marfa
import MarfaAPI
import Observation
import SwiftUI

/// What the Backups page is doing now, which holds its other controls until it ends.
enum BackupsWork: Hashable, Sendable {
    case backingUp
    /// Restoring the backup with this name.
    case restoring(String)
    case exporting
    case restoringArchive
}

/// The Marfa's backups: the list, taking one now, restoring one, and moving the whole Marfa as an archive.
///
/// A restore is sent only for the backup or archive the owner chose and agreed to, and only once they confirmed it is them.
/// It adds what the Marfa lacks and changes nothing it holds; its report says what it added.
@MainActor @Observable
final class BackupsModel {
    private(set) var load: OwnerLoad = .notLoaded
    private(set) var backups: [BackupSummary] = []
    /// Why the last act was not done.
    private(set) var problem: OwnerFailure?
    /// What the last Back Up Now did.
    private(set) var lastRun: BackupRun?
    /// What the last restore added, until the owner closes it.
    private(set) var restored: RestoreReport?
    /// The size of the archive last exported, and where it went.
    private(set) var exported: (file: URL, bytes: Int64)?
    private(set) var work: BackupsWork?

    private let context: OwnerContext

    init(context: OwnerContext) {
        self.context = context
    }

    var allowance: OwnerAllowance { context.allowance(of: .backupsManage) }
    var canManage: Bool { allowance.isAllowed }

    func reload() async {
        guard canManage else { return }
        if backups.isEmpty, load != .loaded { load = .loading }
        switch await context.call({ server throws(MarfaError) in try await server.backups() }) {
        case .success(let read):
            backups = read.sorted { $0.createdAt > $1.createdAt }
            load = .loaded
        case .failure(.refused(.noBackupDestination)):
            // A Marfa with nowhere to put backups holds none; the page says where to set one.
            backups = []
            load = .loaded
        case .failure(let failure):
            load = .failed(failure)
        }
    }

    /// Takes a backup now, and reads the list again so the new one shows.
    func backUpNow() async {
        guard canManage, work == nil else { return }
        problem = nil
        work = .backingUp
        defer { work = nil }
        let instance = context.instanceID
        switch await context.call({ server throws(MarfaError) in try await server.runBackup(expecting: instance) }) {
        case .success(let run):
            lastRun = run
            await reload()
        case .failure(let failure):
            problem = failure
            await context.askForMore(failure)
        }
    }

    /// Restores `backup`, which the owner chose and agreed to.
    ///
    /// The owner confirms it is them first, through `session`. If they do not, nothing is sent. A refused restore leaves
    /// what the page shows as it was and says why.
    func restore(_ backup: BackupSummary, confirmingWith session: WebAuthenticationSession?) async {
        guard canManage, work == nil else { return }
        problem = nil
        work = .restoring(backup.name)
        defer { work = nil }
        if let failure = await context.confirmItsYou(using: session) {
            problem = failure
            return
        }
        let instance = context.instanceID
        switch await context.call({ server throws(MarfaError) in
            try await server.restoreBackup(backup, expecting: instance)
        }) {
        case .success(let report):
            restored = report
        case .failure(let failure):
            problem = failure
            await context.askForMore(failure)
        }
    }

    /// Writes the whole Marfa, in every state and with its files, as one archive in `file`.
    ///
    /// The file is replaced only once all of the archive arrived.
    func exportArchive(to file: URL) async {
        guard work == nil else { return }
        problem = nil
        exported = nil
        work = .exporting
        defer { work = nil }
        switch await context.call({ server throws(MarfaError) in
            try await server.exportArchive(to: file, filter: ArchiveFilter(state: .any))
        }) {
        case .success(let bytes): exported = (file, bytes)
        case .failure(let failure): problem = failure
        }
    }

    /// Restores the archive in `file`, which the owner chose and agreed to, once they confirmed it is them.
    func restoreArchive(from file: URL, confirmingWith session: WebAuthenticationSession?) async {
        guard canManage, work == nil else { return }
        problem = nil
        work = .restoringArchive
        defer { work = nil }
        if let failure = await context.confirmItsYou(using: session) {
            problem = failure
            return
        }
        let instance = context.instanceID
        switch await context.call({ server throws(MarfaError) in
            try await server.restoreArchive(from: file, expecting: instance)
        }) {
        case .success(let report):
            restored = report
        case .failure(let failure):
            problem = failure
            await context.askForMore(failure)
        }
    }

    /// The owner read the restore's report.
    func closeReport() { restored = nil }

    /// The owner read why an act was not done.
    func clearProblem() { problem = nil }
}

/// Where the Marfa puts its backups, as its settings say: a folder on its own computer, or an object store's bucket.
enum BackupDestination: Hashable, Sendable {
    case folder(String)
    case bucket(String)

    /// The place the settings name, or `nil` while none is set.
    ///
    /// A folder is named first: the Marfa uses one place, and the docs set one.
    @MainActor static func of(_ settings: SettingsModel) -> BackupDestination? {
        if let path = text(settings, "backup_path") { return .folder(path) }
        if let bucket = text(settings, "object_store_bucket") { return .bucket(bucket) }
        return nil
    }

    @MainActor private static func text(_ settings: SettingsModel, _ key: String) -> String? {
        guard case .string(let value) = settings.entry(key)?.value, !value.isEmpty else { return nil }
        return value
    }

    /// How often the Marfa backs up, in seconds, with `0` for never; `nil` until the settings are read.
    @MainActor static func interval(_ settings: SettingsModel) -> Int? {
        guard case .integer(let seconds) = settings.entry("backup_interval_seconds")?.value else { return nil }
        return Int(seconds)
    }

    /// The intervals the pop-up offers: every hour, six hours and day, and never.
    static let intervals = [3600, 21_600, 86_400, 0]
}
