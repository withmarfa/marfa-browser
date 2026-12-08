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
            EmptyState(
                Text(Words.signInTo(address)), detail: Text(Words.signInDetail), actionTitle: Text(Words.signIn),
                actionSymbol: nil, isDefaultAction: true, onAction: signIn)
        case .unreachable(let address, let reason, let tryAgain):
            EmptyState(
                Text(Words.cantReach(address)), detail: Text(Words.cantReachDetail), reason: Text(verbatim: reason),
                actionTitle: Text(DesignWords.tryAgain), actionSymbol: nil, isDefaultAction: true, onAction: tryAgain)
        case .noMarfa(let reason):
            EmptyState(Text(Words.noMarfaToOpen), detail: Text(verbatim: reason))
        }
    }
}
