import Foundation
import Marfa
import MarfaAPI
import Observation

/// Backups and archives of the Marfa: take one, list them, restore one, and export or restore an archive file.
///
/// A restore changes the Marfa, so it is made only for a backup the owner chose and agreed to, and it answers what it did
/// and what it left for the owner to set again.
@MainActor @Observable
final class BackupsModel {
    private(set) var load: OwnerLoad = .notLoaded
    private(set) var backups: [BackupSummary] = []
    private(set) var problem: OwnerFailure?
    /// What the last backup did.
    private(set) var lastRun: BackupRun?
    /// What the last restore did and left to set again.
    private(set) var restored: RestoreReport?
    /// What the folder backups go to is now: the last time it was moved to a new one.
    private(set) var adoption: BackupFolderAdoption?

    private let context: OwnerContext

    init(context: OwnerContext) {
        self.context = context
    }

    var allowance: OwnerAllowance { context.allowance(of: .backupsManage) }
    var canManage: Bool { allowance.isAllowed }

    func reload() async {
        guard canManage else { return }
        if backups.isEmpty { load = .loading }
        switch await context.call({ server throws(MarfaError) in try await server.backups() }) {
        case .success(let read):
            backups = read
            load = .loaded
        case .failure(let failure):
            load = .failed(failure)
        }
    }
}
