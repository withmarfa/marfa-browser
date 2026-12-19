import AuthenticationServices
import Foundation
import Marfa
import MarfaInstall
import Observation
import SwiftUI

/// The setup window's steps: signing in, setting up a Marfa on this Mac, and claiming one that runs elsewhere.
///
/// The app holds one for its one setup window, so a step under way, such as an install or a visit to the browser, is
/// still there when the window opens again.
@MainActor
@Observable
public final class SetupFlow {
    /// A step of the window.
    enum Step: Sendable, Hashable {
        /// The address, for a Marfa that has an owner or one to claim (S5, S6, S8, S9).
        case signIn
        /// Waiting for the owner to allow the app in the browser (S7).
        case allow
        /// Where the new Marfa runs (S10).
        case setUp
        /// What installing on this Mac does (S11, S11b).
        case thisMac
        /// Installing on this Mac (S12).
        case installing
        /// The install did not finish (S13), or the release's proof of who made it does not hold (S13d).
        case notInstalled(InstallFailure)
        /// The proof of who made `release` could not be downloaded, so nothing was installed: asks whether to try again
        /// or install that release without it (S13c).
        case proofUnavailable(InstallFailure, release: String)
        /// Waiting for the owner to be chosen on Marfa's page in the browser (S14).
        case chooseOwner
        /// The Marfa on this Mac is set up and open (S15).
        case ready(InstallReport)
        /// The address of a Marfa on another computer, to claim (S16, S17).
        case claim
    }

    /// Why the address step did not go on, said under the field.
    struct Refusal: Sendable, Hashable {
        public let words: String
        /// Whether the person must change something before trying again; drawn in red, with the field's edge.
        let needsChange: Bool
    }

    /// Why this Mac cannot have Marfa installed now (S11b).
    enum InstallBlock: Sendable, Hashable {
        /// The app is in neither Applications folder.
        case notInApplications
        /// This build may install only into a test folder, and none is named.
        case notThisBuild
    }

    /// Where a visit to the browser started, which decides where the window goes when it ends.
    enum Origin: Sendable, Hashable {
        case signIn
        case claim
        case thisMac
    }

    private(set) var step = Step.signIn
    /// The address field's text.
    public var address = "" {
        didSet { if address != oldValue { refusal = nil } }
    }
    private(set) var refusal: Refusal?
    /// Whether the typed address is being read, so the field cannot change.
    private(set) var isChecking = false
    /// The address of a Marfa this Mac opened before and whose sign-in ended, while the window offers it again.
    public private(set) var knownAddress: String?
    /// Set once the Marfa is open and the person is done here, so the window closes and the browser opens.
    private(set) var isFinished = false
    /// The Marfa the browser shows the page of, while the window waits on it.
    private(set) var visitedHost: String?
    /// Whether the window waits on the browser.
    var isWaiting: Bool { browserTask != nil }
    /// Counts each time the browser ended a visit by itself, not through Cancel or the window closing, so the window
    /// comes forward only then.
    private(set) var returnsFromBrowser = 0
    /// Whether Open Page Again is under way, so a second click does nothing.
    private(set) var isReopening = false
    /// Whether the visit began as a claim and found a Marfa that already has an owner, so the Allow step says so.
    private(set) var foundOwner = false

    /// The programs installed on this Mac, which every window shares.
    public let programs: LocalPrograms
    /// The app's name, as the window's words say it.
    public let appName: String

    private let services: SetupServices
    private var origin = Origin.signIn
    private var browserTask: Task<Void, Never>?
    private var attempt = 0
    private var check = 0
    private var request: SignInRequest?
    private var installed: InstallReport?

    public init(programs: LocalPrograms, services: SetupServices, appName: String) {
        self.programs = programs
        self.services = services
        self.appName = appName
    }

    // MARK: Opening the window

    /// Starts at the address, empty, or filled with a Marfa whose sign-in ended.
    ///
    /// A visit to the browser or an install under way goes on, and the window shows it.
    public func start(knownAddress: String? = nil) {
        guard !isWaiting, !programs.isInstalling, !isChecking else { return }
        self.knownAddress = knownAddress
        address = knownAddress ?? ""
        refusal = nil
        installed = nil
        isFinished = false
        step = .signIn
    }

    /// Once the window has closed for a finished setup, the Marfa's window comes forward and the next setup starts
    /// afresh.
    func finishShown() {
        isFinished = false
        start()
        services.showMarfa()
    }

