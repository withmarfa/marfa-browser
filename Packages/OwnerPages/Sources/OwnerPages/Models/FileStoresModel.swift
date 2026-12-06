import Foundation
import Marfa
import MarfaAPI
import Observation

/// Where the Marfa keeps its files, and the files nothing uses.
@MainActor @Observable
public final class FileStoresModel {
    public private(set) var load: OwnerLoad = .notLoaded
    public private(set) var stores: BlobStores?
    public private(set) var orphans: [BlobOrphan] = []
    public private(set) var usage: StorageUsage?
    public private(set) var problem: OwnerFailure?

    private let context: OwnerContext

    public init(context: OwnerContext) {
        self.context = context
    }

    /// Reading where files are kept needs `blobs.manage`; the usage bar needs `instance.read`.
    public var allowance: OwnerAllowance { context.allowance(of: .blobsManage) }
    public var canManage: Bool { allowance.isAllowed }
    public var usageAllowance: OwnerAllowance { context.allowance(of: .instanceRead) }

    private func readUsage() async -> Result<StorageUsage, OwnerFailure> {
        await context.call { server throws(MarfaError) in try await server.storageUsage() }
    }

    public func reload() async {
        problem = nil
        if canManage {
            if stores == nil { load = .loading }
            switch await context.call({ server throws(MarfaError) in try await server.blobStores() }) {
            case .success(let read):
                stores = read
                load = .loaded
            case .failure(let failure):
                load = .failed(failure)
            }
            if case .success(let read) = await context.call({ server throws(MarfaError) in
                try await server.blobOrphans()
            }) {
                orphans = read
            }
        }
        guard usageAllowance.isAllowed else { return }
        switch await readUsage() {
        case .success(let read):
            usage = read
            if !canManage { load = .loaded }
        case .failure(let failure):
            if canManage { problem = failure } else { load = .failed(failure) }
        }
    }
}
