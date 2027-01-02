import AppKit
import AppleBridgeControl
import AuthenticationServices
import BrowserCore
import BrowserDesign
import MarfaAPI
import MarfaInstall
import SwiftUI

/// This Mac, a page of Your Marfa: the programs Marfa Browser runs on this Mac for the Marfa (Marfa, the connector host
/// and the Apple bridge), with what is true of each and what can be done.
///
/// Every install, update, stop and removal runs in ``LocalPrograms``, so leaving the page or closing the window does
/// not stop it, and the page shows the same state when it comes back. It reads the programs' state when it appears
/// and when the app becomes active, and each piece of work reads it again when it ends. An install or a removal also
/// reads the program first, and does nothing when it is no longer as the page showed it. What the page asks about
/// first does nothing either once the program is no longer as it was when asked.
public struct ThisMacPage: View {
    private let programs: LocalPrograms
    private let context: ThisMacContext
    private let bridge: AppleBridge?
    @State private var question: Asked?

    /// What the page asks before it acts.
    enum Question: Hashable {
        case stopMarfa
        case removeMarfa
        case removeHost
        /// Turning off the bridge while it serves this many approved plugins.
        case turnOffBridge(Int)
        case removeBridge
        case replaceBridge
        case revokeBridge(BridgePlugin)
    }

    /// A question as it was asked, which the answer is held against: a read can end while it is open.
    struct Asked {
        let question: Question
        /// How the program it is about stood, as This Mac showed it.
        let facts: ProgramFacts?

        @MainActor init(_ question: Question, programs: LocalPrograms, bridge: AppleBridge?) {
            self.question = question
            facts =
                switch question {
                case .stopMarfa, .removeMarfa: ProgramFacts(programs.thisMacMarfa)
                case .removeHost: ProgramFacts(programs.connectorHost)
                case .turnOffBridge, .removeBridge, .replaceBridge, .revokeBridge: bridge?.shown
                }
        }
    }

    public init(programs: LocalPrograms, context: ThisMacContext, bridge: AppleBridge?) {
        self.programs = programs
        self.context = context
        self.bridge = bridge
    }

    public var body: some View {
        ThisMacContent(programs: programs, context: context, bridge: bridge, question: $question)
            .task {
                forgetChanges()
                await programs.readThisMac(open: context.control)
            }
            .task { await bridge?.read() }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                Task { await programs.readThisMac(open: context.control) }
                Task { await bridge?.read() }
            }
            .alert(
                title, isPresented: Binding(get: { question != nil }, set: { if !$0 { question = nil } }),
                presenting: question
            ) { asked in
                Button(Words.actionCancel.string, role: .cancel) {}
                Button(Self.action(for: asked.question), role: .destructive) {
                    Task { await Self.act(on: asked, programs: programs, context: context, bridge: bridge) }
                }
            } message: { asked in
                Text(verbatim: message(for: asked.question))
            }
            .alert(
                Words.thisMacChanged.string,
                isPresented: Binding(
                    get: { programs.changedSinceShown || bridge?.changedSinceShown == true },
                    set: { if !$0 { forgetChanges() } })
            ) {}
            .alert(
                Words.homebrewTitle.string,
                isPresented: Binding(
                    get: { programs.homebrewAnswer != nil }, set: { if !$0 { programs.homebrewAnswer = nil } }),
                presenting: programs.homebrewAnswer
            ) { answer in
                Button(Words.actionCopyCommand.string) { answer.copyCommand() }
                Button(Words.actionCancel.string, role: .cancel) {}
            } message: { answer in
                Text(verbatim: answer.reason)
            }
            .dialogPreventsAppTermination(false)
    }

    private func forgetChanges() {
        programs.changedSinceShown = false
        programs.homebrewAnswer = nil
        bridge?.changedSinceShown = false
    }

    private var title: String {
        switch question?.question {
        case .stopMarfa: Words.stopMarfaTitle.string
        case .removeMarfa: Words.removeMarfaTitle.string
        case .removeHost, nil: Words.removeHostTitle.string
        case .turnOffBridge: Words.turnOffBridgeTitle.string
        case .removeBridge: Words.removeBridgeTitle.string
        case .replaceBridge: Words.replaceBridgeTitle.string
        case .revokeBridge(let plugin): Words.revokeBridgeTitle(Words.bridgePluginTitle(plugin.app.displayName))
        }
    }

    private static func action(for question: Question) -> String {
        switch question {
        case .stopMarfa: Words.actionStop.string
        case .removeMarfa, .removeHost, .removeBridge: Words.actionRemove.string
        case .turnOffBridge: Words.actionTurnOff.string
        case .replaceBridge: Words.actionReplace.string
        case .revokeBridge: Words.actionRevoke.string
        }
    }

    private func message(for question: Question) -> String {
        let rows = ThisMacRows(programs: programs, context: context)
        switch question {
        case .stopMarfa:
            return rows.isOpenMarfaThisMacs
                ? Words.stopMarfaMessageOpen(context.appName) : Words.stopMarfaMessage.string
        case .removeMarfa:
            return rows.isOpenMarfaThisMacs
                ? Words.removeMarfaMessageOpen(context.appName) : Words.removeMarfaMessage.string
        case .removeHost:
            return Words.hostCaption.string
        case .turnOffBridge(let approved):
            return Words.turnOffBridgeMessage(approved)
        case .removeBridge:
            return Words.removeBridgeMessage.string
        case .replaceBridge:
            return Words.replaceBridgeMessage.string
        case .revokeBridge:
            return Words.revokeBridgeMessage.string
        }
    }
}

