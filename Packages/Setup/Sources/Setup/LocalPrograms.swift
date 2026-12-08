import Foundation
import MarfaInstall
import Observation

/// What installs Marfa on this Mac: `LocalMarfa`, or a stand-in in a test.
public protocol MarfaInstalling: Sendable {
    var configuration: InstallConfiguration { get }
    func install(progress: @escaping @Sendable (LocalMarfa.Progress) -> Void) async throws(InstallFailure)
        -> InstallReport
    func setupLink() async throws(InstallFailure) -> SetupLink?
}

extension LocalMarfa: MarfaInstalling {}

/// The programs Marfa Browser installs on this Mac, and the work under way on them, for the whole app.
///
/// An install goes on when the window that started it closes, so every window that shows it reads the same state.
@MainActor
@Observable
public final class LocalPrograms {
    /// A step of installing Marfa, in order.
    public enum Stage: Int, Sendable, Hashable, Comparable {
        case downloading
        case installing
        case starting

        public static func < (lhs: Stage, rhs: Stage) -> Bool { lhs.rawValue < rhs.rawValue }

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
        public init(_ stage: InstallFailure.Stage) {
            switch stage {
            case .downloading: self = .downloading
            case .installing: self = .installing
            default: self = .starting
            }
        }
    }

    /// Where installing Marfa stands.
    public enum MarfaWork: Sendable, Hashable {
        /// Nothing has been asked since the app started.
        case idle
        /// Installing, at this stage.
        case installing(Stage)
        /// The last install did not finish.
        case failed(InstallFailure)
        /// The last install finished, and Marfa runs.
        case installed(InstallReport)
    }

    /// Where installing Marfa stands.
    public private(set) var marfa = MarfaWork.idle
    /// What the install script warned of in the last install, such as that it could not check who made the release.
    public private(set) var warnings: [String] = []
    /// Where Marfa is installed, or `nil` when this build may not install it.
    public var configuration: InstallConfiguration? { installer?.configuration }

    private let installer: (any MarfaInstalling)?
    private var run: (id: UUID, task: Task<Result<InstallReport, InstallFailure>, Never>)?

    /// - Parameter installer: What installs Marfa, or `nil` when this build may not install it.
    public init(installer: (any MarfaInstalling)?) {
        self.installer = installer
    }

    /// Installs Marfa and starts it, or waits for the install already under way.
    ///
    /// An install of a build that may not install returns a refusal and changes nothing.
    public func installMarfa() async -> Result<InstallReport, InstallFailure> {
        if let run { return await run.task.value }
        guard let installer else {
            return .failure(InstallFailure(stage: .downloading, kind: .notStarted, reason: ""))
        }
        let id = UUID()
        marfa = .installing(.downloading)
        warnings = []
        let task = Task { [weak self] () -> Result<InstallReport, InstallFailure> in
            do throws(InstallFailure) {
                let report = try await installer.install { progress in
                    Task { @MainActor in self?.report(progress, run: id) }
                }
                return .success(report)
            } catch {
                return .failure(error)
            }
        }
        run = (id, task)
        let result = await task.value
        if self.run?.id == id {
            self.run = nil
            switch result {
            case .success(let report): marfa = .installed(report)
            case .failure(let failure): marfa = .failed(failure)
            }
        }
        return result
    }

    /// Stops the install under way, and every program it started, without waiting for it to end.
    public func cancelInstall() {
        run?.task.cancel()
    }

    /// Whether an install is under way.
    public var isInstalling: Bool { run != nil }

    /// What a quit asks while Marfa installs, in the setup window's words.
    public static var quitQuestion: InstallQuitQuestion {
        InstallQuitQuestion(
            title: Words.quitTitle.string, message: Words.quitMessage.string, quit: Words.actionQuit.string,
            dontQuit: Words.actionDontQuit.string)
    }

    /// Decides a quit: while Marfa installs, `ask` puts ``quitQuestion`` first, then `rest` decides the rest of the
    /// quit, such as the app's unsaved text.
    ///
    /// Once both say quit, the install stops, and this returns only after it has ended, so no program it started
    /// outlives the app. Don't Quit at either question leaves the install going, and the install goes on while
    /// `ask` waits for the answer.
    public func decideQuit(
        asking ask: @MainActor (InstallQuitQuestion) async -> Bool, then rest: @MainActor () async -> Bool
    ) async -> Bool {
        if isInstalling, !(await ask(Self.quitQuestion)) { return false }
        guard await rest() else { return false }
        await stopInstalling()
        return true
    }

    /// Stops the install under way, and returns once it and every program it started have ended.
    public func stopInstalling() async {
        guard let run else { return }
        run.task.cancel()
        _ = await run.task.value
    }

    /// A new one-time link that claims the Marfa installed here, or `nil` once it has an owner.
    public func freshSetupLink() async throws(InstallFailure) -> URL? {
        guard let installer else { return nil }
        return try await installer.setupLink()?.url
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

/// The alert a quit shows while Marfa installs.
public struct InstallQuitQuestion: Sendable, Hashable {
    public let title: String
    public let message: String
    public let quit: String
    public let dontQuit: String
}

extension LocalPrograms {
    /// The programs of this Mac's own Marfa: `marfa` in `~/.local/bin` and the server in `~/marfa-server`, started at
    /// login.
    public static func onThisMac() -> LocalPrograms {
        LocalPrograms(installer: LocalMarfa())
    }

    /// The programs in the test root ``testConfiguration(environment:)`` names, or none to install when it names none.
    public static func inTestRoot(environment: [String: String]) -> LocalPrograms {
        LocalPrograms(installer: testConfiguration(environment: environment).map { LocalMarfa(configuration: $0) })
    }

    /// Where a build that may not touch the person's own Marfa installs, or `nil` without all three settings.
    ///
    /// The settings are `local-install.sh`'s `MARFA_INSTALL_TEST_ROOT`, `MARFA_INSTALL_TEST_NAME` and
    /// `MARFA_INSTALL_TEST_PORT`.
    ///
    /// The programs go in `<root>/bin` and the server in `<root>/marfa-server`, and Marfa does not start at login.
    public static func testConfiguration(environment: [String: String]) -> InstallConfiguration? {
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
