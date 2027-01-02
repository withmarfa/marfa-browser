import AppleBridgeControl
import BrowserCore
import Foundation
import MarfaInstall
import Observation
import os

/// What installs and looks after Marfa on this Mac: `LocalMarfa`, or a stand-in in a test.
protocol MarfaInstalling: Sendable {
    var configuration: InstallConfiguration { get }
    /// Installs Marfa as `configuration` says and starts it: `configuration` is this installer's own, or a copy of it
    /// with another release or folder, or without the release's proof.
    func install(
        _ configuration: InstallConfiguration, passingOver missing: [FoundMarfa],
        progress: @escaping @Sendable (LocalMarfa.Progress) -> Void
    ) async throws(InstallFailure) -> InstallReport
    func installPrograms(for marfa: FoundMarfa, progress: @escaping @Sendable (LocalMarfa.Progress) -> Void)
        async throws(InstallFailure)
    /// Moves `marfa` to the release of its programs, and starts it.
    func upgrade(_ marfa: FoundMarfa) async throws(InstallFailure) -> UpgradeReport
    func setupLink(for marfa: FoundMarfa) async throws(InstallFailure) -> SetupLink?
    func status(showing marfa: FoundMarfa?) async throws(InstallFailure) -> LocalMarfa.Status
    func start(_ marfa: FoundMarfa) async throws(InstallFailure)
    func stop(_ marfa: FoundMarfa) async throws(InstallFailure)
    /// Takes `marfa` off this Mac, and answers the folder that keeps its data and settings.
    func removeKeepingData(_ marfa: FoundMarfa) async throws(InstallFailure) -> URL
}

extension LocalMarfa: MarfaInstalling {
    func install(
        _ configuration: InstallConfiguration, passingOver missing: [FoundMarfa],
        progress: @escaping @Sendable (Progress) -> Void
    ) async throws(InstallFailure) -> InstallReport {
        try await LocalMarfa(configuration: configuration).install(passingOver: missing, progress: progress)
    }

    func removeKeepingData(_ marfa: FoundMarfa) async throws(InstallFailure) -> URL {
        try await remove(marfa).keptFolder
    }
}

/// The programs Marfa Browser installs on this Mac, and the work under way on them, for the whole app.
///
/// An install, an update or a removal goes on when the window or page that started it closes, so every window that
/// shows it reads the same state. What This Mac shows, and the work it starts, are in `LocalPrograms+ThisMac.swift`.
@MainActor
@Observable
public final class LocalPrograms {
    /// A step of installing Marfa, in order.
    enum Stage: Int, Sendable, Hashable, Comparable {
        case downloading
        case installing
        case starting

        static func < (lhs: Stage, rhs: Stage) -> Bool { lhs.rawValue < rhs.rawValue }

        /// The stage a progress report begins, or `nil` for a report that is not a stage, such as a warning.
        init?(_ progress: LocalMarfa.Progress) {
            switch progress {
            case .downloading: self = .downloading
            case .installing: self = .installing
            case .starting: self = .starting
            case .warning: return nil
            }
        }

        /// The stage a failure stopped at.
        init(_ stage: InstallFailure.Stage) {
            switch stage {
            case .downloading: self = .downloading
            case .installing: self = .installing
            default: self = .starting
            }
        }
    }

    /// Where installing Marfa stands.
    enum MarfaWork: Sendable, Hashable {
        /// Nothing has been asked since the app started.
        case idle
        /// Installing, at this stage.
        case installing(Stage)
        /// The last install did not finish.
        case failed(InstallFailure)
        /// The last install finished, and Marfa runs. One that only replaced its programs has no report.
        case installed(InstallReport?)
    }

    /// An install that did not finish.
    struct StoppedInstall: Error, Sendable, Equatable {
        let failure: InstallFailure
        /// The release it was installing, or `nil` when it stopped before it knew.
        let release: String?
    }