extension ThisMacPage {
    /// Does what was confirmed.
    static func act(
        on asked: Asked, programs: LocalPrograms, context: ThisMacContext, bridge: AppleBridge?
    ) async {
        let closesFirst = ThisMacRows(programs: programs, context: context).isOpenMarfaThisMacs
        switch asked.question {
        case .stopMarfa: await programs.stopMarfa(asShown: asked.facts)
        case .removeMarfa:
            await programs.removeMarfa(
                closingFirst: closesFirst ? context.closeOpenMarfa : nil, asShown: asked.facts)
        case .removeHost: await programs.removeHost(on: context.control, asShown: asked.facts)
        case .turnOffBridge: await bridge?.turnOff(asShown: asked.facts)
        case .removeBridge: await bridge?.remove(asShown: asked.facts)
        case .replaceBridge: await bridge?.turnOn(replacingAnother: true, asShown: asked.facts)
        case .revokeBridge(let plugin):
            await bridge?.revoke(plugin.rawValue, asShown: asked.facts) {
                let host = hostState(programs, open: context.control) ?? .unknown
                return await removeKey(of: plugin, on: context.control, thisMacHost: host)
            }
        }
    }

    /// Removes the key of `plugin` from the open Marfa, and answers whether no key of this Mac's bridge is left there.
    ///
    /// A Marfa that doesn't hold the plugin holds no key of it. While this Mac's connector host is linked to another
    /// Marfa, or another host runs the plugin, the open Marfa's key is from another Mac's bridge, so it stays.
    static func removeKey(of plugin: BridgePlugin, on control: (any MarfaControl)?, thisMacHost: ThisMacHostState)
        async -> Bool
    {
        guard let control else { return true }
        if case .linkedToAnother = thisMacHost { return true }
        let linked: String? = if case .linked(let id) = thisMacHost { id } else { nil }
        do {
            if let host = try await control.connectorHost(ofPlugin: plugin.rawValue), host != linked { return true }
            try await control.changeConnectorSettings([BridgePlugin.keySetting: .remove], ofPlugin: plugin.rawValue)
            return true
        } catch {
            return error.isNotFound
        }
    }

    /// How the connector host on this Mac stands for the open Marfa, or `nil` with none open.
    static func hostState(_ programs: LocalPrograms, open control: (any MarfaControl)?) -> ThisMacHostState? {
        guard let address = control?.address else { return nil }
        return ThisMacHost.state(
            of: programs.shownHost(open: address), canInstall: programs.canInstallHost, open: address)
    }
}

