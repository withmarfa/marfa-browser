import AppKit
import BrowserDesign
import SwiftUI

/// This Mac, a page of Your Marfa: the programs Marfa Browser installed on this Mac, Marfa and the connector host, with
/// what is true of each and what can be done.
///
/// Every install, update, stop and removal runs in ``LocalPrograms``, so leaving the page or closing the window does
/// not stop it, and the page shows the same state when it comes back. It reads the programs' state when it appears;
/// each piece of work reads it again when it ends.
public struct ThisMacPage: View {
    private let programs: LocalPrograms
    private let context: ThisMacContext
    @State private var question: Question?

    /// What the page asks before it acts.
    enum Question: Identifiable {
        case stopMarfa
        case removeMarfa
        case removeHost

        var id: Self { self }
    }

    public init(programs: LocalPrograms, context: ThisMacContext) {
        self.programs = programs
        self.context = context
    }

    public var body: some View {
        ThisMacContent(programs: programs, context: context, question: $question)
            .task { await programs.readThisMac(open: context.control) }
            .alert(
                title, isPresented: Binding(get: { question != nil }, set: { if !$0 { question = nil } }),
                presenting: question
            ) { asked in
                Button(Words.actionCancel.string, role: .cancel) {}
                Button(asked == .stopMarfa ? Words.actionStop.string : Words.actionRemove.string, role: .destructive) {
                    act(on: asked)
                }
            } message: { asked in
                Text(verbatim: message(for: asked))
            }
            .dialogPreventsAppTermination(false)
    }

    private var title: String {
        switch question {
        case .stopMarfa: Words.stopMarfaTitle.string
        case .removeMarfa: Words.removeMarfaTitle.string
        case .removeHost, nil: Words.removeHostTitle.string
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
        }
    }

    private func act(on question: Question) {
        let (programs, context) = (programs, context)
        let closesFirst = ThisMacRows(programs: programs, context: context).isOpenMarfaThisMacs
        Task {
            switch question {
            case .stopMarfa: await programs.stopMarfa()
            case .removeMarfa: await programs.removeMarfa(closingFirst: closesFirst ? context.closeOpenMarfa : nil)
            case .removeHost: await programs.removeHost(on: context.control)
            }
        }
    }
}

/// The page's content, drawn from the programs' state; the render tests draw it with no window.
struct ThisMacContent: View {
    let programs: LocalPrograms
    let context: ThisMacContext
    @Binding var question: ThisMacPage.Question?

    var body: some View {
        let rows = ThisMacRows(programs: programs, context: context)
        PageContainer(.yourMarfa, spacing: Spacing.section) {
            PageTitle(Text(verbatim: Words.pageTitle.string), detail: Text(verbatim: Words.pageLead(context.appName)))
            if let marfa = rows.marfa {
                SurfaceSection(
                    Text(verbatim: Words.pageMarfa.string), caption: Text(verbatim: Words.marfaCaption.string)
                ) {
                    ProgramRowView(row: marfa, symbol: .server, perform: perform)
                    if let files = rows.marfaFiles, let folder = programs.serverFolder {
                        SurfaceRow(Text(verbatim: Words.marfaFiles.string), detail: Text(verbatim: files)) {
                            CommandButton(.standard, isSmall: true) {
                                NSWorkspace.shared.activateFileViewerSelecting([folder])
                            } label: {
                                Text(verbatim: Words.actionShowInFinder.string)
                            }
                        }
                    }
                    SurfaceRow(Text(verbatim: Words.marfaRemoveRow.string)) {
                        RemoveButton(isEnabled: rows.canRemoveMarfa) { question = .removeMarfa }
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
                        RemoveButton(isEnabled: rows.canRemoveHost) { question = .removeHost }
                    }
                }
            }
        }
        .animation(.easeInOut(duration: Motion.duration), value: rows.marfa == nil)
        .animation(.easeInOut(duration: Motion.duration), value: rows.showsHostControls)
    }

    private func perform(_ action: RowAction) {
        let (programs, context) = (programs, context)
        switch action {
        case .stop: question = .stopMarfa
        case .start: Task { await programs.startMarfa() }
        case .update:
            guard let control = context.control else { return }
            Task { await programs.updateMarfa(using: control) }
        case .showMarfaLog:
            if let log = programs.marfaLog { NSWorkspace.shared.open(log) }
        case .install, .tryAgain:
            guard let control = context.control else { return }
            Task { await programs.installHost(on: control, named: context.hostName) }
        case .installAnyway:
            guard let control = context.control else { return }
            Task { await programs.installHostAnyway(on: control, named: context.hostName) }
        case .declineInstall: programs.declineHostInstall(open: context.control?.address)
        case .showHostLog:
            switch programs.connectorHost {
            case .failed(let failure), .proofFailed(let failure):
                if let file = HostLog.write(failure) { NSWorkspace.shared.open(file) }
            default: break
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
        case .installAnyway: Words.actionInstallAnyway.string
        case .declineInstall: Words.actionCancel.string
        case .tryAgain, .retryUnlisting, .settleHost: Words.actionTryAgain.string
        case .checkForUpdates: Words.actionCheckForUpdates.string
        }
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