    /// Where installing Marfa stands.
    private(set) var marfa = MarfaWork.idle
    /// What the install script warned of in the last install, such as that it could not check who made the release.
    private(set) var warnings: [String] = []
    /// Where Marfa is installed, or `nil` when this build may not install it.
    public var configuration: InstallConfiguration? { installer?.configuration }

    /// Marfa on this Mac as setup or This Mac last read it, and the work under way on it.
    var thisMacMarfa = MarfaState.unknown
    /// Why the last thing asked of Marfa on this Mac did not happen, or how its last update ended badly.
    public internal(set) var marfaProblem: MarfaProblem?
    /// The open Marfa's own update status, while the open Marfa is this Mac's.
    public internal(set) var serverUpdate: ServerUpdate?
    /// The connector host on this Mac as This Mac last read it, and the work under way on it.
    var connectorHost = HostState.unknown
    /// The host the Marfa made for the last install that did not finish, while its Marfa still lists it.
    var unfinishedHost: UnfinishedHost? {
        didSet {
            if unfinishedHost == nil, case .notForgotten = hostProblem { hostProblem = nil }
        }
    }
    /// The connector host's newest release, as the last check found it.
    public internal(set) var hostCheck: HostUpdateCheck?
    /// Why the last thing asked of the connector host did not happen.
    public internal(set) var hostProblem: HostProblem?
    /// Whether a check for a newer connector host is under way.
    public internal(set) var isCheckingHost = false
    /// The daily check's setting while a change to it is under way.
    public internal(set) var dailyUpdatesChange: Bool?
    /// Whether This Mac is reading a connector host it has just installed again until its service starts it, so the
    /// host is not shown as stopped meanwhile.
    var isStartingHost = false
    /// Whether the last install, stop or removal asked for did nothing, because the program was no longer as This Mac
    /// showed it.
    var changedSinceShown = false
    /// What the last install of the connector host found or left, which This Mac holds a read against while it shows
    /// how that install ended.
    @ObservationIgnored var hostLeft = ProgramFacts.absent
    @ObservationIgnored var keptFolderInMemory: String?
    /// The Marfas whose folders are missing that the person chose to set up a new one beside.
    @ObservationIgnored private var passedOver: [FoundMarfa] = []
    /// How Homebrew does what was last asked of a Marfa that it manages.
    var homebrewAnswer: HomebrewAnswer?
    /// The read of this Mac under way.
    @ObservationIgnored var reading: Task<Void, Never>?

    let installer: (any MarfaInstalling)?
    let host: (any ConnectorHostInstalling)?
    let hostArguments: [String]
    let records: UserDefaults?
    let personsHostIsLoaded: @Sendable () async -> Bool
    let hasBridge: () -> Bool
    @ObservationIgnored var hostRecordsInMemory: [StillListed] = []
    let pollInterval: Duration
    let updateLimit: Duration
    let hostStartLimit: Duration
    let forgetLimitAtQuit: Duration
    let now: @Sendable () -> Date
    var jobs: [JobSlot: Job] = [:]
    @ObservationIgnored var marfaReads = 0
    @ObservationIgnored var hostReads = 0
    @ObservationIgnored var hasCheckedHost = false
    @ObservationIgnored var hostStart: (id: UUID, task: Task<Void, Never>)?
    private var run: (id: UUID, task: Task<Result<InstallReport?, StoppedInstall>, Never>)?

