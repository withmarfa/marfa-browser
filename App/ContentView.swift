import AppKit
import AuthenticationServices
import BrowserCore
import BrowserShell
import ItemEditor
import Marfa
import MarfaConnection
import SwiftUI

struct ContentView: View {
    let root: AppRoot
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Group {
            if let connection = root.connection {
                ConnectionView(root: root, connection: connection)
            } else {
                #if DEBUG
                ContentUnavailableView(
                    "No Marfa to open", systemImage: "externaldrive.badge.xmark",
                    description: Text(root.problem ?? "Set MARFA_API_URL and MARFA_API_KEY."))
                #else
                AddressForm(root: root)
                #endif
            }
        }
        .frame(minWidth: 420, minHeight: 320)
        .background(BrowserWindowMarker(windows: root.browserWindows))
        .onAppear { root.browserWindows.open = { openWindow(id: BrowserWindows.sceneID) } }
        .modifier(SignOutDialog(prompt: root.signOutPrompt))
        .unkeptTextReports(root.editorReports)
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
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession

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

    @ViewBuilder private var content: some View {
        switch connection.state {
        case .idle, .connecting:
            ProgressView("Opening \(connection.address.host() ?? "Marfa")…")
                .task { if case .idle = connection.state { await connection.open() } }
        case .needsSignIn:
            ContentUnavailableView {
                Label("Sign in to \(connection.address.host() ?? "Marfa")", systemImage: "person.badge.key")
            } description: {
                Text("You sign in in your browser, and the app never sees your password.")
            } actions: {
                Button("Sign In") { Task { await connection.signIn(using: webAuthenticationSession) } }
                    .keyboardShortcut(.defaultAction)
            }
        case .open:
            if let shell = root.shell {
                BrowserShellView(services: shell.services, backend: shell.backend, setAside: shell.setAside)
            }
        case .failed(let message):
            ContentUnavailableView {
                Label("Could not open the Marfa", systemImage: "exclamationmark.triangle")
            } description: {
                Text(message)
            } actions: {
                Button("Try Again") { Task { await connection.open() } }
            }
        }
    }
}

#if !DEBUG
/// Asks for the address of the Marfa to open.
private struct AddressForm: View {
    let root: AppRoot
    @State private var address = ""
    @State private var problem: String?

    var body: some View {
        Form {
            TextField("Marfa address", text: $address, prompt: Text("marfa.example.com"))
                .onSubmit(submit)
            if let problem {
                Text(problem).foregroundStyle(.red)
            }
            Button("Connect", action: submit)
                .keyboardShortcut(.defaultAction)
                .disabled(address.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .formStyle(.grouped)
        .padding()
    }

    private func submit() {
        do {
            try root.connect(to: address)
            problem = nil
        } catch {
            problem = error.description
        }
    }
}
#endif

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
