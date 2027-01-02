import AppKit
import AuthenticationServices
import BrowserDesign
import MarfaInstall
import SwiftUI

/// The setup window: signing in, setting up a Marfa on this Mac, and claiming one that runs elsewhere, one step at a
/// time.
///
/// The app shows it as a `Window` scene of its own with ``SetupView/windowID``. When the browser returns by itself,
/// the window comes forward and moves on. Closing it while it waits on the browser is Cancel and drops an address
/// check under way; while Marfa installs, it asks first.
public struct SetupView: View {
    /// The scene's identifier, for `openWindow(id:)`.
    public static let windowID = "setup"
    /// The window's title, which the Window menu shows.
    public static var windowTitle: String { Words.windowTitle.string }
    @Bindable private var flow: SetupFlow
    @Environment(\.webAuthenticationSession) private var session
    @Environment(\.dismissWindow) private var dismissWindow
    @Environment(\.openWindow) private var openWindow
    @State private var room: CGFloat?

    public init(flow: SetupFlow) {
        self.flow = flow
    }

    public var body: some View {
        SetupStepView(flow: flow, browser: flow.browser(session))
            .environment(\.setupWindowRoom, room)
            .background(ScreenFit(room: $room))
            .navigationTitle(Text(verbatim: Words.windowTitle.string))
            .windowMinimizeBehavior(.disabled)
            .windowResizeBehavior(.disabled)
            .windowFullScreenBehavior(.disabled)
            .dismissalConfirmationDialog(
                Text(verbatim: Words.stopTitle.string), shouldPresent: flow.asksBeforeClosing
            ) {
                Button(Words.actionStopInstalling.string, role: .destructive) { flow.cancelInstall() }
                Button(Words.actionKeepInstalling.string, role: .cancel) {}
            } message: {
                Text(verbatim: Words.stopMessage.string)
            }
            .dialogPreventsAppTermination(false)
            .onChange(of: flow.returnsFromBrowser) {
                NSApplication.shared.activate()
                openWindow(id: Self.windowID)
            }
            .onChange(of: flow.isFinished) { _, isFinished in
                guard isFinished else { return }
                dismissWindow(id: Self.windowID)
                flow.finishShown()
            }
            // What the person did elsewhere, such as in Terminal or by connecting a disk, shows when they return.
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                Task { await flow.lookAtThisMac() }
            }
            .onDisappear { flow.windowClosed() }
    }
}

/// One step of the setup window, drawn from the flow; the render tests draw it with no window.
struct SetupStepView: View {
    @Bindable var flow: SetupFlow
    let browser: SignInBrowser
    @FocusState private var choice: Int?

    var body: some View {
        switch flow.step {
        case .signIn: address(title: Words.signInTitle.string, say: Words.signInSay(flow.appName))
        case .claim: address(title: Words.claimTitle.string, say: Words.claimSay.string)
        case .allow:
            waiting(
                title: Words.allowTitle(flow.appName),
                say: flow.foundOwner
                    ? Words.allowSayOwned(flow.visitedHost ?? "") : Words.allowSay(flow.visitedHost ?? ""),
                words: Words.waitAnswer)
        case .chooseOwner:
            waiting(
                title: Words.ownerTitle.string,
                say: flow.asksForSetupCode ? Words.ownerSayElsewhere(flow.appName) : Words.ownerSay(flow.appName),
                words: Words.waitFinish)
        case .setUp: setUp
        case .thisMac: thisMac(flow.offer)
        case .installing: installing
        case .notInstalled(let failure): notInstalled(failure)
        case .proofUnavailable(let failure, let release): proofUnavailable(failure, release: release)
        case .ready(let marfa): ready(marfa)
        }
    }

    // MARK: S5, S6, S8, S9, S16, S17

