import Foundation
import Marfa
import MarfaAPI
import Observation

/// How the Marfa is doing: what it holds and uses, the jobs it runs by itself, and whether it can update.
@MainActor @Observable
final class HealthModel {
    private(set) var load: OwnerLoad = .notLoaded
    private(set) var metrics: InstanceMetrics?
    private(set) var usage: StorageUsage?
    private(set) var jobs: [HousekeepingJob] = []
    private(set) var update: UpdateStatus?
    /// Why one part could not be read or one action was not done.
    private(set) var problem: OwnerFailure?
    /// The job being run now, which the owner asked for.
    private(set) var running: String?
    /// How the last job the owner ran ended.
    private(set) var lastRun: HousekeepingRun?
    /// The date the Marfa's clock was confirmed as, when it is not the one the owner agreed to.
    private(set) var clockConfirmed: Date?

    private let context: OwnerContext

    init(context: OwnerContext) {
        self.context = context
    }

    /// Everything here is read with `instance.read`; running a job, updating and confirming the date need `instance.maintain`.
    var readAllowance: OwnerAllowance { context.allowance(of: .instanceRead) }

    func reload() async {
        guard readAllowance.isAllowed else { return }
        if metrics == nil { load = .loading }
        problem = nil
        switch await context.call({ server throws(MarfaError) in try await server.metrics() }) {
        case .success(let read):
            metrics = read
            load = .loaded
        case .failure(let failure):
            load = .failed(failure)
            return
        }
        if case .success(let read) = await context.call({ server throws(MarfaError) in try await server.storageUsage() }
        ) {
            usage = read
        }
        switch await context.call({ server throws(MarfaError) in try await server.housekeepingJobs() }) {
        case .success(let read): jobs = read.sorted { $0.name < $1.name }
        case .failure(let failure): problem = failure
        }
        switch await context.call({ server throws(MarfaError) in try await server.updateStatus() }) {
        case .success(let read): update = read
        case .failure(let failure): problem = failure
        }
    }

    // MARK: Jobs

    // MARK: Updates
}
