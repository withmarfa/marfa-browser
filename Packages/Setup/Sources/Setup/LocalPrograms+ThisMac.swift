import AuthenticationServices
import BrowserCore
import Foundation
import MarfaInstall
import SwiftUI

/// Marfa on this Mac, as This Mac shows it.
enum MarfaState: Sendable, Hashable {
    /// Not read yet.
    case unknown
    case notInstalled
    /// None that runs, and this folder keeps what one that was taken off, or whose install stopped, left.
    ///
    /// One that never `served` held nothing.
    case removed(URL, served: Bool)
    /// A LaunchAgent runs it from a folder that isn't there, such as one on a disk that is not connected.
    case missing(FoundMarfa)
    /// The install is there, but its state cannot be read, for the reason given, with the install when it is known.
    case unreadable(InstallFailure, FoundMarfa?)
    case installed(FoundMarfa, ServerStatus)
    /// Work under way on the install, whose last state read is kept while there is one.
    case working(FoundMarfa, ServerStatus?, MarfaTask)

    /// The Marfa on this Mac, which every action takes.
    var found: FoundMarfa? {
        switch self {
        case .unknown, .notInstalled, .removed: nil
        case .missing(let found), .installed(let found, _), .working(let found, _, _): found
        case .unreadable(_, let found): found
        }
    }

    /// Where its files are, or are kept.
    var folder: URL? { if case .removed(let folder, _) = self { folder } else { found?.folder } }
}

/// How Homebrew does what was asked of a Marfa whose programs it installed.
struct HomebrewAnswer: Sendable, Hashable {
    /// Why nothing was changed, and what to run.
    let reason: String
    /// What to run in Terminal.
    let command: String
}

extension FoundMarfa {
    /// The Marfa an install with `configuration` left.
    init(_ report: InstallReport, programs configuration: InstallConfiguration) {
        var named = configuration
        named.name = report.name
        self.init(
            folder: URL(filePath: report.dir, directoryHint: .isDirectory), name: report.name,
            program: configuration.marfa, release: report.release, isFromHomebrew: false, log: named.log)
    }
}

/// Work This Mac does on Marfa.
enum MarfaTask: Sendable, Hashable {
    case starting
    case stopping
    case removing
    /// The server's own update, to the release named where it is known.
    case updating(to: String?)
}

/// Why something asked of Marfa on this Mac did not happen, or how its update ended badly.
public enum MarfaProblem: Sendable, Hashable {
    case notStarted(InstallFailure)
    /// It was last on another release than its programs, as after `brew upgrade`, so it starts only once it is updated.
    case startNeedsUpdate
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

extension MarfaProblem {
    fileprivate static func ofStart(_ failure: InstallFailure) -> MarfaProblem {
        failure.needsUpdateToStart ? .startNeedsUpdate : .notStarted(failure)
    }

    fileprivate static func ofUpdate(_ failure: InstallFailure) -> MarfaProblem { .updateRefused(failure.summary) }
}

extension ServerStatus {
    /// Whether it is to be started before it can be used.
    ///
    /// launchd starts one that fails again and again, so one that never served can read as running.
    var needsStart: Bool { !running || (release == nil && !answering) }
}

extension InstallFailure {
    /// Whether `marfa server start` refused because only `marfa server upgrade` moves the Marfa to its programs' release.
    ///
    /// The command line gives every such refusal the code of any misuse, and names that command in it.
    fileprivate var needsUpdateToStart: Bool { code == "usage" && reason.contains("marfa server upgrade") }
}

/// The connector host on this Mac, as This Mac shows it.
enum HostState: Sendable, Hashable {
    /// Not read yet.
    case unknown
    case notInstalled
    case installing
    /// The last install did not finish, with what its log holds.
    case failed(HostFailure)
    /// The last install found that the release's proof of who made it could not be downloaded, so it installed
    /// nothing.
    case proofUnavailable
    /// The last install found that the release's proof of who made it does not hold, so it installed nothing, with
    /// what its log holds.
    case proofFailed(HostFailure)
    /// The last install found a release whose proof of who made it this app is too old to check, so it installed
    /// nothing, with what its log holds.
    case proofOutdated(HostFailure)
    /// The last install needed the owner to confirm it's them and they had not, so the Marfa made no host and nothing
    /// was installed.
    case unconfirmed(ControlFailure.Unconfirmed)
    /// The host's files are there, but its state cannot be read, for the reason given.
    case unreadable(InstallFailure)
    case installed(ConnectorHostStatus)
    case updating(ConnectorHostStatus, to: String?)
    case removing(ConnectorHostStatus?)
    /// Taken off this Mac, but its Marfa still lists it.
    case stillListed(StillListed)
    /// Asking its Marfa again to forget a host taken off this Mac.
    case unlisting(StillListed)
    /// An install that did not finish, whose host could not be read: the host may be linked here, and its Marfa may
    /// still list it.
    case mayBeListed(StillListed)
}

extension ConnectorHostStatus {
    /// Whether the host has a service to run it, and it isn't running.
    var isStopped: Bool { service?.installed == true && !running }
}

/// Why the connector host was not installed, as its log keeps it.
struct HostFailure: Sendable, Hashable {
    /// Everything the step that failed said, for Show Log.
    let log: String
}

/// A connector host linked to a Marfa, which its Marfa lists until it is asked to forget it, even once it is taken off
/// this Mac.
struct StillListed: Sendable, Hashable, Codable {
    let id: String
    /// The address of the Marfa that lists it.
    let origin: String?
}

/// A host the Marfa made for an install that did not finish, which it would not forget, and why the install failed.
struct UnfinishedHost: Sendable, Hashable {
    let listed: StillListed
    let failure: HostFailure
}

/// The newest connector host release, and when This Mac checked.
public struct HostUpdateCheck: Sendable, Hashable {
    public let update: ConnectorHostUpdate
    let checkedAt: Date
}

/// Why something asked of the connector host did not happen.
public enum HostProblem: Sendable, Hashable {
    case notChecked(InstallFailure)
    case notUpdated(InstallFailure)
    case dailyUpdatesNotChanged(InstallFailure)
    case notRemoved(InstallFailure)
    /// A build that may not touch the person's own connector host did not remove its host, because the person's runs.
    case personsHostRuns
    /// Taken off this Mac, whose state could not be read, so This Mac can't tell which Marfa lists it.
    case removedListingUnknown
    /// The Marfa did not forget the host it made for the last install that did not finish, for this reason.
    case notForgotten(String)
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
        case installingBridge