    private func address(title: String, say: String) -> some View {
        let isClaim = flow.step == .claim
        return SetupWindow(
            title: Text(verbatim: title), say: Text(verbatim: say), step: key, asks: true,
            under: flow.refusal?.words, isRefusal: flow.refusal?.needsChange ?? false,
            last: isClaim
                ? SetupLastLine(
                    link: Text(verbatim: Words.actionBack.string), isCancel: true, isEnabled: !flow.isChecking
                ) { flow.back() }
                : flow.knownAddress != nil
                    ? SetupLastLine(
                        link: Text(verbatim: Words.actionUseDifferentMarfa.string), isEnabled: !flow.isChecking
                    ) {
                        Task { await flow.useDifferentMarfa() }
                    }
                    : SetupLastLine(
                        Text(verbatim: Words.lastNoMarfa.string), link: Text(verbatim: Words.actionSetUpOne.string),
                        isEnabled: !flow.isChecking
                    ) { flow.setUpOne() }
        ) {
            LabelField(
                Text(verbatim: Words.addressLabel.string), text: $flow.address,
                isRefused: flow.refusal?.needsChange ?? false, onSubmit: continueWithAddress
            )
            .disabled(flow.isChecking)
        } actions: {
            CommandButton(.main, minimumWidth: PartSize.setupCommand, action: continueWithAddress) {
                WaitingLabel(
                    Text(verbatim: isClaim ? Words.actionContinueInBrowser.string : Words.actionContinue.string),
                    isWaiting: flow.isChecking)
            }
            .keyboardShortcut(.defaultAction)
            .disabled(flow.address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .accessibilityValue(flow.isChecking ? Text(verbatim: Words.addressChecking.string) : Text(verbatim: ""))
        }
    }

    private func continueWithAddress() {
        guard !flow.isChecking else { return }
        Task { await flow.continueWithAddress(using: browser) }
    }

    // MARK: S7, S14

    private func waiting(title: String, say: String, words: Words) -> some View {
        SetupWindow(
            title: Text(verbatim: title), say: Text(verbatim: say), step: key,
            last: SetupLastLine(link: Text(verbatim: Words.actionCancel.string), isCancel: true) {
                flow.cancelVisit()
            }
        ) {
            WaitLine(Text(verbatim: words.string))
        } actions: {
            CommandButton(.standard, minimumWidth: PartSize.setupCommand) {
                Task { await flow.openPageAgain(using: browser) }
            } label: {
                Text(verbatim: Words.actionOpenPageAgain.string)
            }
            .disabled(flow.isReopening)
        }
    }

    // MARK: S10

    private var setUp: some View {
        SetupWindow(
            title: Text(verbatim: Words.setUpTitle.string), say: Text(verbatim: Words.setUpSay.string), step: key,
            last: SetupLastLine(
                Text(verbatim: Words.lastHaveOne.string), link: Text(verbatim: Words.actionSignIn.string)
            ) { leaveChoices(flow.signInInstead) }
        ) {
            SurfaceGroup {
                ChoiceRow(
                    Text(verbatim: Words.setUpThisMac.string), detail: Text(verbatim: Words.setUpThisMacDetail.string),
                    minHeight: PartSize.setupChoice
                ) { leaveChoices(flow.chooseThisMac) }
                .focused($choice, equals: 0)
                ChoiceRow(
                    Text(verbatim: Words.setUpAnother.string), detail: Text(verbatim: Words.setUpAnotherDetail.string),
                    minHeight: PartSize.setupChoice
                ) { leaveChoices(flow.chooseAnotherComputer) }
                .focused($choice, equals: 1)
            }
            .onKeyPress(.downArrow) {
                choice = 1
                return .handled
            }
            .onKeyPress(.upArrow) {
                choice = 0
                return .handled
            }
            .onAppear { choice = 0 }
        } actions: {
            EmptyView()
        }
    }

    /// Leaves S10 with no choice holding the keyboard: a row still focused as it fades out keeps it from the next
    /// step's field, and takes Return from the next step's main button.
    private func leaveChoices(_ move: () -> Void) {
        choice = nil
        move()
    }

    // MARK: S11, S11b

    private func install(continuing folder: URL?, served: Bool) -> some View {
        SetupWindow(
            title: Text(verbatim: Words.thisMacTitle.string),
            say: Text(
                verbatim: served ? Words.thisMacSayKept(flow.appName) : Words.thisMacSay(flow.appName)),
            step: key, under: blockWords ?? flow.refusal?.words,
            isRefusal: blockWords != nil || (flow.refusal?.needsChange ?? false),
            last: SetupLastLine(link: Text(verbatim: Words.actionBack.string), isCancel: true) { flow.back() }
        ) {
            SurfaceGroup {
                SurfaceRow(
                    Text(verbatim: Words.thisMacFiles.string),
                    detail: Text(verbatim: folder.map(files) ?? Words.thisMacFilesDetail.string))
                SurfaceRow(
                    Text(verbatim: Words.thisMacLogin.string), detail: Text(verbatim: Words.thisMacLoginDetail.string))
                SurfaceRow(
                    Text(verbatim: Words.thisMacOthers.string),
                    detail: Text(verbatim: Words.thisMacOthersDetail.string))
            }
        } actions: {
            CommandButton(.main, minimumWidth: PartSize.setupCommand, action: install) {
                Text(verbatim: Words.actionInstall.string)
            }
            .keyboardShortcut(.defaultAction)
            .disabled(blockWords != nil)
        }
    }

    /// Why this Mac can't have Marfa installed or updated now.
    private var blockWords: String? {
        switch flow.installBlock {
        case .notInApplications: Words.refusalNotInApplications(flow.appName)
        case .notThisBuild: Words.refusalNotThisBuild.string
        case nil: nil
        }
    }

    private func install() {
        Task { await flow.install(using: browser) }
    }

    private func tryAgain() {
        Task { await flow.tryAgain(using: browser) }
    }

    // MARK: The Marfa on this Mac

    @ViewBuilder private func thisMac(_ offer: SetupFlow.Offer) -> some View {
        switch offer {
        case .looking:
            SetupWindow(title: Text(verbatim: Words.thisMacTitle.string), step: key, last: back) {
                WaitLine(Text(verbatim: Words.thisMacLooking.string))
            } actions: {
                EmptyView()
            }
        case .install(let folder, let served): install(continuing: folder, served: served)
        case .use(let found, let status):
            there(.foundTitle, say: say(of: status), found) {
                main(status.needsStart ? .actionStartAndContinue : .actionContinueInBrowser) {
                    await flow.useMarfa(using: browser)
                }
            }
        case .update(let found):
            there(
                updateTitle,
                say: flow.updatesOnlyToStart ? Words.foundCantStartSay.string : Words.foundOlderSay(flow.appName),
                found, changesPrograms: true
            ) {
                main(.actionUpdate) { await flow.update(using: browser) }
            }
        case .updateWithHomebrew(let found, let answer):
            there(
                updateTitle,
                say: flow.updatesOnlyToStart
                    ? Words.foundCantStartHomebrewSay.string : Words.foundOlderHomebrewSay(flow.appName),
                found, homebrew: answer?.reason
            ) {
                main(.actionCopyCommand) { answer?.copyCommand() }.disabled(answer == nil)
            }
        case .putBackProgram(let found):
            there(.foundTitle, say: Words.foundNoProgramSay(flow.appName), found, changesPrograms: true) {
                main(.actionInstall) { await flow.update(using: browser) }
            }
        case .findFolder(let found):
            there(.foundNoFolderTitle, say: Words.foundNoFolderSay.string, found, changesPrograms: true) {
                CommandButton(.standard, minimumWidth: PartSize.setupCommand, action: install) {
                    Text(verbatim: Words.actionSetUpNewOne.string)
                }
                .disabled(blockWords != nil)
                main(.actionLookAgain) { await flow.lookAtThisMac() }
            }
        case .readAgain(let failure, let found):
            there(.foundTitle, say: Words.unreadable(failure.summary), found) {
                main(.actionLookAgain) { await flow.lookAtThisMac() }
            }
        }
    }

    private var updateTitle: Words { flow.updatesOnlyToStart ? .foundTitle : .foundOlderTitle }

    /// A Marfa that is on this Mac: where it is, what manages it, and what the window offers.
    ///
    /// `changesPrograms` holds the offer to where this app may install.
    private func there(
        _ title: Words, say: String, _ found: FoundMarfa?, homebrew: String? = nil, changesPrograms: Bool = false,
        @ViewBuilder actions: () -> some View
    ) -> some View {
        let block = changesPrograms ? blockWords : nil
        return SetupWindow(
            title: Text(verbatim: title.string), say: Text(verbatim: say), step: key,
            under: block ?? flow.refusal?.words, isRefusal: block != nil || (flow.refusal?.needsChange ?? false),
            last: back
        ) {
            if let found {
                SurfaceGroup {
                    SurfaceRow(
                        Text(verbatim: found.release.map(Words.marfaNamed) ?? Words.marfaName.string),
                        detail: Text(verbatim: files(found.folder)))
                    if found.isFromHomebrew {
                        SurfaceRow(
                            Text(verbatim: Words.homebrewTitle.string),
                            detail: Text(verbatim: homebrew ?? Words.homebrewDetail.string))
                    }
                }
            }
        } actions: {
            actions()
        }
    }

    private func main(_ words: Words, action: @escaping @MainActor () async -> Void) -> some View {
        CommandButton(.main, minimumWidth: PartSize.setupCommand) {
            Task { await action() }
        } label: {
            WaitingLabel(Text(verbatim: words.string), isWaiting: flow.isChecking)
        }
        .keyboardShortcut(.defaultAction)
    }

    private var back: SetupLastLine {
        SetupLastLine(link: Text(verbatim: Words.actionBack.string), isCancel: true) { flow.back() }
    }

    private func files(_ folder: URL) -> String {
        ThisMacRows.files(in: folder, home: flow.programs.marfaHome)
    }

    private func say(of status: ServerStatus) -> String {
        if status.needsStart { return Words.foundStoppedSay(flow.appName) }
        return status.claimed == false ? Words.foundNoOwnerSay(flow.appName) : Words.foundSay(flow.appName)
    }

    // MARK: S12

    private var installing: some View {
        SetupWindow(
            title: Text(verbatim: (flow.isUpdate ? Words.updatingTitle : .installingTitle).string),
            say: Text(verbatim: Words.installingSay.string),
            step: key, under: flow.programs.warnings.last
        ) {
            Steps(Self.steps(at: currentStage, stopped: nil))
        } actions: {
            CommandButton(.standard, minimumWidth: PartSize.setupCommand, action: flow.cancelInstall) {
                Text(verbatim: Words.actionCancel.string)
            }
            .keyboardShortcut(.cancelAction)
        }
    }

    private var currentStage: LocalPrograms.Stage {
        if case .installing(let stage) = flow.programs.marfa { return stage }
        return .downloading
    }

    // MARK: S13, S13d

    private func notInstalled(_ failure: InstallFailure) -> some View {
        let stage = LocalPrograms.Stage(failure.stage)
        let started = stage == .starting
        let title: Words = flow.isUpdate ? .notUpdatedTitle : started ? .notStartedTitle : .notInstalledTitle
        let say =
            switch failure.kind {
            case .proofFailed: Words.proofFailedSay(flow.appName)
            case .proofOutdated: Words.proofOutdatedSay(flow.appName)
            default: (!started ? Words.notInstalledSay : flow.isUpdate ? .notUpdatedSay : .notStartedSay).string
            }
        return SetupWindow(
            title: Text(verbatim: title.string),
            say: Text(verbatim: say), step: key,
            under: flow.programs.warnings.last,
            last: SetupLastLine(link: Text(verbatim: Words.actionBack.string), isCancel: true) { flow.back() }
        ) {
            Steps(Self.steps(at: stage, stopped: failure.summary))
        } actions: {
            if started, let log = flow.programs.marfaLog {
                CommandButton(.standard, minimumWidth: PartSize.setupCommand) {
                    NSWorkspace.shared.open(log)
                } label: {
                    Text(verbatim: Words.actionShowLog.string)
                }
            }
            if flow.canTryAgain {
                CommandButton(.main, minimumWidth: PartSize.setupCommand, action: tryAgain) {
                    Text(verbatim: Words.actionTryAgain.string)
                }
                .keyboardShortcut(.defaultAction)
            }
        }
    }

    // MARK: S13c

    /// Asks what to do about `release`, whose proof of who made it could not be downloaded.
    ///
    /// Try Again, which installs only with the proof, is the default.
    private func proofUnavailable(_ failure: InstallFailure, release: String) -> some View {
        SetupWindow(
            title: Text(verbatim: Words.proofUnavailableTitle(release)),
            say: Text(verbatim: Words.proofUnavailableSay.string), step: key,
            last: SetupLastLine(link: Text(verbatim: Words.actionCancel.string), isCancel: true) { flow.back() }
        ) {
            Steps(Self.steps(at: .downloading, stopped: failure.summary))
        } actions: {
            CommandButton(.standard, minimumWidth: PartSize.setupCommand) {
                Task { await flow.installAnyway(using: browser) }
            } label: {
                Text(verbatim: Words.actionInstallAnyway.string)
            }
            CommandButton(.main, minimumWidth: PartSize.setupCommand, action: install) {
                Text(verbatim: Words.actionTryAgain.string)
            }
            .keyboardShortcut(.defaultAction)
        }
    }

    // MARK: S15

    private func ready(_ marfa: SetupFlow.ReadyMarfa) -> some View {
        SetupWindow(
            title: Text(verbatim: Words.readyTitle.string),
            say: Text(verbatim: SetupFlow.readySay(of: marfa)), step: key, isDone: true
        ) {
            if marfa.keepsSettingsFile {
                SurfaceGroup {
                    ChoiceRow(
                        Text(verbatim: Words.readyKeepSettings.string),
                        detail: Text(verbatim: Words.readyKeepSettingsDetail.string),
                        minHeight: PartSize.setupChoice
                    ) {
                        NSWorkspace.shared.activateFileViewerSelecting([
                            marfa.folder.appending(path: "marfa.env", directoryHint: .notDirectory)
                        ])
                    }
                }
            }
        } actions: {
            CommandButton(.main, minimumWidth: PartSize.setupCommand, action: flow.done) {
                Text(verbatim: Words.actionDone.string)
            }
            .keyboardShortcut(.defaultAction)
        }
    }

    // MARK: Steps

    /// Download, install and start, at `stage`: the ones before it done, it under way or stopped, the rest to come.
    static func steps(at stage: LocalPrograms.Stage, stopped reason: String?) -> [StepItem] {
        let all: [(LocalPrograms.Stage, Words)] = [
            (.downloading, .stepDownload), (.installing, .stepInstall), (.starting, .stepStart),
        ]
        return all.map { each, words in
            let state: StepState =
                each < stage ? .done : each > stage ? .waiting : reason == nil ? .underWay : .stopped
            let detail = each == stage && reason?.isEmpty == false ? reason.map { Text(verbatim: $0) } : nil
            return StepItem(each.rawValue, Text(verbatim: words.string), state: state, detail: detail)
        }
    }

    /// The step as the window's cross-fade knows it: the title, the sentence and the slot fade when it changes.
    private var key: String {
        switch flow.step {
        case .signIn: "signIn"
        case .allow: "allow"
        case .setUp: "setUp"
        case .thisMac:
            switch flow.offer {
            case .looking: "thisMac.looking"
            case .install: "thisMac"
            case .use: "thisMac.use"
            case .update, .updateWithHomebrew: "thisMac.update"
            case .putBackProgram: "thisMac.putBackProgram"
            case .findFolder: "thisMac.findFolder"
            case .readAgain: "thisMac.readAgain"
            }
        case .installing: "installing"
        case .notInstalled: "notInstalled"
        case .proofUnavailable: "proofUnavailable"
        case .chooseOwner: "chooseOwner"
        case .ready: "ready"
        case .claim: "claim"
        }
    }
}

/// Keeps the setup window on its screen: it gives the window the height of the screen's visible frame as its room, and
/// moves the window up when it grows past the foot of that frame, such as at a larger text size.
private struct ScreenFit: NSViewRepresentable {
    @Binding var room: CGFloat?

    func makeNSView(context: Context) -> ScreenFitView {
        let view = ScreenFitView()
        view.tell = { room = $0 }
        return view
    }

    func updateNSView(_ view: ScreenFitView, context: Context) {
        view.tell = { room = $0 }
    }
}

final class ScreenFitView: NSView {
    var tell: (CGFloat) -> Void = { _ in }
    private var room: CGFloat?
    private var observers: [any NSObjectProtocol] = []

    isolated deinit {
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        observers = []
        guard let window else { return }
        for name in [NSWindow.didResizeNotification, NSWindow.didChangeScreenNotification] {
            observers.append(
                NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.fit() }
                })
        }
        fit()
    }

    private func fit() {
        guard let window, let visible = window.screen?.visibleFrame else { return }
        if room != visible.height {
            room = visible.height
            tell(visible.height)
        }
        let frame = SetupFlow.fitted(window.frame, in: visible)
        if frame != window.frame { window.setFrame(frame, display: true) }
    }
}
