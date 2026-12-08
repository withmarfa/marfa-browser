import Foundation
import MarfaInstall

/// Marfa on this Mac, as This Mac shows it.
public enum MarfaState: Sendable, Hashable {
    /// Not read yet.
    case unknown
    /// No install, or one removed that keeps its data.
    case notInstalled
    /// The install is there, but its state cannot be read, for the reason given.
    case unreadable(InstallFailure)
    case installed(ServerStatus)
    /// Work under way on the install, whose last state read is kept while there is one.
    case working(ServerStatus?, MarfaTask)
}

/// Work This Mac does on Marfa.
public enum MarfaTask: Sendable, Hashable {
    case starting
    case stopping
    case removing
    /// The server's own update, to the release named where it is known.
    case updating(to: String?)
}

/// Why something asked of Marfa on this Mac did not happen, or how its update ended badly.
public enum MarfaProblem: Sendable, Hashable {
    case notStarted(InstallFailure)
    case notStopped(InstallFailure)
    case notRemoved(InstallFailure)
    /// The Marfa open in the window could not be closed first, for the reason given.
    case notClosed(String)
    /// The server would not start its update, for the reason given.
    case updateRefused(String)
    /// The update to `release` failed and the server stayed on the release it ran.
    case updateFailed(release: String, reason: String?)
    /// The update to `release` went wrong, and the server went back to `back`.
    case rolledBack(release: String, back: String, reason: String?)
    /// The server never said how the update ended.
    case updateUnknown
}

/// The connector host on this Mac, as This Mac shows it.
public enum HostState: Sendable, Hashable {
    /// Not read yet.
    case unknown
    case notInstalled
    case installing
    /// The last install did not finish, with what its log holds.
    case failed(HostFailure)
    /// The host's files are there, but its state cannot be read, for the reason given.
    case unreadable(InstallFailure)
    case installed(ConnectorHostStatus)
    case updating(ConnectorHostStatus, to: String?)
    case removing(ConnectorHostStatus?)
    /// Taken off this Mac, but its Marfa still lists it.
    case stillListed(StillListed)
    /// Asking its Marfa again to forget a host taken off this Mac.
    case unlisting(StillListed)
}

/// Why the connector host was not installed, as its log keeps it.
public struct HostFailure: Sendable, Hashable {
    /// Everything the step that failed said, for Show Log.
    public let log: String
}

/// A connector host taken off this Mac that its Marfa still lists.
public struct StillListed: Sendable, Hashable {
    public let id: String
    /// The address of the Marfa that lists it.
    public let origin: String?
    /// Why the Marfa did not forget it, or `nil` when This Mac could not ask, because another Marfa lists it.
    public let reason: String?

    /// Whether This Mac can ask again: the host's Marfa is the one open.
    public var canRetry: Bool { reason != nil }
}

/// The newest connector host release, and when This Mac checked.
public struct HostUpdateCheck: Sendable, Hashable {
    public let update: ConnectorHostUpdate
    public let checkedAt: Date
}

/// Why something asked of the connector host did not happen.
public enum HostProblem: Sendable, Hashable {
    case notChecked(InstallFailure)
    case notUpdated(InstallFailure)
    case dailyUpdatesNotChanged(InstallFailure)
    case notRemoved(InstallFailure)
}

extension LocalPrograms {
    /// Which program a piece of work is on: one piece at a time for each.
    enum JobSlot: Hashable, Sendable {
        case marfa
        case host
    }

    /// The work This Mac has under way, which says what a quit asks.
    enum Work: Sendable, Hashable {
        case startingOrStopping
        case removingMarfa
        case followingUpdate
        case installingHost
        case updatingHost
        case removingHost
        case changingHost

        /// Whether a quit asks before it stops this work: what leaves a program half installed or half removed.
        var asksAtQuit: Bool {
            switch self {
            case .removingMarfa, .installingHost, .updatingHost, .removingHost: true
            case .startingOrStopping, .followingUpdate, .changingHost: false
            }
        }
    }

    struct Job {
        let id: UUID
        let work: Work
        let task: Task<Void, Never>
    }

    /// Whether Marfa is being taken off this Mac, so the setup window waits for it before it shows.
    public var isRemovingMarfa: Bool { jobs[.marfa]?.work == .removingMarfa }

    /// Whether work is under way on Marfa on this Mac.
    public var isWorkingOnMarfa: Bool { jobs[.marfa] != nil }

    /// Whether work is under way on the connector host.
    public var isWorkingOnHost: Bool { jobs[.host] != nil }

