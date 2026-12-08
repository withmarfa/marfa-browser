import Foundation
import Marfa
import MarfaInstall
import Synchronization
import Testing

@testable import Setup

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
    private let installs = Mutex(0)
    private let linksAsked = Mutex(0)
    private let cancels = Mutex(false)
    private let ends = Mutex(false)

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

    var installCount: Int { installs.withLock { $0 } }

    var linkCount: Int { linksAsked.withLock { $0 } }

    /// Whether the install was asked to stop; it stops only at its next step, as a real run ends only once its
    /// programs have.
    var wasCanceled: Bool { cancels.withLock { $0 } }

    /// Whether the last install has returned.
    var hasEnded: Bool { ends.withLock { $0 } }

    func install(progress: @escaping @Sendable (LocalMarfa.Progress) -> Void) async throws(InstallFailure)
        -> InstallReport
    {
        installs.withLock { $0 += 1 }
        let result = await withTaskCancellationHandler {
            await runSteps(progress: progress)
        } onCancel: {
            cancels.withLock { $0 = true }
        }
        ends.withLock { $0 = true }
        return try result.get()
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

    func setupLink() async throws(InstallFailure) -> SetupLink? {
        linksAsked.withLock { $0 += 1 }
        if let failure = linkFailure.withLock({ $0 }) { throw failure }
        return links.withLock { $0.isEmpty ? nil : $0.removeFirst() }
    }

    func status() async throws(InstallFailure) -> LocalMarfa.Status { .notInstalled }

    func start() async throws(InstallFailure) {}

    func stop() async throws(InstallFailure) {}

    func removeKeepingData() async throws(InstallFailure) {}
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

/// Runs the main actor until `condition` holds, or fails after a while.
@MainActor
func settle(_ condition: @MainActor () -> Bool, sourceLocation: SourceLocation = #_sourceLocation) async {
    for _ in 0..<2000 {
        if condition() { return }
        await Task.yield()
        try? await Task.sleep(for: .milliseconds(1))
    }
    Issue.record("The condition never held.", sourceLocation: sourceLocation)
}

@MainActor
final class Calls {
    var closes = 0
    var backups = 0
    var closeProblem: String?
    var inApplications = true
}

@MainActor
func flow(
    answer: @escaping @Sendable (String) async -> AddressAnswer = { _ in .notAnAddress("unused") },
    installer: SteppedInstaller? = SteppedInstaller(), calls: Calls = Calls()
) -> SetupFlow {
    let services = SetupServices(
        check: answer, signIn: { _, _ in .failed("The tests sign in through a fake browser.") },
        isInApplications: { calls.inApplications },
        closeMarfa: {
            calls.closes += 1
            return calls.closeProblem
        },
        openBackups: { calls.backups += 1 })
    return SetupFlow(programs: LocalPrograms(installer: installer), services: services, appName: "Marfa Browser")
}

func url(_ text: String) throws -> URL { try #require(URL(string: text)) }
