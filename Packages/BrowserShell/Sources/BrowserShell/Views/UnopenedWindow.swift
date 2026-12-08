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
    /// No Marfa is open, and the setup window, where the person signs in or sets one up, is closed.
    case notOpen(signIn: @MainActor () -> Void)
    /// The Marfa at this address could not be reached, for this reason. Use a Different Marfa… closes it and asks
    /// for another.
    case unreachable(
        String, reason: String, tryAgain: @MainActor () -> Void, useDifferent: @MainActor () -> Void)
    /// The Marfa named in a Debug build's environment cannot be used, for this reason.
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
            LoadingSpinner(Text(Words.opening(address)))
        case .notOpen(let signIn):
            EmptyState(
                Text(Words.noMarfaToOpen), actionTitle: Text(Words.signIn), actionSymbol: nil, isDefaultAction: true,
                onAction: signIn)
        case .unreachable(let address, let reason, let tryAgain, let useDifferent):
            EmptyState(
                Text(Words.cantReach(address)), detail: Text(Words.cantReachDetail), reason: Text(verbatim: reason),
                actionTitle: Text(DesignWords.tryAgain), actionSymbol: nil, isDefaultAction: true, onAction: tryAgain
            )
            .otherAction(Text(Words.useDifferentMarfa), action: useDifferent)
        case .noMarfa(let reason):
            EmptyState(Text(Words.noMarfaToOpen), detail: Text(verbatim: reason))
        }
    }
}
