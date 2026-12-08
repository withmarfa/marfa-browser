import AppKit
import AuthenticationServices
import BrowserCore
import BrowserShell
import ItemEditor
import Marfa
import MarfaConnection
import Setup
import SwiftUI

struct ContentView: View {
    let root: AppRoot
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Group {
            if let connection = root.connection {
                ConnectionView(root: root, connection: connection, openSetup: openSetup)
            } else if let problem = root.problem {
                UnopenedWindow(title: AppMain.appName) { UnopenedMessage(.noMarfa(reason: problem)) }
            } else {
                // The setup window says what to do while it is up, so this window says nothing then.
                UnopenedWindow(title: AppMain.appName) {
                    if !root.isSetupShown { UnopenedMessage(.notOpen { openSetup(knownAddress: nil) }) }
                }
                .onAppear { openSetupOnce(knownAddress: nil) }
                .onChange(of: root.programs.isRemovingMarfa) { openSetupOnce(knownAddress: nil) }
            }
        }
        .background(BrowserWindowMarker(windows: root.browserWindows))
        .onAppear { root.browserWindows.open = { openWindow(id: BrowserWindows.sceneID) } }
        .modifier(SignOutDialog(prompt: root.signOutPrompt))
        .unkeptTextReports(root.editorReports)
    }

    /// Opens the setup window at the address, filled with a Marfa whose sign-in ended, or brings it forward.
    private func openSetup(knownAddress: String?) {
        if !root.isSetupShown { root.setup.start(knownAddress: knownAddress) }
        openWindow(id: SetupView.windowID)
    }

    /// Opens the setup window when no Marfa is open, unless it is on screen already, or once This Mac has finished
    /// removing the Marfa that was open.
    private func openSetupOnce(knownAddress: String?) {
        guard !root.isSetupShown, !root.programs.isRemovingMarfa else { return }
        openSetup(knownAddress: knownAddress)
    }
}

/// Shows the question a sign-out waits on, and why a sign-out did not happen, when this window holds them.
///
/// Closing the window that holds the question answers it as Cancel does. SwiftUI keeps the Settings window's view
/// when the window closes, so there `readsWindowClose` reads the close from the window itself as well as from
/// `onDisappear`.
struct SignOutDialog: ViewModifier {
    let prompt: SignOutPrompt
    var readsWindowClose = false
    @State private var window = UUID()
    @Environment(\.appearsActive) private var appearsActive

    func body(content: Content) -> some View {
        let round = prompt.round
        let holds = prompt.holder == window
        content
            .confirmationDialog(
                prompt.question?.title ?? "",
                isPresented: Binding(
                    get: { holds && prompt.question != nil },
                    set: { if !$0 { prompt.dismiss(round: round, window: window) } }),
                presenting: prompt.question
            ) { question in
                ForEach(question.choices, id: \.self) { choice in
                    Button(
                        question.title(of: choice),
                        role: choice == .stay ? .cancel : choice == .discard ? .destructive : nil
                    ) {
                        prompt.answer(choice)
                    }
                }
            } message: { question in
                Text(question.message)
            }
            // A quit answers Stay Signed In here, as its flush would, rather than being refused without a word.
            .dialogPreventsAppTermination(false)
            .alert(
                prompt.notice?.title ?? "",
                isPresented: Binding(
                    get: { holds && prompt.question == nil && prompt.notice != nil },
                    set: { if !$0 { prompt.dismissNotice() } }),
                presenting: prompt.notice
            ) { _ in
                Button("OK") {}
            } message: { notice in
                Text(notice.message)
            }
            .onAppear { prompt.windowAppeared(window) }
            .onChange(of: appearsActive) { _, active in
                if active { prompt.windowActivated(window) }
            }
            .onDisappear { prompt.windowClosed(window) }
            .background {
                if readsWindowClose { WindowCloseReader { [window] in prompt.windowClosed(window) } }
            }
    }
}

/// Calls `action` when the window that holds this view closes.
private struct WindowCloseReader: NSViewRepresentable {
    let action: () -> Void

    func makeNSView(context: Context) -> CloseView { CloseView() }

    func updateNSView(_ view: CloseView, context: Context) { view.action = action }

    final class CloseView: NSView {
        var action: (() -> Void)?
        private var observer: (any NSObjectProtocol)?

        isolated deinit {
            if let observer { NotificationCenter.default.removeObserver(observer) }
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let observer { NotificationCenter.default.removeObserver(observer) }
            observer = nil
            guard let window else { return }
            observer = NotificationCenter.default.addObserver(
                forName: NSWindow.willCloseNotification, object: window, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.action?() }
            }
        }
    }
}

/// What the connection shows while it signs in and once it has opened the Marfa.
private struct ConnectionView: View {
    let root: AppRoot
    let connection: Connection
    let openSetup: (_ knownAddress: String?) -> Void

    var body: some View {
        content
            .alert(
                "Some text could not be saved",
                isPresented: Binding(
                    get: { root.unsavedProblem != nil }, set: { if !$0 { root.dismissUnsavedProblem() } }),
                presenting: root.unsavedProblem
            ) { _ in
                Button("OK") {}
            } message: { problem in
                Text(problem)
            }
    }

    /// The Marfa's address as the window names it.
    private var address: String { connection.address.host() ?? connection.address.absoluteString }

    /// The title of a window that has not opened its Marfa: the app's name while the setup window is up.
    private var windowTitle: String { root.isSetupShown ? AppMain.appName : address }

    @ViewBuilder private var content: some View {
        switch connection.state {
        case .idle, .connecting:
            // While the setup window is up it says what is happening, so this window names no Marfa behind it.
            UnopenedWindow(title: windowTitle) {
                if !root.isSetupShown { UnopenedMessage(.opening(address)) }
            }
            .task { if case .idle = connection.state { await connection.open() } }
        case .needsSignIn:
            // The sign-in ended, or was never made: the setup window asks for it again, with the address filled, and
            // this window names no Marfa while it is up.
            UnopenedWindow(title: windowTitle) {
                if !root.isSetupShown {
                    UnopenedMessage(.notOpen { openSetup(SetupFlow.fieldText(for: connection.address)) })
                }
            }
            .onAppear { if !root.isSetupShown { openSetup(SetupFlow.fieldText(for: connection.address)) } }
        case .open:
            if let shell = root.shell {
                BrowserShellView(services: shell.services, backend: shell.backend, setAside: shell.setAside)
            }
        case .failed(let message):
            UnopenedWindow(title: address) {
                UnopenedMessage(
                    .unreachable(
                        address, reason: message, tryAgain: { Task { await connection.open() } },
                        useDifferent: {
                            Task {
                                await root.disconnect()
                                if root.connection == nil { openSetup(nil) }
                            }
                        }))
            }
        }
    }
}

/// Lists the window this view is in as a browser window, so the shortcuts that work in any app find it.
private struct BrowserWindowMarker: NSViewRepresentable {
    let windows: BrowserWindows

    func makeNSView(context: Context) -> MarkerView {
        MarkerView(windows: windows)
    }

    func updateNSView(_ view: MarkerView, context: Context) {}

    final class MarkerView: NSView {
        let windows: BrowserWindows

        init(windows: BrowserWindows) {
            self.windows = windows
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { nil }

        override func viewDidMoveToWindow() {
            if let window { windows.add(window) }
        }
    }
}