    /// Ends a wait on the browser as Cancel does, and drops an address check, once the window has closed; an install
    /// goes on.
    public func windowClosed() {
        dropCheck()
        if isWaiting { cancelVisit() }
    }

    // MARK: Moving between steps

    /// Set One Up, under the address (S5 to S10).
    func setUpOne() { move(to: .setUp) }

    /// Sign In, under the choices of where Marfa runs (S10 to S5).
    func signInInstead() { move(to: .signIn) }

    /// On this Mac (S10 to S11).
    func chooseThisMac() { move(to: .thisMac) }

    /// On another computer (S10 to S16).
    func chooseAnotherComputer() { move(to: .claim) }

    /// Back, from S11, S13 or S16, or Cancel at S13c.
    func back() {
        switch step {
        case .thisMac, .claim: move(to: .setUp)
        case .notInstalled, .proofUnavailable: move(to: .thisMac)
        default: break
        }
    }

    /// Use a Different Marfa…: closes the Marfa whose sign-in ended, saving its text first, and asks for an address.
    func useDifferentMarfa() async {
        dropCheck()
        if let problem = await services.closeMarfa() {
            refusal = Refusal(words: problem, needsChange: false)
            return
        }
        knownAddress = nil
        address = ""
        move(to: .signIn)
    }

    /// Moves to another step, dropping an address check under way: what it finds is for a step the person left.
    private func move(to next: Step) {
        guard !isWaiting else { return }
        dropCheck()
        refusal = nil
        step = next
    }

    private func dropCheck() {
        check += 1
        isChecking = false
    }

    // MARK: The address