    /// - Parameters:
    ///   - installer: What installs Marfa, or `nil` when this build may not install it.
    ///   - host: What installs the connector host, or `nil` when this build may not install it.
    ///   - hostArguments: What the host's installer takes after its link, such as `--no-service`.
    ///   - records: The app's settings, which keep each Marfa's linked connector host this Mac had until that Marfa
    ///     forgets it; `nil` keeps them only while the app runs.
    ///   - hasBridge: Whether this Mac has an Apple bridge that the host may update; a build that may not touch the
    ///     person's own has none.
    ///   - personsHostIsLoaded: Whether the person's own connector host runs, which a build that may not touch it never
    ///     removes a host beside.
    ///   - pollInterval: How long to wait between reads of an update under way, and of a connector host whose service
    ///     is starting.
    ///   - updateLimit: How long an update may take before This Mac stops waiting for its outcome.
    ///   - hostStartLimit: How long This Mac reads a connector host it has just installed again while its service has
    ///     not started it, before it shows the host as stopped.
    ///   - forgetLimitAtQuit: How long a quit that stops a host install waits for the Marfa to say which host it is
    ///     making, and then to forget it.
    init(
        installer: (any MarfaInstalling)?, host: (any ConnectorHostInstalling)? = nil, hostArguments: [String] = [],
        records: UserDefaults? = nil, personsHostIsLoaded: @escaping @Sendable () async -> Bool = { false },
        hasBridge: @escaping () -> Bool = { false },
        pollInterval: Duration = .seconds(2), updateLimit: Duration = .seconds(900),
        hostStartLimit: Duration = .seconds(60), forgetLimitAtQuit: Duration = .seconds(5),
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.installer = installer
        self.host = host
        self.hostArguments = hostArguments
        self.records = records
        self.personsHostIsLoaded = personsHostIsLoaded
        self.hasBridge = hasBridge
        self.pollInterval = pollInterval
        self.updateLimit = updateLimit
        self.hostStartLimit = hostStartLimit
        self.forgetLimitAtQuit = forgetLimitAtQuit
        self.now = now
    }

    /// Installs Marfa and starts it, or waits for the install already under way.
    ///
    /// It installs the newest release and runs nothing until the release's proof of who made it is checked, unless
    /// `unchecked` names a release: then it installs that release without its proof, which happens only when the
    /// person chose to install a release whose proof could not be downloaded. An install of a build that may not
    /// install returns a refusal and changes nothing.
    ///
    /// It goes on with the data of a Marfa taken off this Mac, in the folder that kept it. While the Marfa shown has
    /// its folder missing, the new one goes beside it, in a folder and under a name that nothing has.
    func installMarfa(unchecked release: String? = nil) async -> Result<InstallReport?, StoppedInstall> {
        let missing: FoundMarfa? = if case .missing(let found) = thisMacMarfa { found } else { nil }
        if let missing, !passedOver.contains(missing) { passedOver.append(missing) }
        return await run(unchecked: release) { [passedOver] installer, configuration, progress throws(InstallFailure) in
            var configuration = configuration
            if case .removed(let folder, _) = self.thisMacMarfa { configuration.serverFolder = folder }
            let places = missing == nil ? [configuration] : Self.places(for: configuration, beside: passedOver)
            var inUse: InstallFailure?
            for place in places {
                do throws(InstallFailure) {
                    return try await installer.install(place, passingOver: passedOver, progress: progress)
                } catch {
                    // Refused before anything was downloaded, so another name can be tried.
                    guard missing != nil, case .nameInUse = error.kind, error.stage == .downloading else { throw error }
                    inUse = error
                }
            }
            throw inUse ?? Self.changed
        }
    }

    /// Replaces the programs of the Marfa shown with the newest release's, once that release's proof of who made it
    /// holds, then moves the Marfa to that release and starts it.
    ///
    /// It has no report when it ends well.
    func upgradeMarfa() async -> Result<InstallReport?, StoppedInstall> {
        guard let found = thisMacMarfa.found else {
            return .failure(StoppedInstall(failure: Self.changed, release: nil))
        }
        return await run(unchecked: nil) { installer, _, progress throws(InstallFailure) in
            try await installer.installPrograms(for: found, progress: progress)
            progress(.starting)
            _ = try await installer.upgrade(found)
            return nil
        }
    }

    /// What ends an install once this Mac is no longer as it was shown.
    private static let changed = InstallFailure(
        stage: .downloading, kind: .marfaChanged, reason: Words.thisMacChanged.string)

