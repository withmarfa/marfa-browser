import Foundation
import Marfa
import MarfaInstall
import Synchronization
import Testing

@testable import Setup

/// Returns once the main-actor tasks started before the call have had their turns.
@MainActor
func afterPendingTasks() async {
    await Task { @MainActor in }.value
}

/// A report as `marfa server install --access local --json --yes` prints it for a new install.
func report(claimed: Bool = false, keepSettingsFile: Bool = true, backups: String = "off") throws -> InstallReport {
    let link = claimed ? "null" : "\"http://localhost:8613/setup#handoff=ticket\""
    let text = """
        {"changed": true, "dir": "/Users/me/marfa-server", "name": "marfa", "release": "0.0.137",
         "runtime": "native", "address": "http://localhost:8613", "host": "mac", "port": 8613,
         "local_address": "http://localhost:8613", "access": "local", "keep_settings_file": \(keepSettingsFile),
         "settings": "managed", "autostart": true, "backups": {"status": "\(backups)"},
         "claimed": \(claimed), "setup_url": \(link), "setup_expires_at": "2026-12-08T10:05:00Z"}
        """
    return try JSONDecoder().decode(InstallReport.self, from: Data(text.utf8))
}

/// How an install of Marfa 0.0.157 that requires the release's proof ends when the proof can't be downloaded.
let marfaProofUnavailable = InstallFailure(
    stage: .downloading, kind: .proofUnavailable,
    reason: "The proof of who made Marfa release 0.0.157 could not be fetched, so nothing was installed.")

func setupLink(_ ticket: String) throws -> SetupLink {
    let text = #"{"url": "http://localhost:8613/setup#handoff=\#(ticket)", "expires_at": "2026-12-08T10:10:00Z"}"#
    return try JSONDecoder().decode(SetupLink.self, from: Data(text.utf8))
}

/// An installer whose install runs only as far as the test lets it, step by step.
final class SteppedInstaller: MarfaInstalling {
    let configuration = InstallConfiguration(home: URL(filePath: "/tmp/setup-tests", directoryHint: .isDirectory))
    private let steps: AsyncStream<Step>
    private let next: AsyncStream<Step>.Continuation
    private let links = Mutex<[SetupLink?]>([])
    private let linkFailure = Mutex<InstallFailure?>(nil)
    private let installs = Mutex<[InstallConfiguration]>([])
    private let newestRelease = Mutex<String?>(nil)
    private let linksAsked = Mutex(0)
    private let cancels = Mutex(false)
    private let ends = Mutex(false)
    private let left = Mutex<LocalMarfa.Status>(.notInstalled)

    enum Step: Sendable {
        case progress(LocalMarfa.Progress)
        case finish(InstallReport)
        case fail(InstallFailure)
    }

    init() {
        (steps, next) = AsyncStream.makeStream(of: Step.self)
    }

    func send(_ step: Step) { next.yield(step) }

    func giveLinks(_ given: [SetupLink?]) { links.withLock { $0 = given } }

    func failLinks(_ failure: InstallFailure) { linkFailure.withLock { $0 = failure } }

    /// The release a lookup of the newest finds.
    ///
    /// An install reports it, or the release it was given, as it begins, as `LocalMarfa` does.
    var newest: String? {
        get { newestRelease.withLock { $0 } }
        set { newestRelease.withLock { $0 = newValue } }
    }

    var installCount: Int { installs.withLock { $0.count } }

    /// Whether each install asked for the release's proof, in order.
    var proofRequired: [Bool] { installs.withLock { $0.map(\.requireReleaseProof) } }

    /// The release each install was given, in order, or `nil` for one that installs the newest.
    var releases: [String?] { installs.withLock { $0.map(\.release) } }

    var linkCount: Int { linksAsked.withLock { $0 } }

    /// Whether the install was asked to stop; it stops only at its next step, as a real run ends only once its
    /// programs have.
    var wasCanceled: Bool { cancels.withLock { $0 } }

    /// Whether the last install has returned.
    var hasEnded: Bool { ends.withLock { $0 } }