    /// Whether This Mac may install the connector host: a build that may not touch the person's own has none to
    /// install unless a test home is set.
    public var canInstallHost: Bool { host != nil }

    /// Where Marfa's files are on this Mac, when this build may look after Marfa.
    public var serverFolder: URL? { installer?.configuration.serverFolder }

    /// The home folder Marfa's install runs with, when this build may look after Marfa.
    public var marfaHome: URL? { installer?.configuration.home }

    /// Marfa's log on this Mac, when this build may look after Marfa.
    public var marfaLog: URL? { installer?.configuration.log }

    // MARK: Reading

    /// Reads how Marfa and the connector host are on this Mac, and the open Marfa's own update status when it is this
    /// Mac's Marfa.
    ///
    /// A read never waits for work under way, and what it finds is dropped when work starts meanwhile. An update the
    /// open Marfa reports under way is followed until it ends. The connector host's newest release is checked at the
    /// first read in each run of the app.
    public func readThisMac(open control: (any MarfaControl)?) async {
        await Task { @MainActor in
            await readMarfa(open: control)
            await readHost()
        }.value
    }

    private func readMarfa(open control: (any MarfaControl)?) async {
        guard jobs[.marfa] == nil, !isInstalling else { return }
        guard let installer else {
            thisMacMarfa = .notInstalled
            return
        }
        marfaReads += 1
        let read = marfaReads
        let state = await Self.state(of: installer)
        guard read == marfaReads, jobs[.marfa] == nil, !isInstalling else { return }
        thisMacMarfa = state
        guard case .installed(let status) = state, let control, SameMarfa.matches(status.address, control.address),
            status.answering
        else {
            serverUpdate = nil
            return
        }
        let update = try? await control.updateStatus()
        guard read == marfaReads, jobs[.marfa] == nil else { return }
        serverUpdate = update
        if let update, update.isMoving {
            followUpdate(status: status, control: control, to: update.movingTo, before: update.last)
        }
    }

    private func readHost() async {
        guard jobs[.host] == nil, let host else {
            if self.host == nil { connectorHost = .notInstalled }
            return
        }
        hostReads += 1
        let read = hostReads
        let state = await state(of: host)
        guard read == hostReads, jobs[.host] == nil else { return }
        connectorHost = state
        if case .installed = state, !hasCheckedHost {
            await checkHostUpdate()
        }
    }

    private static func state(of installer: any MarfaInstalling) async -> MarfaState {
        do {
            switch try await installer.status() {
            case .notInstalled, .removedKeepingData: return .notInstalled
            case .installed(let status): return .installed(status)
            }
        } catch {
            return .unreadable(error)
        }
    }

    private func state(of host: any ConnectorHostInstalling) async -> HostState {
        do {
            guard let status = try await host.status() else {
                if case .stillListed(let listed) = connectorHost { return .stillListed(listed) }
                return .notInstalled
            }
            return .installed(status)
        } catch {
            return .unreadable(error)
        }
    }

    // MARK: Marfa

    /// Starts Marfa on this Mac.
    public func startMarfa() async {
        await lifecycle(.starting, problem: MarfaProblem.notStarted) { installer throws(InstallFailure) in
            try await installer.start()
        }
    }

    /// Stops Marfa on this Mac, keeping its service, data and settings.
    public func stopMarfa() async {
        await lifecycle(.stopping, problem: MarfaProblem.notStopped) { installer throws(InstallFailure) in
            try await installer.stop()
        }
    }

    private func lifecycle(
        _ task: MarfaTask, problem: @escaping @Sendable (InstallFailure) -> MarfaProblem,
        _ body: @escaping @Sendable (any MarfaInstalling) async throws(InstallFailure) -> Void
    ) async {
        guard let installer, jobs[.marfa] == nil, !isInstalling, case .installed(let status) = thisMacMarfa else {
            return
        }
        marfaProblem = nil
        thisMacMarfa = .working(status, task)
        await startJob(.marfa, .startingOrStopping) { [self] in
            do throws(InstallFailure) {
                try await body(installer)
            } catch {
                marfaProblem = problem(error)
            }
            thisMacMarfa = await Self.state(of: installer)
        }.value
    }