    /// Where a new Marfa can go beside the `missing` ones: the folder and name of `configuration` while nothing has
    /// that folder, then numbered ones.
    ///
    /// A missing Marfa takes its own folder when its disk is connected again.
    private static func places(for configuration: InstallConfiguration, beside missing: [FoundMarfa])
        -> [InstallConfiguration]
    {
        let taken = missing.map(\.folder.standardizedFileURL.path)
        return (1...9).map { number in
            guard number > 1 else { return configuration }
            var place = configuration
            place.name += "-\(number)"
            let folder = configuration.serverFolder
            place.serverFolder = folder.deletingLastPathComponent().appending(
                path: "\(folder.lastPathComponent)-\(number)", directoryHint: .isDirectory)
            return place
        }.filter {
            let path = $0.serverFolder.standardizedFileURL.path
            return !taken.contains(path) && !FileManager.default.fileExists(atPath: path)
        }
    }

    /// Runs `body`, which installs Marfa or replaces its programs, or waits for the one already under way.
    ///
    /// It runs nothing unless this Mac is still as it was shown.
    private func run(
        unchecked release: String?,
        _ body:
            @escaping @MainActor (
                any MarfaInstalling, InstallConfiguration, @escaping @Sendable (LocalMarfa.Progress) -> Void
            ) async throws(InstallFailure) -> InstallReport?
    ) async -> Result<InstallReport?, StoppedInstall> {
        if let run { return await run.task.value }
        if let job = jobs[.marfa], job.work == .removingMarfa { await job.task.value }
        if let run { return await run.task.value }
        guard let installer else {
            let failure = InstallFailure(stage: .downloading, kind: .notStarted, reason: "")
            return .failure(StoppedInstall(failure: failure, release: nil))
        }
        let shown = thisMacMarfa
        let known = Set([ProgramFacts(shown)] + passedOver.map { ProgramFacts(.missing($0)) })
        var configuration = installer.configuration
        if let release {
            configuration.release = release
            configuration.requireReleaseProof = false
        }
        let id = UUID()
        marfa = .installing(.downloading)
        warnings = []
        let task = Task { [configuration] () -> Result<InstallReport?, StoppedInstall> in
            // Progress reaches `report` in tasks of its own, which may run only after the install has ended, so the
            // release is kept here.
            let installing = OSAllocatedUnfairLock(initialState: configuration.release)
            let found = await marfaState(installer)
            if Task.isCancelled {
                let canceled = InstallFailure(stage: .downloading, kind: .canceled, reason: ErrorWords.stopped)
                return .failure(StoppedInstall(failure: canceled, release: nil))
            }
            guard known.contains(ProgramFacts(found)) else {
                thisMacMarfa = found
                return .failure(StoppedInstall(failure: Self.changed, release: nil))
            }
            let result: Result<InstallReport?, StoppedInstall>
            var showing: FoundMarfa? = if case .missing = shown { nil } else { shown.found }
            do throws(InstallFailure) {
                let report = try await body(installer, configuration) { progress in
                    if case .downloading(let release?) = progress { installing.withLock { $0 = release } }
                    Task { @MainActor in self.report(progress, run: id) }
                }
                if let report {
                    showing = FoundMarfa(report, programs: configuration)
                    keptFolder = nil
                    passedOver = []
                }
                marfaProblem = nil
                result = .success(report)
            } catch {
                result = .failure(StoppedInstall(failure: error, release: installing.withLock { $0 }))
                if case .installMissing(let another) = error.kind {
                    thisMacMarfa = .missing(another)
                    return result
                }
            }
            // A task of its own: a read in a stopped one fails.
            thisMacMarfa = await Task { [showing] in await marfaState(installer, showing: showing) }.value
            return result
        }
        run = (id, task)
        let result = await task.value
        if self.run?.id == id {
            self.run = nil
            switch result {
            case .success(let report): marfa = .installed(report)
            case .failure(let stop): marfa = .failed(stop.failure)
            }
        }
        return result
    }

