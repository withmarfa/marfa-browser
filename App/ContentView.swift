import AuthenticationServices
import BrowserShell
import Marfa
import MarfaConnection
import SwiftUI

struct ContentView: View {
    let root: AppRoot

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
        .modifier(SignOutDialog(prompt: root.signOutPrompt))
    }
}

/// Shows the question a sign-out waits on, and why a sign-out did not happen, when this window holds them.
///
/// Closing the window that holds the question answers it as Cancel does.
private struct SignOutDialog: ViewModifier {
    let prompt: SignOutPrompt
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
                    Button(choice.title, role: choice == .stay ? .cancel : choice == .discard ? .destructive : nil) {
                        prompt.answer(choice)
                    }
                }
            } message: { question in
                Text(question.message)
            }
            .alert(
                SignOutPrompt.noticeTitle,
                isPresented: Binding(
                    get: { holds && prompt.question == nil && prompt.notice != nil },
                    set: { if !$0 { prompt.dismissNotice() } }),
                presenting: prompt.notice
            ) { _ in
                Button("OK") {}
            } message: { notice in
                Text(notice)
            }
            .onAppear { prompt.windowAppeared(window) }
            .onChange(of: appearsActive) { _, active in
                if active { prompt.windowActivated(window) }
            }
            .onDisappear { prompt.windowClosed(window) }
    }
}

/// What the connection shows while it signs in and once it has opened the Marfa.
private struct ConnectionView: View {
    let root: AppRoot
    let connection: Connection
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession

    var body: some View {
        content
            .toolbar {
                ToolbarItem {
                    Button("Close Marfa") { Task { await root.disconnect() } }
                }
            }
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
        case .open(let instance, let copy):
            let shell = root.shell(for: connection, instance: instance, copy: copy)
            BrowserShellView(services: shell.services, backend: shell.backend)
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
