import Foundation
import Marfa
import MarfaAPI
import Observation

/// What the last scan for files nothing uses found, for the whole list.
struct UnusedFiles: Equatable {
    let count: Int
    let bytes: Int64
    /// When the scan finished, or `nil` when the last scan did not succeed.
    let foundAt: Date?
}

/// Where the Marfa keeps its files, and the files nothing uses.
@MainActor @Observable
final class FileStoresModel {
    private(set) var load: OwnerLoad = .notLoaded
    private(set) var stores: BlobStores?
    private(set) var unused: UnusedFiles?
    private(set) var usage: StorageUsage?
    /// Why the unused files could not be read, which the Unused Files section says.
    private(set) var orphansProblem: OwnerFailure?
    /// Why the usage could not be read, which the Usage section says.
    private(set) var usageProblem: OwnerFailure?

    private let context: OwnerContext

    init(context: OwnerContext) {
        self.context = context
    }

    /// Whether a scan finished and found nothing; a scan that failed or never ran is not a clean one.
    var noUnusedFiles: Bool {
        guard let unused else { return false }
        return unused.count == 0 && unused.foundAt != nil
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
        switch await context.call({ server throws(MarfaError) in try await server.blobOrphans(limit: 1) }) {
        case .success(let page):
            unused = UnusedFiles(count: page.count, bytes: page.size, foundAt: page.foundAt)
        case .failure(let failure): orphansProblem = failure
        }
        switch await context.call({ server throws(MarfaError) in try await server.storageUsage() }) {
        case .success(let read): usage = read
        case .failure(let failure): usageProblem = failure
        }
    }
}