        /// Whether a quit asks before it stops this work: what leaves a program half installed or half removed.
        var asksAtQuit: Bool {
            switch self {
            case .removingMarfa, .installingHost, .updatingHost, .removingHost, .installingBridge: true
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

    /// Whether Marfa is stopped, and a start was refused until it is updated.
    var startNeedsUpdate: Bool {
        guard case .installed(_, let status) = thisMacMarfa else { return false }
        return marfaProblem == .startNeedsUpdate && !status.running
    }

    /// Whether work is under way on Marfa on this Mac.
    var isWorkingOnMarfa: Bool { jobs[.marfa] != nil }

    /// Whether work is under way on the connector host.
    var isWorkingOnHost: Bool { jobs[.host] != nil }

    /// Whether This Mac may install the connector host: a build that may not touch the person's own has none to
    /// install unless a test home is set.
    var canInstallHost: Bool { host != nil }

    /// The home folder Marfa's install runs with, when this build may look after Marfa.
    var marfaHome: URL? { installer?.configuration.home }

    /// Marfa's log on this Mac, when this build may look after Marfa.
    var marfaLog: URL? { thisMacMarfa.found?.log ?? installer?.configuration.log }

    // MARK: Reading

    /// Reads how Marfa and the connector host are on this Mac, and the open Marfa's own update status when it is this
    /// Mac's Marfa.
    ///
    /// A read never waits for work under way, and what it finds is dropped when work starts meanwhile. One asked for
    /// while another runs waits for that one. An update the open Marfa reports under way is followed until it ends. The
    /// connector host's newest release is checked at the first read in each run of the app.
    func readThisMac(open control: (any MarfaControl)?) async {
        if let reading {
            await reading.value
            return
        }
        let task = Task { @MainActor in
            await readMarfa(open: control)
            await readHost(open: control)
            reading = nil
        }
        reading = task
        await task.value
    }

    /// Reads how Marfa is on this Mac, as ``readThisMac(open:)`` does, keeping to `marfa` in place of the one shown.
    func readMarfa(open control: (any MarfaControl)? = nil, keepingTo marfa: FoundMarfa? = nil) async {
        guard jobs[.marfa] == nil, !isInstalling else { return }
        guard let installer else {
            thisMacMarfa = .notInstalled
            return
        }
        marfaReads += 1
        let read = marfaReads
        let state =
            if let marfa { await marfaState(installer, showing: marfa) } else { await marfaState(installer) }
        guard read == marfaReads, jobs[.marfa] == nil, !isInstalling else { return }
        if ProgramFacts(state) != ProgramFacts(thisMacMarfa) { marfaProblem = nil }
        thisMacMarfa = state
        guard case .installed(let found, let status) = state, let control,
            SameMarfa.isThisMacs(status, open: control.address),
            status.answering
        else {
            serverUpdate = nil
            return
        }
        let update = try? await control.updateStatus()
        guard read == marfaReads, jobs[.marfa] == nil else { return }
        serverUpdate = update
        if let update, update.isMoving {
            followUpdate(found, status: status, control: control, to: update.movingTo, before: update.last)
        }
    }

    func readHost(open control: (any MarfaControl)?) async {
        guard jobs[.host] == nil, let host else {
            if self.host == nil { connectorHost = .notInstalled }
            return
        }
        hostReads += 1
        let read = hostReads
        let address = control?.address
        var state = await state(of: host, open: address)
        let gone = await hostGone(from: control, in: state)
        guard read == hostReads, jobs[.host] == nil else { return }
        if let gone {
            forget(gone)
            state = listedState(open: address)
        }
        showHost(state, open: address)
        if case .installed = state, !hasCheckedHost {
            await checkHostUpdate()
        }
    }

    /// The host that `state` has the open Marfa still list, when that Marfa says it has none, as after Terminal removed
    /// it from both.
    ///
    /// One from an install that did not finish stays for its Try Again.
    private func hostGone(from control: (any MarfaControl)?, in state: HostState) async -> StillListed? {
        guard case .stillListed(let listed) = state, listed != unfinishedHost?.listed, let control,
            SameMarfa.matches(listed.origin, control.address),
            (try? await control.hasConnectorHost(id: listed.id)) == false
        else { return nil }
        return listed
    }

    /// Shows the connector host as just read.
    ///
    /// How an install ended stays shown while the read finds only what that install left.
    private func showHost(_ state: HostState, open address: URL?) {
        let found = ProgramFacts(state)
        let shown = shownHostFacts(open: address)
        if showsInstallOutcome(open: address), found == shown { return }
        if found != shown { forgetWhatWasSaidOfTheHost() }
        connectorHost = state
    }

    /// Reads the connector host before it is installed or removed, and answers what it finds, or `nil` when that is no
    /// longer `shown`: This Mac then shows it in place of what it showed.
    private func readHost(
        _ host: any ConnectorHostInstalling, stillAs shown: ProgramFacts, open address: URL?
    ) async -> HostState? {
        let found = await state(of: host, open: address)
        guard ProgramFacts(found) != shown else { return found }
        forgetWhatWasSaidOfTheHost()
        connectorHost = found
        changedSinceShown = true
        return nil
    }

    /// What was said of a host goes when another is there.
    private func forgetWhatWasSaidOfTheHost() {
        hostProblem = nil
        hostCheck = nil
        hasCheckedHost = false
    }

    private func showsInstallOutcome(open address: URL?) -> Bool {
        switch shownHost(open: address) {
        case .failed, .proofFailed, .proofOutdated, .proofUnavailable, .unconfirmed: true
        default: false
        }
    }

    private func shownHostFacts(open address: URL?) -> ProgramFacts {
        showsInstallOutcome(open: address) ? hostLeft : ProgramFacts(connectorHost)
    }

    /// Reads the Marfa on this Mac, keeping to the one shown.
    func marfaState(_ installer: any MarfaInstalling) async -> MarfaState {
        // One whose folder is missing gives way to one that is there.
        if case .missing = thisMacMarfa { return await marfaState(installer, showing: nil) }
        return await marfaState(installer, showing: thisMacMarfa.found)
    }

    func marfaState(_ installer: any MarfaInstalling, showing shown: FoundMarfa?) async -> MarfaState {
        do throws(InstallFailure) {
            switch try await installer.status(showing: shown) {
            case .notInstalled: return keptFolder.map(Self.removed) ?? .notInstalled
            case .removedKeepingData: return Self.removed(keptFolder ?? installer.configuration.serverFolder)
            case .installed(let found, let status): return .installed(found, status)
            }
        } catch {
            if case .installMissing(let found) = error.kind { return .missing(found) }
            return .unreadable(error, error.kind.found ?? shown)
        }
    }

    /// The Marfa that left `folder`, which a server names its release in, beside the database, once it serves.
    private static func removed(_ folder: URL) -> MarfaState {
        let record = folder.appending(path: "data/marfa.db.release", directoryHint: .notDirectory)
        return .removed(folder, served: FileManager.default.fileExists(atPath: record.path(percentEncoded: false)))
    }

    /// Reads the connector host, and keeps the linked host it finds: one taken off this Mac stays listed in its Marfa.
    ///
    /// With no host on this Mac, it shows the host still listed in the open Marfa first, then any other still listed.
    private func state(of host: any ConnectorHostInstalling, open address: URL? = nil) async -> HostState {
        do {
            guard let status = try await host.status() else { return listedState(open: address) }
            if status.linked, let id = status.id {
                if id == unfinishedHost?.listed.id { unfinishedHost = nil }
                keep(StillListed(id: id, origin: status.origin))
            }
            return .installed(status)
        } catch {
            return .unreadable(error)
        }
    }

    /// The host a Marfa still lists that This Mac shows when none is installed: the open Marfa's, else the newest.
    private func listedState(open address: URL?) -> HostState {
        let records = hostRecords
        let listed = records.last { SameMarfa.matches($0.origin, address) } ?? records.last
        return listed.map { .stillListed($0) } ?? .notInstalled
    }

    /// The linked connector hosts this Mac had, one for each Marfa and the newest last, kept in the app's settings
    /// until their Marfa forgets them, so a host taken off this Mac that its Marfa still lists shows after the app
    /// quits.
    var hostRecords: [StillListed] {
        get {
            guard let records else { return hostRecordsInMemory }
            return records.data(forKey: Self.hostRecordsKey).flatMap {
                try? JSONDecoder().decode([StillListed].self, from: $0)
            } ?? []
        }
        set {
            if let unfinishedHost, !newValue.contains(unfinishedHost.listed) { self.unfinishedHost = nil }
            guard newValue != hostRecords else { return }
            guard let records else {
                hostRecordsInMemory = newValue
                return
            }
            if !newValue.isEmpty, let data = try? JSONEncoder().encode(newValue) {
                records.set(data, forKey: Self.hostRecordsKey)
            } else {
                records.removeObject(forKey: Self.hostRecordsKey)
            }
        }
    }

    static let hostRecordsKey = "connectorHostsOnThisMac"
    static let keptFolderKey = "marfaKeptOnThisMac"

    /// The folder that keeps the data of the last Marfa that this app took off this Mac, or gave Homebrew's command to
    /// remove, while that data is there.
    ///
    /// It is kept in the app's settings, because nothing else on this Mac says where it is.
    var keptFolder: URL? {
        get {
            guard let path = records.map({ $0.string(forKey: Self.keptFolderKey) }) ?? keptFolderInMemory else {
                return nil
            }
            let folder = URL(filePath: path, directoryHint: .isDirectory)
            let settings = folder.appending(path: ".env", directoryHint: .notDirectory)
            return FileManager.default.fileExists(atPath: settings.path(percentEncoded: false)) ? folder : nil
        }
        set {
            let path = newValue?.path(percentEncoded: false)
            guard let records else {
                keptFolderInMemory = path
                return
            }
            records.set(path, forKey: Self.keptFolderKey)
        }
    }

    /// Keeps `listed` as its Marfa's record, in place of an older host of the same Marfa.
    func keep(_ listed: StillListed) {
        var records = hostRecords
        guard !records.contains(listed) else { return }
        let marfa = listed.origin.flatMap { URL(string: $0) }
        records.removeAll { $0.origin == listed.origin || SameMarfa.matches($0.origin, marfa) }
        records.append(listed)
        hostRecords = records
    }

    /// The connector host as This Mac shows it for the Marfa at `address`: a host that Marfa still lists from an
    /// install that did not finish shows as that install's failure.
    func shownHost(open address: URL?) -> HostState {
        unfinished(open: address).map { .failed($0.failure) } ?? connectorHost
    }

    /// The log of the last install of the connector host, while This Mac shows that install for the Marfa at `address`.
    func hostLog(open address: URL?) -> HostFailure? {
        switch shownHost(open: address) {
        case .failed(let failure), .proofFailed(let failure), .proofOutdated(let failure): failure
        default: nil
        }
    }

    /// The open Marfa's host from an install that did not finish, while This Mac shows it as still listed.
    private func unfinished(open address: URL?) -> UnfinishedHost? {
        guard case .stillListed(let listed) = connectorHost, let unfinishedHost, unfinishedHost.listed == listed,
            SameMarfa.matches(listed.origin, address)
        else { return nil }
        return unfinishedHost
    }

    /// Lets go of the record of a host its Marfa has forgotten.
    func forget(_ listed: StillListed) {
        hostRecords.removeAll { $0 == listed }
    }

    // MARK: Marfa

    /// Starts Marfa on this Mac.
    ///
    /// A start refuses a Marfa that never served, because nothing records its release. An upgrade to the programs that
    /// are there starts that one, and downloads nothing. Homebrew's is left to the refusal.
    func startMarfa() async {
        await lifecycle(.starting, problem: MarfaProblem.ofStart) {
            installer, found throws(InstallFailure) in
            if found.release == nil, !found.isFromHomebrew {
                _ = try await installer.upgrade(found)
            } else {
                try await installer.start(found)
            }
        }
    }

    /// Moves Marfa on this Mac to the release of the programs it has, and starts it.
    ///
    /// It downloads nothing.
    func updateToItsPrograms() async {
        await lifecycle(.updating(to: nil), problem: MarfaProblem.ofUpdate) {
            installer, found throws(InstallFailure) in
            _ = try await installer.upgrade(found)
        }
    }

    /// Stops Marfa on this Mac, keeping its service, data and settings.
    ///
    /// With `asked`, Marfa as it was when the person was asked, nothing is stopped unless it is still so.
    func stopMarfa(asShown asked: ProgramFacts? = nil) async {
        await lifecycle(.stopping, asShown: asked, problem: MarfaProblem.notStopped) {
            installer, found throws(InstallFailure) in
            try await installer.stop(found)
        }
    }

    private func lifecycle(
        _ task: MarfaTask, asShown asked: ProgramFacts? = nil,
        problem: @escaping @Sendable (InstallFailure) -> MarfaProblem,
        _ body: @escaping @Sendable (any MarfaInstalling, FoundMarfa) async throws(InstallFailure) -> Void
    ) async {
        guard let installer, jobs[.marfa] == nil, !isInstalling,
            case .installed(let found, let status) = thisMacMarfa
        else { return }
        marfaProblem = nil
        changedSinceShown = false
        thisMacMarfa = .working(found, status, task)
        await startJob(.marfa, .startingOrStopping) { [self] in
            if let asked {
                let now = await marfaState(installer)
                guard ProgramFacts(now) == asked else {
                    thisMacMarfa = now
                    serverUpdate = nil
                    changedSinceShown = true
                    return
                }
            }
            do throws(InstallFailure) {
                try await body(installer, found)
            } catch {
                sayWhy(error, problem)
            }
            thisMacMarfa = await marfaState(installer)
        }.value
    }

    /// Keeps why something asked of Marfa did not happen: this Mac changed, or `problem`.
    private func sayWhy(_ failure: InstallFailure, _ problem: (InstallFailure) -> MarfaProblem) {
        if failure.kind == .marfaChanged { changedSinceShown = true } else { marfaProblem = problem(failure) }
    }

    /// What Homebrew updates or removes.
    enum HomebrewTask: Sendable {
        case update
        case remove
    }

    /// Asks how Homebrew updates or removes the Marfa shown, whose programs it installed.
    ///
    /// The package answers with the command by refusing, and changes nothing. It is asked only once a read says that
    /// Homebrew still owns the programs, because it would act on any other.
    func askHomebrew(to task: HomebrewTask) async -> HomebrewAnswer? {
        guard let installer, jobs[.marfa] == nil, !isInstalling else { return nil }
        let before = ProgramFacts(thisMacMarfa)
        let now = await marfaState(installer)
        guard jobs[.marfa] == nil, !isInstalling else { return nil }
        thisMacMarfa = now
        guard ProgramFacts(now) == before, let found = now.found, found.isFromHomebrew else {
            changedSinceShown = true
            return nil
        }
        do throws(InstallFailure) {
            switch task {
            case .update: _ = try await installer.upgrade(found)
            case .remove: _ = try await installer.removeKeepingData(found)
            }
        } catch {
            if case .ownedByHomebrew(_, let command) = error.kind {
                // Nothing tells the app that the command ran; until it has, a read finds the Marfa and not this.
                if task == .remove { keptFolder = found.folder }
                return HomebrewAnswer(reason: error.reason, command: command)
            }
            sayWhy(error) { task == .update ? .updateRefused($0.summary) : .notRemoved($0) }
        }
        return nil
    }

    /// Takes Marfa off this Mac, keeping its data, its settings and the `marfa` command line.
    ///
    /// This Mac then shows the folder that keeps its data. A Marfa that Homebrew installed is never removed here:
    /// ``askHomebrew(to:)`` says how.
    ///
    /// When the Marfa open in the window is this one, `close` closes it first, saving its text: it answers `nil` once
    /// it closed, or why it did not, and then nothing is removed. Nothing is closed or removed unless Marfa is still as
    /// This Mac showed it, and as it was when the person was asked (`asked`). Answers whether Marfa was removed.
    @discardableResult
    func removeMarfa(
        closingFirst close: (@MainActor () async -> String?)? = nil, asShown asked: ProgramFacts? = nil
    ) async -> Bool {
        guard let installer, jobs[.marfa] == nil, !isInstalling else { return false }
        if let asked, asked != ProgramFacts(thisMacMarfa) {
            changedSinceShown = true
            return false
        }
        let (shown, status): (FoundMarfa, ServerStatus?)
        switch thisMacMarfa {
        case .installed(let found, let read): (shown, status) = (found, read)
        case .unreadable(_, let found?): (shown, status) = (found, nil)
        default: return false
        }
        guard !shown.isFromHomebrew else { return false }
        let before = thisMacMarfa
        marfaProblem = nil
        changedSinceShown = false
        thisMacMarfa = .working(shown, status, .removing)
        await startJob(.marfa, .removingMarfa) { [self] in
            let now = await marfaState(installer)
            guard ProgramFacts(now) == ProgramFacts(before) else {
                thisMacMarfa = now
                serverUpdate = nil
                changedSinceShown = true
                return
            }
            if let close, let problem = await close() {
                marfaProblem = .notClosed(problem)
                thisMacMarfa = before
                return
            }
            do throws(InstallFailure) {
                let kept = try await installer.removeKeepingData(shown)
                serverUpdate = nil
                keptFolder = kept
                thisMacMarfa = Self.removed(kept)
            } catch {
                sayWhy(error, MarfaProblem.notRemoved)
                thisMacMarfa = await marfaState(installer)
            }
        }.value
        return marfaProblem == nil && !changedSinceShown
    }

    /// Moves Marfa on this Mac to its newest release through the server's own update, and waits until the server says
    /// how it ended: the app's connection may drop while the server restarts.
    func updateMarfa(using control: any MarfaControl) async {
        guard jobs[.marfa] == nil, !isInstalling, case .installed(let found, let status) = thisMacMarfa,
            SameMarfa.isThisMacs(status, open: control.address), let update = serverUpdate, update.isAvailable,
            update.updatesItself
        else { return }
        marfaProblem = nil
        thisMacMarfa = .working(found, status, .updating(to: update.newest))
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
        _ found: FoundMarfa, status: ServerStatus, control: any MarfaControl, to release: String?,
        before: ServerUpdate.Finished?
    ) {
        thisMacMarfa = .working(found, status, .updating(to: release))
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
        thisMacMarfa = await marfaState(installer)
    }

    // MARK: The connector host

    /// Installs the connector host and links it to the open Marfa in one step: the newest release is checked, the Marfa
    /// makes a host named `name`, and the release's installer runs with the host's one-time link.
    ///
    /// The Marfa makes nothing until the release's proof of who made it holds. A proof that could not be downloaded
    /// shows as ``HostState/proofUnavailable``, and the host is never installed without it: its own install script
    /// would run unchecked with the Marfa's one-time link. After a proof that failed, nothing installs again.
    ///
    /// The Marfa makes a host only for an owner who signed in lately, so it can ask the owner to confirm it's them
    /// through `session`, once. When they don't, nothing is made or installed (``HostState/unconfirmed(_:)``).
    ///
    /// When the install fails or stops before the host is linked, the Marfa is asked to forget the host it made, and
    /// a host it does not forget shows as the install's failure until it does: trying again asks it first, says why
    /// when it does not, and installs only once it has. The host is kept on record until the Marfa forgets it, so a
    /// quit that stops waiting for the Marfa still shows it next time.
    ///
    /// Nothing is made or installed unless the host on this Mac is still as This Mac showed it.
    func installHost(
        on control: any MarfaControl, named name: String, confirmingWith session: WebAuthenticationSession?
    ) async {
        guard let host, jobs[.host] == nil else { return }
        switch shownHost(open: control.address) {
        case .notInstalled, .failed, .stillListed, .proofUnavailable, .unconfirmed: break
        default: return
        }
        let arguments = hostArguments
        let leftover = unfinished(open: control.address)?.listed
        let shown = shownHostFacts(open: control.address)
        hostProblem = nil
        changedSinceShown = false
        connectorHost = .installing
        await startJob(.host, .installingHost) { [self] in
            guard await readHost(host, stillAs: shown, open: control.address) != nil else { return }
            hostLeft = shown
            if let leftover {
                if let settled = await settleUnfinished(leftover, on: control, by: host) {
                    connectorHost = settled
                    return
                }
                // Still on record once settled: the host on this Mac is that host after all.
                if hostRecords.contains(leftover) {
                    connectorHost = await state(of: host, open: control.address)
                    followStart(of: host, open: control.address)
                    return
                }
            }
            let release: ConnectorHostRelease
            do throws(InstallFailure) {
                release = try await host.checkRelease { _ in }
            } catch {
                connectorHost =
                    switch error.kind {
                    case .proofUnavailable: .proofUnavailable
                    case .proofFailed: .proofFailed(HostFailure(log: error.reason))
                    case .proofOutdated: .proofOutdated(HostFailure(log: error.reason))
                    default: .failed(HostFailure(log: error.reason))
                    }
                return
            }
            let made: NewConnectorHost
            do throws(ControlFailure) {
                made = try await makeHost(on: control, named: name, confirmingWith: session)
            } catch {
                let log = error.isUnanswered ? Words.hostMakeUnknown.string : Words.hostLinkRefused(error.reason)
                connectorHost = error.unconfirmed.map { .unconfirmed($0) } ?? .failed(HostFailure(log: log))
                return
            }
            do throws(InstallFailure) {
                guard !Task.isCancelled else {
                    throw InstallFailure(stage: .installing, kind: .canceled, reason: ErrorWords.stopped)
                }
                try await host.install(release, link: made.link, arguments: arguments) { _ in }
            } catch {
                let listed = StillListed(id: made.id, origin: control.address.absoluteString)
                keep(listed)
                // A task of its own, so a stop that ended the install does not end this too; a quit waits for it
                // only `forgetLimitAtQuit`.
                let settling = Task { @MainActor in await settleUnfinished(listed, on: control, by: host) }
                let failure = HostFailure(log: error.reason)
                let settled =
                    await TaskWait.value(of: settling, limitOnceCancelled: forgetLimitAtQuit) ?? .stillListed(listed)
                if settled != nil { unfinishedHost = UnfinishedHost(listed: listed, failure: failure) }
                connectorHost = settled ?? .failed(failure)
                return
            }
            hasCheckedHost = false
            connectorHost = await state(of: host, open: control.address)
            followStart(of: host, open: control.address)
        }.value
    }

    /// Has the Marfa make a host, and once more after the owner confirms it's them when it asks for that first.
    ///
    /// The sign-in can stay open in the browser however long the owner leaves it, so work that is stopped, as at a
    /// quit, does not wait for it, and never makes a host once it ends.
    private func makeHost(
        on control: any MarfaControl, named name: String, confirmingWith session: WebAuthenticationSession?
    ) async throws(ControlFailure) -> NewConnectorHost {
        do {
            return try await askForHost(on: control, named: name)
        } catch {
            guard error.unconfirmed == .needed, !Task.isCancelled else { throw error }
            let asking = Task { () -> Result<Void, ControlFailure> in
                do throws(ControlFailure) {
                    return .success(try await control.confirmSignIn(using: session))
                } catch {
                    return .failure(error)
                }
            }
            let answer = await withTaskCancellationHandler {
                await TaskWait.value(of: asking, limitOnceCancelled: .zero)
            } onCancel: {
                asking.cancel()
            }
            guard let answer, !Task.isCancelled else {
                throw ControlFailure(reason: error.reason, unconfirmed: .declined)
            }
            try answer.get()
            return try await askForHost(on: control, named: name)
        }
    }

    /// Asks the Marfa for a host once, in a task of its own, so a stop does not end it.
    ///
    /// The Marfa makes the host all the same, and can forget it only once its answer says which it is. A quit waits for
    /// that only `forgetLimitAtQuit`, and then the failure is ``ControlFailure/isUnanswered``.
    private func askForHost(on control: any MarfaControl, named name: String) async throws(ControlFailure)
        -> NewConnectorHost
    {
        guard !Task.isCancelled else { throw ControlFailure(reason: ErrorWords.stopped) }
        let asking = Task { () -> Result<NewConnectorHost, ControlFailure> in
            do throws(ControlFailure) {
                return .success(try await control.createConnectorHost(named: name))
            } catch {
                return .failure(error)
            }
        }
        guard let answer = await TaskWait.value(of: asking, limitOnceCancelled: forgetLimitAtQuit) else {
            throw ControlFailure(reason: ErrorWords.stopped, isUnanswered: true)
        }
        return try answer.get()
    }

    /// Reads a connector host just installed again while its service has not started it yet, once each
    /// `pollInterval`, until it runs, it can't be read, other work changes it, or `hostStartLimit` passes.
    ///
    /// The install script returns once launchd has the host's service, a moment before the host first runs. No read
    /// runs while other work on the host is under way.
    private func followStart(of host: any ConnectorHostInstalling, open address: URL) {
        hostStart?.task.cancel()
        hostStart = nil
        guard !Task.isCancelled, case .installed(let status) = connectorHost, status.isStopped else {
            isStartingHost = false
            return
        }
        isStartingHost = true
        let id = UUID()
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: hostStartLimit)
        let task = Task { @MainActor [self] in
            while case .installed(let status) = connectorHost, status.isStopped, clock.now < deadline {
                try? await Task.sleep(for: pollInterval)
                guard !Task.isCancelled else { break }
                guard jobs[.host] == nil else { continue }
                hostReads += 1
                let read = hostReads
                let state = await state(of: host, open: address)
                guard !Task.isCancelled else { break }
                if read == hostReads, jobs[.host] == nil { connectorHost = state }
            }
            if hostStart?.id == id {
                hostStart = nil
                isStartingHost = false
            }
        }
        hostStart = (id, task)
    }

    /// Cancel, at ``HostState/proofUnavailable`` or ``HostState/unconfirmed(_:)``: installs nothing, and shows the host
    /// as it is without the install.
    func declineHostInstall(open address: URL?) {
        guard jobs[.host] == nil else { return }
        switch connectorHost {
        case .proofUnavailable, .unconfirmed: connectorHost = listedState(open: address)
        default: return
        }
    }

    /// Reads the connector host again after an install that did not finish and could not read it, then keeps the host
    /// the Marfa made when it is linked here, or asks the Marfa to forget it when it is not.
    func settleHost(on control: any MarfaControl) async {
        guard let host, jobs[.host] == nil, case .mayBeListed(let listed) = connectorHost,
            SameMarfa.matches(listed.origin, control.address)
        else { return }
        await startJob(.host, .changingHost) { [self] in
            if let settled = await settleUnfinished(listed, on: control, by: host) {
                connectorHost = settled
            } else {
                connectorHost = await state(of: host, open: control.address)
                followStart(of: host, open: control.address)
            }
        }.value
    }

    /// Settles a host the Marfa made for an install that did not finish, deciding only on a state read from this Mac:
    /// `nil` once the Marfa has forgotten it or it is linked here, the host still listed when the Marfa does not
    /// forget it, and ``HostState/mayBeListed(_:)``, forgetting nothing, when the host can't be read.
    private func settleUnfinished(
        _ listed: StillListed, on control: any MarfaControl, by host: any ConnectorHostInstalling
    ) async -> HostState? {
        let status: ConnectorHostStatus?
        do throws(InstallFailure) {
            status = try await host.status()
        } catch {
            hostLeft = .unreadable
            return .mayBeListed(listed)
        }
        // A linked host is never part of an install's outcome: a read shows it, and Try Again installs nothing over it.
        hostLeft = status?.linked == true ? .absent : ProgramFacts(status)
        if let status, status.id == listed.id { return nil }
        return await unlist(listed, on: control) ? nil : .stillListed(listed)
    }

    /// Checks whether a newer connector host is out, without installing it.
    func checkHostUpdate() async {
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

    /// Installs the newer connector host the last check found, which the host starts once its running copy exits, then
    /// has it install the newest Apple bridge where this Mac has a bridge.
    func updateHost() async {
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
            guard updated else { return }
            await checkHostUpdate()
            // With its daily updates off, the host updates the bridge only when asked. A failure leaves the bridge as it
            // was, and the host's update done.
            if !Task.isCancelled, hasBridge() { try? await host.installBridge() }
        }.value
    }

    /// Has the connector host install the Apple bridge, and updates the host first when it is too old to.
    ///
    /// It doesn't turn the bridge on. Stopping it stops the host, and the host's last step, which swaps the whole bridge
    /// in at once, then ends by itself.
    func installBridge() async throws(BridgeFailure) {
        guard jobs[.host] == nil else { throw .hostBusy }
        var failure: BridgeFailure?
        await startJob(.host, .installingBridge) { [self] in
            do throws(BridgeFailure) {
                try await installBridgeWithHost()
                if Task.isCancelled { failure = .cancelled }
            } catch {
                failure = error
            }
        }.value
        if let failure { throw failure }
    }

    private func installBridgeWithHost() async throws(BridgeFailure) {
        guard let host else { throw .noHost }
        let status: ConnectorHostStatus?
        do throws(InstallFailure) {
            status = try await host.status()
        } catch {
            throw Self.bridgeFailure(error)
        }
        guard let status else {
            if case .installed = connectorHost { connectorHost = listedState(open: nil) }
            throw .noHost
        }
        do throws(InstallFailure) {
            try await host.installBridge()
            return
        } catch {
            guard error.kind == .hostTooOld else { throw Self.bridgeFailure(error) }
        }
        connectorHost = .updating(status, to: nil)
        var notUpdated: InstallFailure?
        do throws(InstallFailure) {
            try await host.update()
        } catch {
            notUpdated = error
        }
        forgetWhatWasSaidOfTheHost()
        connectorHost = await state(of: host)
        if let notUpdated {
            let failure = Self.bridgeFailure(notUpdated)
            if case .notInstalled(let reason) = failure { throw .hostNotUpdated(reason) }
            throw failure
        }
        do throws(InstallFailure) {
            try await host.installBridge()
        } catch {
            throw Self.bridgeFailure(error)
        }
    }

    private static func bridgeFailure(_ failure: InstallFailure) -> BridgeFailure {
        switch failure.kind {
        case .canceled: .cancelled
        case .network: .noConnection
        // The host gives every failure to download the code of any other, and Node's words for one that reached nothing.
        case _ where failure.reason.contains("fetch failed"): .noConnection
        case .hostTooOld: .hostNotUpdated(failure.summary)
        case .bridgeUnsupported: .needsNewerMacOS
        case .bridgePutBack: .putBack
        case .bridgeRefused: .refused(failure.summary)
        default: .notInstalled(failure.summary)
        }
    }

    /// Turns the connector host's daily check for a newer release on or off.
    func setHostDailyUpdates(_ on: Bool) async {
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
    /// Nothing is removed or forgotten unless the host is still as This Mac showed it, and as it was when the person was
    /// asked (`asked`). The host the Marfa is asked to forget is the one read just before it is removed.
    ///
    /// A host whose state can't be read is taken to be the linked host This Mac last read. When the host is linked to
    /// another Marfa, or its Marfa does not forget it, the host stays listed there, and This Mac says so:
    /// ``retryUnlisting(on:)`` asks again. A build that may not touch the person's own connector host removes nothing
    /// while the person's runs.
    func removeHost(on control: (any MarfaControl)?, asShown asked: ProgramFacts? = nil) async {
        guard let host, jobs[.host] == nil else { return }
        if let asked, asked != ProgramFacts(connectorHost) {
            changedSinceShown = true
            return
        }
        let shownStatus: ConnectorHostStatus?
        switch connectorHost {
        case .installed(let read): shownStatus = read
        case .unreadable: shownStatus = nil
        default: return
        }
        let shown = ProgramFacts(connectorHost)
        hostProblem = nil
        changedSinceShown = false
        connectorHost = .removing(shownStatus)
        await startJob(.host, .removingHost) { [self] in
            guard let found = await readHost(host, stillAs: shown, open: control?.address) else { return }
            let status: ConnectorHostStatus? = if case .installed(let read) = found { read } else { nil }
            if await personsHostIsLoaded() {
                hostProblem = .personsHostRuns
                connectorHost = found
                return
            }
            do throws(InstallFailure) {
                try await host.remove()
            } catch {
                hostProblem = .notRemoved(error)
                connectorHost = await state(of: host)
                return
            }
            hostCheck = nil
            let listed: StillListed? =
                if let status {
                    status.linked ? status.id.map { StillListed(id: $0, origin: status.origin) } : nil
                } else {
                    hostRecords.last
                }
            guard let listed else {
                if status == nil { hostProblem = .removedListingUnknown }
                connectorHost = listedState(open: control?.address)
                return
            }
            keep(listed)
            guard let control, SameMarfa.matches(listed.origin, control.address) else {
                connectorHost = .stillListed(listed)
                return
            }
            connectorHost = await unlisted(listed, on: control)
        }.value
    }

    /// Asks the open Marfa again to forget a host taken off this Mac.
    func retryUnlisting(on control: any MarfaControl) async {
        guard jobs[.host] == nil, case .stillListed(let listed) = connectorHost,
            SameMarfa.matches(listed.origin, control.address)
        else { return }
        connectorHost = .unlisting(listed)
        await startJob(.host, .removingHost) { [self] in
            connectorHost = await unlisted(listed, on: control)
        }.value
    }

    /// Asks the Marfa to forget `listed`, then shows the next host still listed, or `listed` when the Marfa kept it.
    private func unlisted(_ listed: StillListed, on control: any MarfaControl) async -> HostState {
        await unlist(listed, on: control) ? listedState(open: control.address) : .stillListed(listed)
    }

    /// Asks the Marfa to forget `listed`, forgets it here once the Marfa has, and says whether it did.
    ///
    /// When This Mac already shows `listed` as an install that did not finish, why the Marfa did not forget it is kept
    /// as ``HostProblem/notForgotten(_:)``.
    private func unlist(_ listed: StillListed, on control: any MarfaControl) async -> Bool {
        do throws(ControlFailure) {
            try await control.deleteConnectorHost(id: listed.id)
        } catch {
            guard error.isNotFound else {
                if unfinishedHost?.listed == listed { hostProblem = .notForgotten(error.reason) }
                return false
            }
        }
        forget(listed)
        return true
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
