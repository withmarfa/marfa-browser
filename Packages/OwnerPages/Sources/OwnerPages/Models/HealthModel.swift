import Foundation
import Marfa
import MarfaAPI
import Observation

/// How the Marfa is doing: what it holds and uses, the jobs it runs by itself, and whether it can update.
@MainActor @Observable
public final class HealthModel {
    public private(set) var load: OwnerLoad = .notLoaded
    public private(set) var metrics: InstanceMetrics?
    public private(set) var usage: StorageUsage?
    public private(set) var jobs: [HousekeepingJob] = []
    public private(set) var update: UpdateStatus?
    /// Why one part could not be read or one action was not done.
    public private(set) var problem: OwnerFailure?
    /// The job being run now, which the owner asked for.
    public private(set) var running: String?
    /// How the last job the owner ran ended.
    public private(set) var lastRun: HousekeepingRun?
    /// The date the Marfa's clock was confirmed as, when it is not the one the owner agreed to.
    public private(set) var clockConfirmed: Date?

    private let context: OwnerContext

    public init(context: OwnerContext) {
        self.context = context
    }

    /// Everything here is read with `instance.read`; running a job, updating and confirming the date need `instance.maintain`.
    public var readAllowance: OwnerAllowance { context.allowance(of: .instanceRead) }
    public var maintainAllowance: OwnerAllowance { context.allowance(of: .instanceMaintain) }
    public var canMaintain: Bool { maintainAllowance.isAllowed }

    public func reload() async {
        guard readAllowance.isAllowed else { return }
        if metrics == nil { load = .loading }
        problem = nil
        switch await context.call({ server throws(MarfaError) in try await server.metrics() }) {
        case .success(let read):
            metrics = read
            load = .loaded
        case .failure(let failure):
            load = .failed(failure)
            await context.askForMore(failure)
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

    /// Whether an update to a newer release is waiting.
    public var updateAvailable: String? {
        guard let update, update.isAvailable, let latest = update.latest?.release else { return nil }
        guard let offered = PluginVersion(latest), let running = PluginVersion(update.release) else { return latest }
        return offered > running ? latest : nil
    }

    // MARK: Jobs

    /// Runs one housekeeping job now.
    ///
    /// It answers how it ended.
    public func run(_ job: HousekeepingJob) async {
        guard canMaintain, running == nil else { return }
        problem = nil
        running = job.name
        defer { running = nil }
        let instance = context.instanceID
        switch await context.call({ server throws(MarfaError) in
            try await server.runHousekeeping(job.name, expecting: instance)
        }) {
        case .success(let run):
            lastRun = run
            if case .success(let read) = await context.call({ server throws(MarfaError) in
                try await server.housekeepingJobs()
            }) {
                jobs = read.sorted { $0.name < $1.name }
            }
        case .failure(let failure):
            problem = failure
            await context.askForMore(failure)
        }
    }

    /// Tells the Marfa the date on its clock is right, after the owner agreed to the date shown.
    ///
    /// Jobs that delete wait while the clock reads far past the time the Marfa last trusted.
    public func confirmClock(agreedTo date: Date, calendar: Calendar = .current) async {
        guard canMaintain else { return }
        problem = nil
        clockConfirmed = nil
        let instance = context.instanceID
        switch await context.call({ server throws(MarfaError) in try await server.confirmClock(expecting: instance) }) {
        case .success(let taken):
            if !calendar.isDate(taken, inSameDayAs: date) { clockConfirmed = taken }
            await reload()
        case .failure(let failure): problem = failure
        }
    }

    // MARK: Updates

    /// Starts the update to the newer release.
    public func startUpdate() async {
        guard canMaintain, updateAvailable != nil else { return }
        problem = nil
        let instance = context.instanceID
        switch await context.call({ server throws(MarfaError) in try await server.startUpdate(expecting: instance) }) {
        case .success(let status): update = status
        case .failure(let failure):
            problem = failure
            await context.askForMore(failure)
        }
    }
}
