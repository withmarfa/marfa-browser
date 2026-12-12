import Foundation
import Marfa
import MarfaAPI
import Observation

/// Where the Marfa keeps its files, and the files nothing uses.
@MainActor @Observable
final class FileStoresModel {
    private(set) var load: OwnerLoad = .notLoaded
    private(set) var stores: BlobStores?
    private(set) var orphans: [BlobOrphan] = []
    private(set) var usage: StorageUsage?
    /// Why the unused files could not be read, which the Unused Files section says.
    private(set) var orphansProblem: OwnerFailure?
    /// Why the usage could not be read, which the Usage section says.
    private(set) var usageProblem: OwnerFailure?

    private let context: OwnerContext

    init(context: OwnerContext) {
        self.context = context
    }

    /// Reading where files are kept, the files nothing uses and the usage needs `instance.read`.
    var allowance: OwnerAllowance { context.allowance(of: .instanceRead) }
    var canManage: Bool { allowance.isAllowed }

    func reload() async {
        orphansProblem = nil
        usageProblem = nil
        guard canManage else { return }
        if stores == nil { load = .loading }
        switch await context.call({ server throws(MarfaError) in try await server.blobStores() }) {
        case .success(let read):
            stores = read
            load = .loaded
        case .failure(let failure):
            load = .failed(failure)
        }
        switch await context.call({ server throws(MarfaError) in try await server.blobOrphans() }) {
        case .success(let read): orphans = read
        case .failure(let failure): orphansProblem = failure
        }
        switch await context.call({ server throws(MarfaError) in try await server.storageUsage() }) {
        case .success(let read): usage = read
        case .failure(let failure): usageProblem = failure
        }
    }
}
