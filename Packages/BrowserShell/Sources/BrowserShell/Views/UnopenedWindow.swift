import BrowserDesign
import SwiftUI

/// A main window whose Marfa is not open: the bar with every control dimmed, and one page on the desk.
///
/// The window's title is the Marfa's address, so the Window menu and Mission Control name what it is opening.
public struct UnopenedWindow<Content: View>: View {
    private let title: String
    private let content: Content

    /// Creates the window.
    ///
    /// - Parameters:
    ///   - title: The Marfa's address, or the app's name before there is one.
    ///   - content: What the page says, such as an ``UnopenedMessage``.
    public init(title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    public var body: some View {
        Desk {
            StandardBar(model: nil)
        } content: {
            PageSheet { content }
        }
        .windowChrome(model: nil, title: title)
        .frame(minWidth: ShellWindow.minimumSize.width, minHeight: ShellWindow.minimumSize.height)
    }
}

/// Why a window's Marfa is not open, and what the person can do.
public enum UnopenedState {
    /// The app is opening the Marfa at this address.
    case opening(String)
    /// The Marfa at this address needs the owner to sign in.
    case signIn(String, signIn: @MainActor () -> Void)
    /// The Marfa at this address could not be reached, for this reason.
    case unreachable(String, reason: String, tryAgain: @MainActor () -> Void)
    /// A Debug build has no Marfa named in its environment.
    case noMarfa(reason: String)
}

/// What an unopened window's page says: what happened and what to do, with the technical reason on a quieter line.
public struct UnopenedMessage: View {
    private let state: UnopenedState

    public init(_ state: UnopenedState) {
        self.state = state
    }

    public var body: some View {
        switch state {
        case .opening(let address):
            EmptyState(Text(Words.opening(address)))
        case .signIn(let address, let signIn):
            message(
                Text(Words.signInTo(address)), detail: Text(Words.signInDetail), reason: nil,
                action: Text(Words.signIn), perform: signIn)
        case .unreachable(let address, let reason, let tryAgain):
            message(
                Text(Words.cantReach(address)), detail: Text(Words.cantReachDetail), reason: Text(verbatim: reason),
                action: Text(DesignWords.tryAgain), perform: tryAgain)
        case .noMarfa(let reason):
            EmptyState(Text(Words.noMarfaToOpen), detail: Text(verbatim: reason))
        }
    }

    /// The message with its one command, which is the window's default.
    ///
    /// It stands as ``EmptyState`` does, whose command always carries New Item's plus.
    private func message(
        _ title: Text, detail: Text, reason: Text?, action: Text, perform: @escaping @MainActor () -> Void
    ) -> some View {
        VStack(spacing: Spacing.step8) {
            Spacer(minLength: 0)
            title.textStyle(.title3).foregroundStyle(DesignColor.text)
            detail
                .textStyle(.body)
                .foregroundStyle(DesignColor.textSecondary)
                .frame(maxWidth: PartSize.emptyDetail)
                .fixedSize(horizontal: false, vertical: true)
            if let reason {
                reason
                    .textStyle(.callout)
                    .foregroundStyle(DesignColor.textTertiary)
                    .frame(maxWidth: PartSize.emptyDetail)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
            CommandButton(.main, action: perform) { action }
                .keyboardShortcut(.defaultAction)
                .padding(.top, Spacing.tight)
            Color.clear.frame(height: PartSize.emptyLift)
            Spacer(minLength: 0)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