    func install(
        _ configuration: InstallConfiguration, passingOver missing: [FoundMarfa],
        progress: @escaping @Sendable (LocalMarfa.Progress) -> Void
    ) async throws(InstallFailure) -> InstallReport {
        installs.withLock { $0.append(configuration) }
        if let release = configuration.release ?? newest { progress(.downloading(release: release)) }
        let result = await withTaskCancellationHandler {
            await runSteps(progress: progress)
        } onCancel: {
            cancels.withLock { $0 = true }
        }
        ends.withLock { $0 = true }
        let report = try result.get()
        if let status = try? serverStatus(claimed: report.claimed) { left.withLock { $0 = .installed(status) } }
        return report
    }

    func installPrograms(for marfa: FoundMarfa, progress: @escaping @Sendable (LocalMarfa.Progress) -> Void)
        async throws(InstallFailure)
    {}

    func upgrade(_ marfa: FoundMarfa) async throws(InstallFailure) -> UpgradeReport {
        throw InstallFailure(stage: .upgrade, kind: .refused, reason: "These tests update nothing.")
    }

    // An `AsyncStream` ends its loop at once when its task is canceled, so the steps run in a task of their own and
    // the cancel is seen only at the next step.
    private func runSteps(progress: @escaping @Sendable (LocalMarfa.Progress) -> Void) async
        -> Result<InstallReport, InstallFailure>
    {
        await Task { [self] in
            let canceled = InstallFailure(stage: .downloading, kind: .canceled, reason: "")
            for await step in steps {
                if wasCanceled { return .failure(canceled) }
                switch step {
                case .progress(let stage): progress(stage)
                case .finish(let report): return .success(report)
                case .fail(let failure): return .failure(failure)
                }
            }
            return .failure(canceled)
        }.value
    }

    func setupLink(for marfa: FoundMarfa) async throws(InstallFailure) -> SetupLink? {
        linksAsked.withLock { $0 += 1 }
        if let failure = linkFailure.withLock({ $0 }) { throw failure }
        return links.withLock { $0.isEmpty ? nil : $0.removeFirst() }
    }

    func status(showing marfa: FoundMarfa?) async throws(InstallFailure) -> LocalMarfa.Status { left.withLock { $0 } }

    func start(_ marfa: FoundMarfa) async throws(InstallFailure) {}

    func stop(_ marfa: FoundMarfa) async throws(InstallFailure) {}

    func removeKeepingData(_ marfa: FoundMarfa) async throws(InstallFailure) -> URL { marfa.folder }
}

/// The browser, as the setup window opens it: each request waits until the test answers it.
@MainActor
final class FakeBrowser {
    private(set) var requests: [SignInRequest] = []
    private var waiting: [CheckedContinuation<SignInOutcome, Never>] = []

    var open: SignInBrowser {
        { [self] request in
            requests.append(request)
            return await withTaskCancellationHandler {
                await withCheckedContinuation { waiting.append($0) }
            } onCancel: {
                Task { @MainActor in self.answer(.canceled) }
            }
        }
    }

    var isWaiting: Bool { !waiting.isEmpty }

    /// How many requests still wait for an answer.
    var waitingCount: Int { waiting.count }

    /// Answers the oldest request still waiting.
    func answer(_ outcome: SignInOutcome) {
        guard !waiting.isEmpty else { return }
        waiting.removeFirst().resume(returning: outcome)
    }
}

@MainActor
final class Calls {
    var closes = 0
    var closeProblem: String?
    var inApplications = true
}

@MainActor
func flow(
    answer: @escaping @Sendable (String) async -> AddressAnswer = { _ in .notAnAddress("unused") },
    installer: (any MarfaInstalling)? = SteppedInstaller(), calls: Calls = Calls(), appName: String = "Marfa Browser"
) -> SetupFlow {
    let services = SetupServices(
        check: answer, signIn: { _, _ in .failed("The tests sign in through a fake browser.") },
        isInApplications: { calls.inApplications },
        closeMarfa: {
            calls.closes += 1
            return calls.closeProblem
        })
    return SetupFlow(programs: LocalPrograms(installer: installer), services: services, appName: appName)
}

func url(_ text: String) throws -> URL { try #require(URL(string: text)) }