    /// Takes Marfa off this Mac, keeping its data, its settings and the `marfa` command line.
    ///
    /// When the Marfa open in the window is this one, `close` closes it first, saving its text: it answers `nil` once
    /// it closed, or why it did not, and then nothing is removed. Answers whether Marfa was removed.
    @discardableResult
    public func removeMarfa(closingFirst close: (@MainActor () async -> String?)? = nil) async -> Bool {
        guard let installer, jobs[.marfa] == nil, !isInstalling else { return false }
        let status: ServerStatus?
        switch thisMacMarfa {
        case .installed(let read): status = read
        case .unreadable: status = nil
        default: return false
        }
        let before = thisMacMarfa
        marfaProblem = nil
        thisMacMarfa = .working(status, .removing)
        await startJob(.marfa, .removingMarfa) { [self] in
            if let close, let problem = await close() {
                marfaProblem = .notClosed(problem)
                thisMacMarfa = before
                return
            }
            do throws(InstallFailure) {
                try await installer.removeKeepingData()
                serverUpdate = nil
            } catch {
                marfaProblem = .notRemoved(error)
            }
            thisMacMarfa = await Self.state(of: installer)
        }.value
        return marfaProblem == nil
    }

    /// Moves Marfa on this Mac to its newest release through the server's own update, and waits until the server says
    /// how it ended: the app's connection may drop while the server restarts.
    public func updateMarfa(using control: any MarfaControl) async {
        guard jobs[.marfa] == nil, !isInstalling, case .installed(let status) = thisMacMarfa,
            SameMarfa.matches(status.address, control.address), let update = serverUpdate, update.isAvailable,
            update.updatesItself
        else { return }
        marfaProblem = nil
        thisMacMarfa = .working(status, .updating(to: update.newest))
        let before = update.last
        await startJob(.marfa, .followingUpdate) { [self] in
            do throws(ControlFailure) {
                serverUpdate = try await control.startUpdate()
            } catch {
                marfaProblem = .updateRefused(error.reason)
                await settleMarfa()
                return
            }
            await follow(control, before: before)
        }.value
    }

    private func followUpdate(
        status: ServerStatus, control: any MarfaControl, to release: String?, before: ServerUpdate.Finished?
    ) {
        thisMacMarfa = .working(status, .updating(to: release))
        startJob(.marfa, .followingUpdate) { [self] in
            await follow(control, before: before)
        }
    }

