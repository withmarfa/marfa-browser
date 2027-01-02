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
        /// What is on this Mac, and what can be done about it: installing (S11, S11b), or using the Marfa there
        /// (``SetupFlow/offer``).
        case thisMac
        /// Installing on this Mac, or updating the Marfa there (S12).
        case installing
        /// The install did not finish (S13), or the release's proof of who made it does not hold (S13d).
        case notInstalled(InstallFailure)
        /// The proof of who made `release` could not be downloaded, so nothing was installed: asks whether to try again
        /// or install that release without it (S13c).
        case proofUnavailable(InstallFailure, release: String)
        /// Waiting for the owner to be chosen on Marfa's page in the browser (S14).
        case chooseOwner
        /// The Marfa on this Mac is set up and open (S15).
        case ready(ReadyMarfa)
        /// The address of a Marfa on another computer, to claim (S16, S17).
        case claim
    }

    /// What the window says of this Mac, and the one thing it offers.
    enum Offer: Sendable, Hashable {
        /// Not read yet, or busy with work that This Mac started.
        case looking
        /// Installs Marfa, going on in `folder` when an earlier one left it, and with its data when that one `served`.
        case install(continuing: URL?, served: Bool)
        /// Signs in to the Marfa there, or has its owner chosen, starting it first when it is stopped.
        case use(FoundMarfa, ServerStatus)
        /// The Marfa there is older than this app opens, or can't start until it is updated.
        case update(FoundMarfa)
        /// As ``update(_:)``, when Homebrew updates it, with how once that is known.
        case updateWithHomebrew(FoundMarfa, HomebrewAnswer?)
        /// The program that runs the Marfa there is missing.
        case putBackProgram(FoundMarfa)
        /// The folder of the Marfa there is missing.
        case findFolder(FoundMarfa)
        /// The Marfa there can't be read, for the reason given.
        case readAgain(InstallFailure, FoundMarfa?)
    }

    /// A Marfa on this Mac that was just given its owner.
    struct ReadyMarfa: Sendable, Hashable {
        let address: URL
        let folder: URL
        /// Whether to keep a copy of its settings file, which holds the only copy of the secrets its data needs.
        let keepsSettingsFile: Bool
        let needsBackups: Bool

        init(_ report: InstallReport) {
            address = report.address
            folder = URL(filePath: report.dir, directoryHint: .isDirectory)
            keepsSettingsFile = report.keepSettingsFile
            needsBackups = report.backups?.status != "ok"
        }

        /// One that an install left with no owner, so nobody was told to keep its settings file yet.
        init(_ status: ServerStatus, address: URL) {
            self.address = address
            folder = URL(filePath: status.dir, directoryHint: .isDirectory)
            keepsSettingsFile = true
            needsBackups = status.backups?.status != "ok"
        }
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
    private var ready: ReadyMarfa?
    /// Whether the last install was an update of the Marfa on this Mac.
    private(set) var isUpdate = false
    /// The Marfa that the last install left or the last update was agreed for, which Try Again keeps to.
    private var agreed: FoundMarfa?
    /// The Marfa that answered as older than this app opens.
    private var answeredTooOld: ProgramFacts?
    private var howToUpdate: HomebrewAnswer?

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
        ready = nil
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

    /// On this Mac (S10 to S11): reads what is there.
    func chooseThisMac() {
        move(to: .thisMac)
        Task { await lookAtThisMac() }
    }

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
        case .notInstalled(let failure): failure.kind != .proofFailed && failure.kind != .proofOutdated
        case .proofUnavailable: true
        default: false
        }
    }

    /// Install (S11) or Try Again (S13, S13c): installs the newest Marfa once its proof of who made it holds, then
    /// opens its setup link in the browser.
    public func install(using browser: @escaping SignInBrowser) async {
        guard step == .thisMac || canTryAgain else { return }
        switch offer {
        case .install, .findFolder, .looking: await runInstall(unchecked: nil, using: browser)
        default: step = .thisMac
        }
    }

    /// Try Again (S13): what stopped, once more.
    ///
    /// An install that stopped once its service was there left a Marfa, which is started. When the Marfa that it is
    /// about is gone, or needs something else now, this shows what is there.
    func tryAgain(using browser: @escaping SignInBrowser) async {
        guard canTryAgain else { return }
        guard let agreed else { return await install(using: browser) }
        let stopped = step
        await programs.readMarfa(keepingTo: agreed)
        guard step == stopped else { return }
        step = .thisMac
        let now = programs.thisMacMarfa.found
        let isSame = now?.folder == agreed.folder && now?.name == agreed.name
        switch offer {
        case .update where isSame, .putBackProgram where isSame: await update(using: browser)
        case .use(_, let status) where isSame && status.needsStart: await useMarfa(using: browser, showingLog: true)
        default: await askHowToUpdate()
        }
    }

    /// Install Anyway (S13c): installs the release S13c asked about without its proof of who made it, this once.
    func installAnyway(using browser: @escaping SignInBrowser) async {
        guard case .proofUnavailable(_, let release) = step else { return }
        await runInstall(unchecked: release, using: browser)
    }

    private func runInstall(unchecked release: String?, using browser: @escaping SignInBrowser) async {
        guard installBlock == nil else { return }
        refusal = nil
        isUpdate = false
        agreed = nil
        step = .installing
        let result = await programs.installMarfa(unchecked: release)
        guard step == .installing else { return }
        switch result {
        case .success(nil): step = .thisMac
        case .success(let report?):
            ready = ReadyMarfa(report)
            if let link = report.setupURL {
                visit(
                    .setupLink(address: report.address, link: link), from: .thisMac, waitingAt: .chooseOwner,
                    using: browser)
            } else {
                visit(.signIn(address: report.address), from: .thisMac, waitingAt: .allow, using: browser)
            }
        case .failure(let stop):
            if case .installed(let left, _) = programs.thisMacMarfa { agreed = left }
            show(stop)
        }
    }

    /// Shows why an install or an update stopped, or this Mac as it is when that is the reason.
    private func show(_ stop: LocalPrograms.StoppedInstall) {
        switch stop.failure.kind {
        case .canceled, .alreadyInstalled, .installMissing, .programsMissing: step = .thisMac
        case .marfaChanged where stop.failure.stage == .downloading:
            step = .thisMac
            refusal = Refusal(words: Words.thisMacChanged.string, needsChange: false)
        case .proofUnavailable:
            step =
                stop.release.flatMap { isUpdate ? nil : .proofUnavailable(stop.failure, release: $0) }
                ?? .notInstalled(stop.failure)
        default: step = .notInstalled(stop.failure)
        }
    }

    // MARK: The Marfa on this Mac

    /// What the window says of this Mac, from its last read.
    var offer: Offer {
        switch programs.thisMacMarfa {
        case .unknown, .working(_, nil, _): return .looking
        case .working(let found, let status?, let task): return task == .starting ? .use(found, status) : .looking
        case .notInstalled: return .install(continuing: nil, served: false)
        case .removed(let folder, let served): return .install(continuing: folder, served: served)
        case .missing(let found): return .findFolder(found)
        case .unreadable(let failure, let found):
            if case .programsMissing(let found) = failure.kind { return .putBackProgram(found) }
            return .readAgain(failure, found)
        case .installed(let found, let status):
            guard isTooOld(status) || programs.startNeedsUpdate else { return .use(found, status) }
            return found.isFromHomebrew ? .updateWithHomebrew(found, howToUpdate) : .update(found)
        }
    }

    private func isTooOld(_ status: ServerStatus) -> Bool {
        Self.isTooOld(status.release) || answeredTooOld == ProgramFacts(programs.thisMacMarfa)
    }

    /// Whether the update offered is only what the Marfa needs to start, and not one that this app needs.
    var updatesOnlyToStart: Bool {
        guard case .installed(_, let status) = programs.thisMacMarfa else { return false }
        return programs.startNeedsUpdate && !isTooOld(status)
    }

    /// Reads what is on this Mac: as the step shows, when the app becomes active, and for Look Again.
    func lookAtThisMac() async {
        guard step == .thisMac, !isChecking else { return }
        await programs.readMarfa()
        guard step == .thisMac else { return }
        await askHowToUpdate()
    }

    private func askHowToUpdate() async {
        if case .updateWithHomebrew = offer { howToUpdate = await programs.askHomebrew(to: .update) }
    }

    /// Continue, at a Marfa on this Mac: starts it when it is stopped, then opens its sign-in, or its setup link when
    /// it has no owner.
    ///
    /// With `showingLog`, or when the Marfa never served, one that doesn't start shows S13, which has its log.
    func useMarfa(using browser: @escaping SignInBrowser, showingLog: Bool = false) async {
        guard step == .thisMac, !isChecking, case .use(let found, let shown) = offer else { return }
        refusal = nil
        ready = nil
        check += 1
        let current = check
        var isCurrent: Bool { current == check && step == .thisMac }
        isChecking = true
        let problem = await prepare(shown, showingLog: showingLog || found.release == nil, using: browser) { isCurrent }
        guard current == check else { return }
        isChecking = false
        if step == .thisMac { refusal = problem }
    }

    /// Opens the browser at the Marfa on this Mac, or answers why not.
    ///
    /// It opens nothing once `isCurrent` is false.
    private func prepare(
        _ shown: ServerStatus, showingLog: Bool, using browser: @escaping SignInBrowser, while isCurrent: () -> Bool
    ) async -> Refusal? {
        if shown.needsStart {
            await programs.startMarfa()
            if showingLog, case .notStarted(let failure) = programs.marfaProblem {
                guard isCurrent() else { return nil }
                isUpdate = false
                agreed = programs.thisMacMarfa.found
                step = .notInstalled(failure)
                return nil
            }
            if programs.startNeedsUpdate {
                await askHowToUpdate()
                return nil
            }
            if let refusal = refusalFromThisMac(programs.marfaProblem.map(ThisMacRows.words(for:))) { return refusal }
        }
        guard case .installed(_, let status) = programs.thisMacMarfa else { return nil }
        let answer = await services.check(status.address)
        guard isCurrent() else { return nil }
        switch answer {
        case .notAnAddress(let reason): return Refusal(words: reason, needsChange: false)
        case .checked(let address, .signIn), .checked(_, .otherAddress(let address, hasOwner: true)):
            visit(.signIn(address: address), from: .thisMac, waitingAt: .allow, using: browser)
        case .checked(let address, .claim), .checked(let address, .claimNeedsAddress),
            .checked(_, .otherAddress(let address, hasOwner: false)):
            do throws(InstallFailure) {
                let link = try await programs.freshSetupLink()
                guard isCurrent() else { return nil }
                guard let link else {
                    visit(.signIn(address: address), from: .thisMac, waitingAt: .allow, using: browser)
                    return nil
                }
                ready = ReadyMarfa(status, address: address)
                visit(.setupLink(address: address, link: link), from: .thisMac, waitingAt: .chooseOwner, using: browser)
            } catch {
                if error.kind == .marfaChanged { programs.changedSinceShown = true }
                return refusalFromThisMac(error.summary)
            }
        case .checked(_, .tooOld):
            answeredTooOld = ProgramFacts(programs.thisMacMarfa)
            await askHowToUpdate()
        case .checked(_, .tooNew): return Refusal(words: Words.refusalTooNew(appName), needsChange: false)
        case .checked(_, .ownerUnknown): return Refusal(words: Words.refusalOwnerUnknown.string, needsChange: false)
        case .checked(_, .notMarfa), .checked(_, .unreachable):
            return Refusal(words: Words.refusalNotAnswering.string, needsChange: false)
        }
        return nil
    }

    /// That this Mac changed, when that is why nothing was done, else `words`.
    private func refusalFromThisMac(_ words: String?) -> Refusal? {
        guard programs.changedSinceShown else { return words.map { Refusal(words: $0, needsChange: false) } }
        programs.changedSinceShown = false
        return Refusal(words: Words.thisMacChanged.string, needsChange: false)
    }

    /// Update, at a Marfa older than this app opens or that can't start without it, or Install at one whose program is missing: installs the newest
    /// release, then goes on to use the Marfa.
    func update(using browser: @escaping SignInBrowser) async {
        guard step == .thisMac, installBlock == nil else { return }
        refusal = nil
        switch offer {
        case .update, .putBackProgram: break
        default: return
        }
        agreed = programs.thisMacMarfa.found
        isUpdate = true
        step = .installing
        let result = await programs.upgradeMarfa()
        guard step == .installing else { return }
        switch result {
        case .success:
            step = .thisMac
            await useMarfa(using: browser)
        case .failure(let stop): show(stop)
        }
    }

    /// Whether `release` is older than this app opens.
    ///
    /// One that is not three numbers, or is the `0.0.0` of a development build, is not.
    static func isTooOld(_ release: String?) -> Bool {
        func numbers(_ text: String) -> [Int]? {
            let parts = text.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
            return parts.count == 3 && !parts.contains(nil) ? parts.compactMap(\.self) : nil
        }
        guard let release = release.flatMap(numbers), let oldest = numbers(Server.oldestRelease), release != [0, 0, 0]
        else { return false }
        return release.lexicographicallyPrecedes(oldest)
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
            if origin == .thisMac, let ready {
                step = .ready(ready)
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
        isReopening: Bool = false, foundOwner: Bool = false, howToUpdate: HomebrewAnswer? = nil
    ) {
        self.howToUpdate = howToUpdate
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

    /// Where a window at `frame` goes to stay inside its screen's `visible` frame: moved up so its foot is on the
    /// screen, and down so its top is, keeping its size.
    nonisolated static func fitted(_ frame: CGRect, in visible: CGRect) -> CGRect {
        var fitted = frame
        if fitted.minY < visible.minY { fitted.origin.y = visible.minY }
        if fitted.maxY > visible.maxY { fitted.origin.y = max(visible.minY, visible.maxY - fitted.height) }
        return fitted
    }

    /// What S15 says under its title: where the Marfa runs and, until backups are on, where to set them up.
    static func readySay(of marfa: ReadyMarfa) -> String {
        let runs = Words.readySay(shown(marfa.address))
        return marfa.needsBackups ? "\(runs) \(Words.readyBackups.string)" : runs
    }
}