    /// Continue (S5) or Continue in Browser (S16): reads what answers at the address, then opens the browser or says
    /// why not.
    func continueWithAddress(using browser: @escaping SignInBrowser) async {
        guard step == .signIn || step == .claim, !isChecking,
            !address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return }
        let from = step
        refusal = nil
        check += 1
        let current = check
        isChecking = true
        let answer = await services.check(address)
        guard current == check, step == from else { return }
        isChecking = false
        let origin: Origin = from == .claim ? .claim : .signIn
        switch answer {
        case .notAnAddress(let reason):
            refusal = Refusal(words: reason, needsChange: true)
        case .checked(let url, let check):
            switch check {
            case .signIn:
                visit(
                    .signIn(address: url), from: origin, waitingAt: .allow, foundOwner: from == .claim, using: browser)
            case .claim: visit(.signIn(address: url), from: origin, waitingAt: .chooseOwner, using: browser)
            case .claimNeedsAddress: refusal = Refusal(words: Words.refusalNoAddressYet.string, needsChange: true)
            case .otherAddress(let other, _):
                refusal = Refusal(words: Words.refusalOtherAddress(Self.shown(other)), needsChange: true)
            case .tooOld(let served, let oldest):
                refusal = Refusal(words: Words.refusalTooOld(served, oldest: oldest), needsChange: true)
            case .tooNew: refusal = Refusal(words: Words.refusalTooNew(appName), needsChange: false)
            case .ownerUnknown: refusal = Refusal(words: Words.refusalOwnerUnknown.string, needsChange: false)
            case .notMarfa: refusal = Refusal(words: Words.refusalNoMarfa(appName), needsChange: true)
            case .unreachable(let unreachable):
                switch unreachable.reason {
                case .notFound: refusal = Refusal(words: Words.refusalNoMarfa(appName), needsChange: true)
                case .canceled: break
                default: refusal = Refusal(words: Words.refusalCantReach.string, needsChange: false)
                }
            }
        }
    }

    // MARK: Installing on this Mac

    /// Why Install cannot go ahead, or `nil` when it can.
    var installBlock: InstallBlock? {
        if programs.configuration == nil { return .notThisBuild }
        return services.isInApplications() ? nil : .notInApplications
    }

    /// Whether S13 or S13c offers Try Again: not after a release whose proof does not hold.
    var canTryAgain: Bool {
        switch step {
        case .notInstalled(let failure): failure.kind != .proofFailed
        case .proofUnavailable: true
        default: false
        }
    }

    /// Install (S11) or Try Again (S13, S13c): installs the newest Marfa once its proof of who made it holds, then
    /// opens its setup link in the browser.
    public func install(using browser: @escaping SignInBrowser) async {
        guard step == .thisMac || canTryAgain else { return }
        await runInstall(unchecked: nil, using: browser)
    }

    /// Install Anyway (S13c): installs the release S13c asked about without its proof of who made it, this once.
    func installAnyway(using browser: @escaping SignInBrowser) async {
        guard case .proofUnavailable(_, let release) = step else { return }
        await runInstall(unchecked: release, using: browser)
    }

    private func runInstall(unchecked release: String?, using browser: @escaping SignInBrowser) async {
        guard installBlock == nil else { return }
        refusal = nil
        step = .installing
        let result = await programs.installMarfa(unchecked: release)
        guard step == .installing else { return }
        switch result {
        case .success(let report):
            installed = report
            if let link = report.setupURL {
                visit(
                    .setupLink(address: report.address, link: link), from: .thisMac, waitingAt: .chooseOwner,
                    using: browser)
            } else {
                visit(.signIn(address: report.address), from: .thisMac, waitingAt: .allow, using: browser)
            }
        case .failure(let stop) where stop.failure.kind == .canceled:
            step = .thisMac
        case .failure(let stop):
            if stop.failure.kind == .proofUnavailable, let release = stop.release {
                step = .proofUnavailable(stop.failure, release: release)
            } else {
                step = .notInstalled(stop.failure)
            }
        }
    }

    /// Cancel (S12): stops the install and every program it started.
    func cancelInstall() {
        programs.cancelInstall()
    }

    // MARK: The browser

    /// Open Page Again (S7, S14): ends the visit under way and opens the page again; for a Marfa on this Mac, with a
    /// new setup link, since a link works once.
    func openPageAgain(using browser: @escaping SignInBrowser) async {
        guard !isReopening, let request, step == .allow || step == .chooseOwner else { return }
        isReopening = true
        defer { isReopening = false }
        let (origin, waitStep) = (origin, step)
        attempt += 1
        let reopening = attempt
        // Cancel or a closed window while this waits ends the visit; nothing opens after it.
        var isCurrent: Bool { reopening == attempt && step == waitStep }
        let earlier = browserTask
        earlier?.cancel()
        await earlier?.value
        guard isCurrent else { return }
        guard case .setupLink(let address, _) = request else {
            visit(request, from: origin, waitingAt: waitStep, foundOwner: foundOwner, using: browser)
            return
        }
        do throws(InstallFailure) {
            let link = try await programs.freshSetupLink()
            guard isCurrent else { return }
            if let link {
                visit(.setupLink(address: address, link: link), from: origin, waitingAt: .chooseOwner, using: browser)
            } else {
                visit(.signIn(address: address), from: origin, waitingAt: .allow, using: browser)
            }
        } catch {
            guard isCurrent else { return }
            browserTask = nil
            returnToAddress(of: request, saying: Refusal(words: error.summary, needsChange: false))
        }
    }

    /// Cancel (S7, S14), or the window closing while it waits: ends the visit and goes back to where it started.
    func cancelVisit() {
        attempt += 1
        browserTask?.cancel()
        browserTask = nil
        visitedHost = nil
        switch origin {
        case .signIn: step = .signIn
        case .claim: step = .claim
        case .thisMac: step = .thisMac
        }
    }

    /// The browser the window signs in through: the app's sign-in, in the window's web authentication session.
    public func browser(_ session: WebAuthenticationSession) -> SignInBrowser {
        let signIn = services.signIn
        return { request in await signIn(request, session) }
    }

    /// Whether the window asks before it closes: while Marfa installs, unless the app is quitting and asks itself.
    var asksBeforeClosing: Bool {
        step == .installing && !services.isQuitting()
    }

    /// Whether the page the window waits on asks for the setup code first: a claim of a Marfa that runs elsewhere.
    var asksForSetupCode: Bool {
        guard step == .chooseOwner, case .signIn? = request else { return false }
        return true
    }

    /// Done (S15).
    func done() {
        isFinished = true
    }

    /// Opens `request` in the browser and waits at `waitStep`: ``Step/allow`` for a Marfa with an owner, and
    /// ``Step/chooseOwner`` for one the visit claims.
    private func visit(
        _ request: SignInRequest, from origin: Origin, waitingAt waitStep: Step, foundOwner: Bool = false,
        using browser: @escaping SignInBrowser
    ) {
        attempt += 1
        let attempt = attempt
        self.request = request
        self.origin = origin
        self.foundOwner = foundOwner
        visitedHost = Self.shown(request.address)
        refusal = nil
        step = waitStep
        browserTask?.cancel()
        browserTask = Task { [weak self] in
            let outcome = await browser(request)
            self?.settle(outcome, attempt: attempt)
        }
    }

    private func settle(_ outcome: SignInOutcome, attempt: Int) {
        guard attempt == self.attempt, let request else { return }
        browserTask = nil
        defer { if !isFinished { returnsFromBrowser += 1 } }
        switch outcome {
        case .opened:
            visitedHost = nil
            if origin == .thisMac, let installed {
                step = .ready(installed)
            } else {
                isFinished = true
            }
        case .canceled where origin == .thisMac:
            // Open Page Again takes the person back to the page they closed.
            break
        case .canceled:
            visitedHost = nil
            step = origin == .claim ? .claim : .signIn
        case .busy:
            returnToAddress(of: request, saying: Refusal(words: Words.refusalBusy.string, needsChange: false))
        case .denied:
            returnToAddress(of: request, saying: Refusal(words: Words.refusalNotAllowed(appName), needsChange: false))
        case .failed(let reason):
            returnToAddress(of: request, saying: Refusal(words: reason, needsChange: false))
        }
    }

    /// Back at an address step, filled with the Marfa the visit was for, saying why.
    private func returnToAddress(of request: SignInRequest, saying refusal: Refusal) {
        visitedHost = nil
        if origin == .thisMac {
            address = request.address.absoluteString
            step = .signIn
        } else {
            step = origin == .claim ? .claim : .signIn
        }
        self.refusal = refusal
    }

    #if DEBUG
    // Puts the window at a step as it stands mid-flow, for previews and the render tests.
    func show(
        _ step: Step, address: String = "", refusal: Refusal? = nil, isChecking: Bool = false,
        visitedHost: String? = nil, knownAddress: String? = nil, request: SignInRequest? = nil,
        isReopening: Bool = false, foundOwner: Bool = false
    ) {
        self.foundOwner = foundOwner
        self.address = address
        self.step = step
        self.refusal = refusal
        self.isChecking = isChecking
        self.visitedHost = visitedHost
        self.knownAddress = knownAddress
        self.request = request
        self.isReopening = isReopening
    }
    #endif

    // MARK: Words

    /// An address as the window says it: its host, and its port when it has one.
    static func shown(_ url: URL) -> String {
        let host = url.host(percentEncoded: false) ?? url.absoluteString
        return url.port.map { "\(host):\($0)" } ?? host
    }

    /// A Marfa's address as the address field shows it: its host alone for plain `https`, and the whole address
    /// otherwise, so it reads back to the same Marfa.
    public static func fieldText(for url: URL) -> String {
        guard url.scheme == "https", url.port == nil, let host = url.host(percentEncoded: false) else {
            return url.absoluteString
        }
        return host
    }

    /// Where the Marfa installed on this Mac answers, as S15 says it.
    static func shownAddress(of report: InstallReport) -> String { shown(report.address) }

    /// The file S15's Keep a Copy of marfa.env shows in the Finder.
    static func settingsFile(of report: InstallReport) -> URL {
        URL(filePath: report.dir, directoryHint: .isDirectory).appending(
            path: "marfa.env", directoryHint: .notDirectory)
    }

    /// Where a window at `frame` goes to stay inside its screen's `visible` frame: moved up so its foot is on the
    /// screen, and down so its top is, keeping its size.
    nonisolated static func fitted(_ frame: CGRect, in visible: CGRect) -> CGRect {
        var fitted = frame
        if fitted.minY < visible.minY { fitted.origin.y = visible.minY }
        if fitted.maxY > visible.maxY { fitted.origin.y = max(visible.minY, visible.maxY - fitted.height) }
        return fitted
    }

    /// Whether S15 says where backups are set up: a Marfa whose backups are not already on.
    static func needsBackups(_ report: InstallReport) -> Bool {
        report.backups?.status != "ok"
    }

    /// What S15 says under its title: where the Marfa runs and, until backups are on, where to set them up.
    static func readySay(of report: InstallReport) -> String {
        let runs = Words.readySay(shownAddress(of: report))
        return needsBackups(report) ? "\(runs) \(Words.readyBackups.string)" : runs
    }
}