    // Reads the update until the server is idle again with a newer outcome than `before`, or the limit passes.
    private func follow(_ control: any MarfaControl, before: ServerUpdate.Finished?) async {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: updateLimit)
        var outcome: ServerUpdate?
        while clock.now < deadline, !Task.isCancelled {
            try? await Task.sleep(for: pollInterval)
            guard !Task.isCancelled else { break }
            guard let read = try? await control.updateStatus() else { continue }
            serverUpdate = read
            if !read.isMoving, let last = read.last, last != before {
                outcome = read
                break
            }
        }
        if let outcome, let last = outcome.last {
            switch last.outcome {
            case .succeeded: break
            case .failed: marfaProblem = .updateFailed(release: last.release, reason: last.reason)
            case .rolledBack:
                marfaProblem = .rolledBack(release: last.release, back: outcome.release, reason: last.reason)
            }
        } else if !Task.isCancelled {
            marfaProblem = .updateUnknown
        }
        await settleMarfa()
    }

    private func settleMarfa() async {
        guard let installer else { return }
        thisMacMarfa = await Self.state(of: installer)
    }

    // MARK: The connector host

    /// Installs the connector host and links it to the open Marfa in one step: the Marfa makes a host named `name`,
    /// and the host's installer runs with its one-time link.
    ///
    /// When the installer fails before the host is linked, the Marfa forgets the host it made.
    public func installHost(on control: any MarfaControl, named name: String) async {
        guard let host, jobs[.host] == nil else { return }
        switch connectorHost {
        case .notInstalled, .failed, .stillListed: break
        default: return
        }
        let arguments = hostArguments
        hostProblem = nil
        connectorHost = .installing
        await startJob(.host, .installingHost) { [self] in
            let made: NewConnectorHost
            do throws(ControlFailure) {
                made = try await control.createConnectorHost(named: name)
            } catch {
                connectorHost = .failed(HostFailure(log: Words.hostLinkRefused(error.reason)))
                return
            }
            do throws(InstallFailure) {
                try await host.install(link: made.link, arguments: arguments) { _ in }
            } catch {
                let installed = try? await host.status()
                if installed?.id != made.id { try? await control.deleteConnectorHost(id: made.id) }
                connectorHost = .failed(HostFailure(log: error.reason))
                return
            }
            hasCheckedHost = false
            connectorHost = await state(of: host)
        }.value
    }

    /// Checks whether a newer connector host is out, without installing it.
    public func checkHostUpdate() async {
        guard let host, !isCheckingHost, case .installed = connectorHost else { return }
        isCheckingHost = true
        hasCheckedHost = true
        do throws(InstallFailure) {
            let update = try await host.checkForUpdate()
            hostCheck = HostUpdateCheck(update: update, checkedAt: now())
            if case .notChecked = hostProblem { hostProblem = nil }
        } catch {
            hostProblem = .notChecked(error)
        }
        isCheckingHost = false
    }

    /// Installs the newer connector host the last check found, which the host starts once its running copy exits.
    public func updateHost() async {
        guard let host, jobs[.host] == nil, !isCheckingHost, case .installed(let status) = connectorHost,
            let check = hostCheck, check.update.available
        else { return }
        hostProblem = nil
        connectorHost = .updating(status, to: check.update.newest)
        await startJob(.host, .updatingHost) { [self] in
            var updated = true
            do throws(InstallFailure) {
                try await host.update()
            } catch {
                updated = false
                hostProblem = .notUpdated(error)
            }
            connectorHost = await state(of: host)
            if updated { await checkHostUpdate() }
        }.value
    }

    /// Turns the connector host's daily check for a newer release on or off.
    public func setHostDailyUpdates(_ on: Bool) async {
        guard let host, jobs[.host] == nil, case .installed = connectorHost else { return }
        if case .dailyUpdatesNotChanged = hostProblem { hostProblem = nil }
        dailyUpdatesChange = on
        await startJob(.host, .changingHost) { [self] in
            do throws(InstallFailure) {
                try await host.setDailyUpdates(on)
            } catch {
                hostProblem = .dailyUpdatesNotChanged(error)
            }
            connectorHost = await state(of: host)
            dailyUpdatesChange = nil
        }.value
    }

    /// Takes the connector host off this Mac, then asks the open Marfa to forget it.
    ///
    /// When the host is linked to another Marfa, or its Marfa does not forget it, the host stays listed there, and This
    /// Mac says so: ``retryUnlisting(on:)`` asks again.
    public func removeHost(on control: (any MarfaControl)?) async {
        guard let host, jobs[.host] == nil else { return }
        let status: ConnectorHostStatus?
        switch connectorHost {
        case .installed(let read): status = read
        case .unreadable: status = nil
        default: return
        }
        hostProblem = nil
        connectorHost = .removing(status)
        await startJob(.host, .removingHost) { [self] in
            do throws(InstallFailure) {
                try await host.remove()
            } catch {
                hostProblem = .notRemoved(error)
                connectorHost = await state(of: host)
                return
            }
            hostCheck = nil
            guard let id = status?.id, status?.linked == true else {
                connectorHost = .notInstalled
                return
            }
            guard let control, SameMarfa.matches(status?.origin, control.address) else {
                connectorHost = .stillListed(StillListed(id: id, origin: status?.origin, reason: nil))
                return
            }
            connectorHost = await unlist(id, origin: status?.origin, on: control)
        }.value
    }

    /// Asks the open Marfa again to forget a host taken off this Mac.
    public func retryUnlisting(on control: any MarfaControl) async {
        guard jobs[.host] == nil, case .stillListed(let listed) = connectorHost, listed.canRetry,
            SameMarfa.matches(listed.origin, control.address)
        else { return }
        connectorHost = .unlisting(listed)
        await startJob(.host, .removingHost) { [self] in
            connectorHost = await unlist(listed.id, origin: listed.origin, on: control)
        }.value
    }

    private func unlist(_ id: String, origin: String?, on control: any MarfaControl) async -> HostState {
        do throws(ControlFailure) {
            try await control.deleteConnectorHost(id: id)
            return .notInstalled
        } catch {
            return error.isNotFound
                ? .notInstalled : .stillListed(StillListed(id: id, origin: origin, reason: error.reason))
        }
    }

    // MARK: Jobs

    /// Runs `body` as the one piece of work on `slot`, in a task of its own, so it goes on when its page goes.
    @discardableResult
    func startJob(_ slot: JobSlot, _ work: Work, _ body: @escaping @MainActor () async -> Void) -> Task<Void, Never> {
        let id = UUID()
        if slot == .marfa { marfaReads += 1 } else { hostReads += 1 }
        let task = Task { @MainActor in
            await body()
            if jobs[slot]?.id == id { jobs[slot] = nil }
        }
        jobs[slot] = Job(id: id, work: work, task: task)
        return task
    }
}