    /// Stops the install under way, and every program it started, without waiting for it to end.
    func cancelInstall() {
        run?.task.cancel()
    }

    /// Whether an install is under way.
    var isInstalling: Bool { run != nil }

    /// What a quit asks while Marfa installs, in the setup window's words.
    public static var quitQuestion: InstallQuitQuestion {
        InstallQuitQuestion(
            title: Words.quitTitle.string, message: Words.quitMessage.string, quit: Words.actionQuit.string,
            dontQuit: Words.actionDontQuit.string)
    }

    /// Whether work is under way that a quit asks about first: installing Marfa, or installing, updating or removing a
    /// program from This Mac.
    public var hasWorkToFinish: Bool { quitQuestion != nil }

    /// What a quit asks about the work under way, or `nil` when nothing under way needs asking about.
    public var quitQuestion: InstallQuitQuestion? {
        if isInstalling { return Self.quitQuestion }
        let asking = jobs.values.map(\.work).filter(\.asksAtQuit)
        guard let work = asking.first else { return nil }
        let (title, message): (Words, Words) =
            switch work {
            case .installingHost: (.quitHostInstallTitle, .quitHostInstallMessage)
            case .updatingHost: (.quitHostUpdateTitle, .quitHostUpdateMessage)
            case .removingHost: (.quitHostRemoveTitle, .quitRemoveMessage)
            case .installingBridge: (.quitBridgeInstallTitle, .quitBridgeInstallMessage)
            default: (.quitMarfaRemoveTitle, .quitRemoveMessage)
            }
        return InstallQuitQuestion(
            title: title.string, message: message.string, quit: Words.actionQuit.string,
            dontQuit: Words.actionDontQuit.string)
    }

    /// Stops the install and every piece of This Mac's work under way, and returns once they and every program they
    /// started have ended.
    public func stopWork() async {
        run?.task.cancel()
        for job in jobs.values { job.task.cancel() }
        hostStart?.task.cancel()
        if let run { _ = await run.task.value }
        for job in jobs.values { await job.task.value }
        await hostStart?.task.value
    }

    /// A new one-time link that claims the Marfa on this Mac, or `nil` once it has an owner.
    func freshSetupLink() async throws(InstallFailure) -> URL? {
        guard let installer, let found = thisMacMarfa.found else { return nil }
        return try await installer.setupLink(for: found)?.url
    }

    #if DEBUG
    // Sets where installing stands, for previews and the render tests.
    func show(_ work: MarfaWork, warnings: [String] = []) {
        marfa = work
        self.warnings = warnings
    }
    #endif

    // Progress reports arrive in tasks of their own, so one can come after a later one, or after the install ended.
    private func report(_ progress: LocalMarfa.Progress, run id: UUID) {
        guard run?.id == id else { return }
        if case .warning(let warning) = progress {
            if !warnings.contains(warning) { warnings.append(warning) }
            return
        }
        guard let stage = Stage(progress), case .installing(let current) = marfa, current < stage else { return }
        marfa = .installing(stage)
    }
}

/// The alert a quit shows while work on this Mac's programs is under way.
public struct InstallQuitQuestion: Sendable, Hashable {
    public let title: String
    public let message: String
    public let quit: String
    public let dontQuit: String
}

extension LocalPrograms {
    // periphery:ignore - the app calls it only in a Release build, which the index does not hold.
    /// The programs of this Mac's own Marfa: `marfa` in `~/.local/bin` and the server in `~/marfa-server`, started at
    /// login, and the connector host as its own installer puts it.
    public static func onThisMac(records: UserDefaults) -> LocalPrograms {
        let bridge = BridgeService(home: BridgeHome.resolve(environment: [:]))
        return LocalPrograms(
            installer: LocalMarfa(), host: LocalConnectorHost(), records: records,
            hasBridge: { bridge.installedCopy != nil })
    }