/// The page's content, drawn from the programs' state; the render tests draw it with no window.
struct ThisMacContent: View {
    let programs: LocalPrograms
    let context: ThisMacContext
    let bridge: AppleBridge?
    @Binding var question: ThisMacPage.Asked?
    @Environment(\.webAuthenticationSession) private var session

    var body: some View {
        let rows = ThisMacRows(programs: programs, context: context)
        PageContainer(.yourMarfa, spacing: Spacing.section) {
            PageTitle(Text(verbatim: Words.pageTitle.string), detail: Text(verbatim: Words.pageLead(context.appName)))
            if let marfa = rows.marfa {
                SurfaceSection(
                    Text(verbatim: Words.pageMarfa.string),
                    caption: rows.showsRemoveMarfa
                        ? Text(verbatim: (rows.isMarfaFromHomebrew ? Words.marfaHomebrewCaption : .marfaCaption).string)
                        : nil
                ) {
                    ProgramRowView(row: marfa, symbol: .server, perform: perform)
                    if let files = rows.marfaFiles, let folder = programs.thisMacMarfa.folder {
                        SurfaceRow(Text(verbatim: Words.marfaFiles.string), detail: Text(verbatim: files)) {
                            CommandButton(.standard, isSmall: true) {
                                NSWorkspace.shared.activateFileViewerSelecting([folder])
                            } label: {
                                Text(verbatim: Words.actionShowInFinder.string)
                            }
                            .disabled(!rows.canShowMarfaFiles)
                        }
                    }
                    if rows.showsRemoveMarfa {
                        SurfaceRow(Text(verbatim: Words.marfaRemoveRow.string)) {
                            RemoveButton(isEnabled: rows.canRemoveMarfa) {
                                if rows.isMarfaFromHomebrew { askHomebrew(to: .remove) } else { ask(.removeMarfa) }
                            }
                        }
                    }
                }
                .transition(.opacity)
            }
            SurfaceSection(
                Text(verbatim: Words.pageHost.string),
                caption: rows.showsHostControls ? Text(verbatim: Words.hostCaption.string) : nil
            ) {
                ProgramRowView(row: rows.host, symbol: .devices, perform: perform)
                if rows.showsHostControls {
                    SurfaceRow(
                        Text(verbatim: Words.hostDailyUpdates.string),
                        detail: Text(verbatim: Words.hostDailyUpdatesDetail.string)
                    ) {
                        Toggle(
                            Words.hostDailyUpdates.string,
                            isOn: Binding(
                                get: { rows.dailyUpdates },
                                set: { on in Task { await programs.setHostDailyUpdates(on) } })
                        )
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .disabled(!rows.canChangeDailyUpdates)
                    }
                    SurfaceRow(Text(verbatim: Words.hostRemoveRow.string)) {
                        RemoveButton(isEnabled: rows.canRemoveHost) { ask(.removeHost) }
                    }
                }
            }
            if let bridge, bridge.isShown {
                BridgeSection(bridge: bridge, ask: ask)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: Motion.duration), value: rows.marfa == nil)
        .animation(.easeInOut(duration: Motion.duration), value: rows.showsHostControls)
        .animation(.easeInOut(duration: Motion.duration), value: bridge?.isShown == true)
    }

    private func ask(_ asking: ThisMacPage.Question) {
        question = ThisMacPage.Asked(asking, programs: programs, bridge: bridge)
    }

    private func askHomebrew(to task: LocalPrograms.HomebrewTask) {
        Task { programs.homebrewAnswer = await programs.askHomebrew(to: task) }
    }

