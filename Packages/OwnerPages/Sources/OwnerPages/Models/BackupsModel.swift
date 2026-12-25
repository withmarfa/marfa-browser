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
    /// Whether the Marfa answered that it has nowhere to put backups, which the page trusts over the settings it read.
    private(set) var hasNoDestination = false
    /// Why the last act was not done.
    private(set) var problem: OwnerFailure?
    /// The act ``problem`` belongs to, so the page says why under the row or section acted on.
    private(set) var problemAct: BackupsWork?
    /// What the last Back Up Now did.
    private(set) var lastRun: BackupRun?
    /// What the last restore added, until the owner closes it.
    private(set) var restored: RestoreReport?
    /// The size of the archive last exported, and where it went.
    private(set) var exported: (file: URL, bytes: Int64)?
    /// The archive last exported that was not saved where the owner chose, because it lacks files' contents or could not
    /// be checked.
    private(set) var keptApart: ArchiveKeptApart?
    private(set) var work: BackupsWork?

    private let context: OwnerContext

    init(context: OwnerContext) {
        self.context = context
    }

    var allowance: OwnerAllowance { context.allowance(of: .backupsManage) }
    var canManage: Bool { allowance.isAllowed }

    /// Why `act` was not done, if it was the last act.
    func problem(of act: BackupsWork) -> OwnerFailure? { problemAct == act ? problem : nil }

    /// Whether another Marfa took `backup`, such as the one this Marfa replaced; `false` while this Marfa's ID is not known.
    func isFromAnotherMarfa(_ backup: BackupSummary) -> Bool {
        guard let instance = context.instanceID else { return false }
        return backup.instanceID.lowercased() != instance.lowercased()
    }

    private func begin(_ act: BackupsWork) {
        problem = nil
        problemAct = nil
        work = act
    }

    private func fail(_ failure: OwnerFailure, in act: BackupsWork) {
        problem = failure
        problemAct = act
    }

    func reload() async {
        guard canManage else { return }
        if backups.isEmpty, load != .loaded { load = .loading }
        switch await context.call({ server throws(MarfaError) in try await server.backups() }) {
        case .success(let read):
            backups = read.sorted { $0.createdAt > $1.createdAt }
            hasNoDestination = false
            load = .loaded
        case .failure(.refused(.noBackupDestination)):
            hasNoDestination = true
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
        begin(.backingUp)
        defer { work = nil }
        let instance = context.instanceID
        switch await context.call({ server throws(MarfaError) in try await server.runBackup(expecting: instance) }) {
        case .success(let run):
            lastRun = run
            await reload()
        case .failure(let failure):
            fail(failure, in: .backingUp)
            await context.askForMore(failure)
        }
    }

    /// Restores `backup`, which the owner chose and agreed to.
    ///
    /// The owner confirms it is them first, through `session`. If they do not, nothing is sent. A refused restore leaves
    /// what the page shows as it was and says why.
    func restore(_ backup: BackupSummary, confirmingWith session: WebAuthenticationSession?) async {
        guard canManage, work == nil else { return }
        let act = BackupsWork.restoring(backup.name)
        begin(act)
        defer { work = nil }
        if let failure = await context.confirmItsYou(using: session) {
            fail(failure, in: act)
            return
        }
        let instance = context.instanceID
        switch await context.call({ server throws(MarfaError) in
            try await server.restoreBackup(backup, expecting: instance)
        }) {
        case .success(let report):
            restored = report
        case .failure(let failure):
            fail(failure, in: act)
            await context.askForMore(failure)
        }
    }

    /// Writes the whole Marfa, in every state and with its files, as one archive in `file`.
    ///
    /// The file is replaced only once all of the archive arrived. A large Marfa takes a while, so the wait between bytes
    /// is as long as a restore's.
    func exportArchive(to file: URL) async {
        guard work == nil else { return }
        begin(.exporting)
        exported = nil
        keptApart = nil
        defer { work = nil }
        switch await context.call({ server throws(MarfaError) in
            try await server.exportArchive(to: file, filter: ArchiveFilter(state: .any), timeout: Self.archiveTimeout)
        }) {
        case .success(let made):
            keptApart = ArchiveKeptApart(made.files, wanted: file, keptAt: made.savedAt)
            if keptApart == nil { exported = (made.savedAt, made.byteCount) }
        case .failure(let failure): fail(failure, in: .exporting)
        }
    }

    /// Restores the archive in `file`, which the owner chose and agreed to, once they confirmed it is them.
    func restoreArchive(from file: URL, confirmingWith session: WebAuthenticationSession?) async {
        guard canManage, work == nil else { return }
        begin(.restoringArchive)
        defer { work = nil }
        if let failure = await context.confirmItsYou(using: session) {
            fail(failure, in: .restoringArchive)
            return
        }
        let instance = context.instanceID
        switch await context.call({ server throws(MarfaError) in
            try await server.restoreArchive(from: file, expecting: instance, timeout: Self.archiveTimeout)
        }) {
        case .success(let report):
            restored = report
        case .failure(let failure):
            fail(failure, in: .restoringArchive)
            await context.askForMore(failure)
        }
    }

    /// How long an export or an archive's restore waits between bytes, as long as a backup's restore waits.
    static let archiveTimeout: Duration = .seconds(1800)

    /// The owner read the restore's report.
    func closeReport() { restored = nil }

}

/// An exported archive the package did not save where the owner chose: it lacks the contents of some files, or its file
/// list could not be read, so it is not a whole backup.
struct ArchiveKeptApart: Equatable {
    /// Where the owner asked for it.
    let wanted: URL
    /// Where it is.
    let keptAt: URL
    /// How many files it lacks, or `nil` when that could not be read.
    let missing: Int?

    /// `nil` for an export the package saved where the owner chose.
    init?(_ files: ArchiveFileCheck, wanted: URL, keptAt: URL) {
        switch files {
        case .complete, .noFileList: return nil
        case .lacking(let files): missing = files.count
        case .unreadable: missing = nil
        }
        self.wanted = wanted
        self.keptAt = keptAt
    }
}

/// Where backups go, as far as the page knows: set, nowhere, or not known because the settings are not read.
enum BackupPlace: Hashable, Sendable {
    case set(BackupDestination)
    case nowhere
    /// Why the settings are not read, or `nil` while they are being read.
    case notKnown(OwnerFailure?)

    @MainActor static func of(_ settings: SettingsModel) -> BackupPlace {
        guard settings.listing != nil else {
            if let missing = settings.readAllowance.missing { return .notKnown(.notPermitted(missing.rawValue)) }
            return .notKnown(settings.load.failure)
        }
        return BackupDestination.of(settings).map(BackupPlace.set) ?? .nowhere
    }

    /// Whether Back Up Now may be tried: only settings that say nowhere hold it, since the Marfa refuses it then.
    var allowsBackUpNow: Bool { self != .nowhere }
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