    /// The programs in the test root ``testConfiguration(environment:)`` names, or none to install when it names none,
    /// and the connector host in the home ``testHostConfiguration(environment:)`` names, with no service.
    ///
    /// It never removes that host while the person's own runs: a host's uninstall can stop the service of the
    /// person's own host, whatever home it runs with.
    public static func inTestRoot(environment: [String: String], records: UserDefaults? = nil) -> LocalPrograms {
        LocalPrograms(
            installer: testConfiguration(environment: environment).map { LocalMarfa(configuration: $0) },
            host: testHostConfiguration(environment: environment).map { LocalConnectorHost(configuration: $0) },
            hostArguments: ["--no-service"], records: records,
            personsHostIsLoaded: { await LaunchJob.isLoaded(LaunchJob.connectorHost) })
    }

    /// Where a build that may not touch the person's own connector host installs one.
    ///
    /// It is `nil` without `MARFA_INSTALL_TEST_HOME`. The host goes in the folder it names, as if that were the
    /// person's home.
    static func testHostConfiguration(environment: [String: String]) -> InstallConfiguration? {
        guard let home = environment["MARFA_INSTALL_TEST_HOME"], !home.isEmpty else { return nil }
        return InstallConfiguration(home: URL(filePath: home, directoryHint: .isDirectory))
    }

    /// Where a build that may not touch the person's own Marfa installs, or `nil` without all three settings.
    ///
    /// The settings are `MARFA_INSTALL_TEST_ROOT`, `MARFA_INSTALL_TEST_NAME` and `MARFA_INSTALL_TEST_PORT`.
    ///
    /// The programs go in `<root>/bin` and the server in `<root>/marfa-server`, and Marfa does not start at login.
    static func testConfiguration(environment: [String: String]) -> InstallConfiguration? {
        guard let root = environment["MARFA_INSTALL_TEST_ROOT"], !root.isEmpty,
            let name = environment["MARFA_INSTALL_TEST_NAME"], !name.isEmpty,
            let port = environment["MARFA_INSTALL_TEST_PORT"].flatMap(UInt16.init)
        else { return nil }
        let folder = URL(filePath: root, directoryHint: .isDirectory)
        var configuration = InstallConfiguration()
        configuration.programs = folder.appending(path: "bin", directoryHint: .isDirectory)
        configuration.serverFolder = folder.appending(path: "marfa-server", directoryHint: .isDirectory)
        configuration.name = name
        configuration.port = port
        configuration.autostart = false
        return configuration
    }

    /// Whether the app at `bundle` is in `/Applications` or the Applications folder in `home`, where Marfa's service
    /// can find it after an update.
    public static func isInApplications(_ bundle: URL, home: URL) -> Bool {
        let folder = bundle.standardizedFileURL.resolvingSymlinksInPath().deletingLastPathComponent().path(
            percentEncoded: false)
        let places = [
            URL(filePath: "/Applications", directoryHint: .isDirectory),
            home.appending(path: "Applications", directoryHint: .isDirectory),
        ].map { $0.standardizedFileURL.resolvingSymlinksInPath().path(percentEncoded: false) }
        return places.contains { $0.trimmingSuffix("/") == folder.trimmingSuffix("/") }
    }
}

extension String {
    fileprivate func trimmingSuffix(_ suffix: String) -> String {
        hasSuffix(suffix) ? String(dropLast(suffix.count)) : self
    }
}

/// A job launchd runs for this user.
enum LaunchJob {
    /// The label of the person's own connector host.
    static let connectorHost = "so.marfa.connector-host"

    /// Whether launchd has the job `label` loaded in this user's session, as `launchctl print` reads it; `true` when it
    /// can't tell.
    @concurrent static func isLoaded(_ label: String) async -> Bool {
        let process = Process()
        process.executableURL = URL(filePath: "/bin/launchctl")
        process.arguments = ["print", "gui/\(getuid())/\(label)"]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return true
        }
        process.waitUntilExit()
        return process.terminationStatus == 0
    }
}