    private func perform(_ action: RowAction) {
        let (programs, context, session) = (programs, context, session)
        switch action {
        case .stop: ask(.stopMarfa)
        case .start: Task { await programs.startMarfa() }
        case .update where programs.thisMacMarfa.found?.isFromHomebrew == true: askHomebrew(to: .update)
        case .update where programs.startNeedsUpdate: Task { await programs.updateToItsPrograms() }
        case .update:
            guard let control = context.control else { return }
            Task { await programs.updateMarfa(using: control) }
        case .showMarfaLog:
            if let log = programs.marfaLog { NSWorkspace.shared.open(log) }
        case .install, .tryAgain:
            guard let control = context.control else { return }
            Task { await programs.installHost(on: control, named: context.hostName, confirmingWith: session) }
        case .declineInstall: programs.declineHostInstall(open: context.control?.address)
        case .showHostLog:
            if let failure = programs.hostLog(open: context.control?.address), let file = HostLog.write(failure) {
                NSWorkspace.shared.open(file)
            }
        case .checkForUpdates: Task { await programs.checkHostUpdate() }
        case .updateHost: Task { await programs.updateHost() }
        case .retryUnlisting:
            guard let control = context.control else { return }
            Task { await programs.retryUnlisting(on: control) }
        case .settleHost:
            guard let control = context.control else { return }
            Task { await programs.settleHost(on: control) }
        }
    }
}

/// A program's row: its tile, its name, its line, and its buttons or the work under way, which cross-fade as its
/// state changes while the row keeps its height.
private struct ProgramRowView: View {
    let row: ProgramRow
    let symbol: Symbol
    let perform: (RowAction) -> Void

    var body: some View {
        SurfaceRow(Text(verbatim: row.name)) {
            RowTile(symbol)
        } detail: {
            if let line = row.line {
                Group {
                    if line.needsYou {
                        RowStatus(Text(verbatim: line.words), tone: .needsYou, says: true)
                    } else {
                        RowDetail(Text(verbatim: line.words))
                    }
                }
                .id(line)
                .transition(.opacity)
            }
        } trailing: {
            end
                .id(row.end)
                .transition(.opacity)
        }
        .animation(.easeInOut(duration: Motion.duration), value: row)
    }

    @ViewBuilder private var end: some View {
        switch row.end {
        case .working(let words):
            RowStatus(Text(verbatim: words), tone: .working)
        case .buttons(let buttons):
            HStack(spacing: Spacing.step8) {
                ForEach(buttons, id: \.action) { button in
                    CommandButton(button.isMain ? .main : .standard, isSmall: true) {
                        perform(button.action)
                    } label: {
                        Text(verbatim: Self.words(for: button.action))
                    }
                    .disabled(!button.isEnabled)
                }
            }
        }
    }

    private static func words(for action: RowAction) -> String {
        switch action {
        case .start: Words.actionStart.string
        case .stop: Words.actionStop.string
        case .update, .updateHost: Words.actionUpdate.string
        case .showMarfaLog, .showHostLog: Words.actionShowLog.string
        case .install: Words.actionInstall.string
        case .declineInstall: Words.actionCancel.string
        case .tryAgain, .retryUnlisting, .settleHost: Words.actionTryAgain.string
        case .checkForUpdates: Words.actionCheckForUpdates.string
        }
    }
}

extension HomebrewAnswer {
    /// Puts the command on the clipboard, for Terminal.
    @MainActor func copyCommand() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(command, forType: .string)
    }
}

/// Remove at a row's end, in the destructive role, which asks first.
private struct RemoveButton: View {
    let isEnabled: Bool
    let action: @MainActor () -> Void

    var body: some View {
        CommandButton(command: .remove, isSmall: true, action: action)
            .disabled(!isEnabled)
    }
}

/// The connector host's failed install, kept in a file that Show Log opens.
enum HostLog {
    /// Writes the log to a file of its own in the temporary folder, or `nil` when it cannot.
    static func write(_ failure: HostFailure) -> URL? {
        let file = FileManager.default.temporaryDirectory.appending(path: "Connector host install.log")
        do {
            try Data(failure.log.utf8).write(to: file, options: .atomic)
            return file
        } catch {
            return nil
        }
    }
}
