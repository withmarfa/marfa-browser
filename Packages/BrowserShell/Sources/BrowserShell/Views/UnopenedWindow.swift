import AppKit
import BrowserDesign
import SwiftUI

/// A main window whose Marfa is not open: the bar with every control dimmed, and one page on the desk.
///
/// The window's title is the Marfa's address, so the Window menu and Mission Control name what it is opening. While
/// the setup window is up and in front, the page says nothing, so this window never competes with it; once this window
/// comes to the front, or the person moves to another app, the page says what to do.
public struct UnopenedWindow<Content: View>: View {
    private let title: String
    private let setupShown: Bool
    private let content: Content
    @Environment(\.appearsActive) private var appearsActive
    @State private var appIsActive = NSApp?.isActive ?? true

    /// Creates the window.
    ///
    /// - Parameters:
    ///   - title: The Marfa's address, or the app's name before there is one.
    ///   - setupShown: Whether the setup window is open, and says what to do while it is in front.
    ///   - content: What the page says, such as an ``UnopenedMessage``.
    public init(title: String, setupShown: Bool = false, @ViewBuilder content: () -> Content) {
        self.title = title
        self.setupShown = setupShown
        self.content = content()
    }

    /// Whether the page speaks: always, except while the setup window is open and another window of the active app, the
    /// setup window, is in front.
    static func showsMessage(setupShown: Bool, isActive: Bool, appIsActive: Bool) -> Bool {
        !setupShown || isActive || !appIsActive
    }

    public var body: some View {
        Desk {
            StandardBar(model: nil)
        } content: {
            PageSheet {
                if Self.showsMessage(setupShown: setupShown, isActive: appearsActive, appIsActive: appIsActive) {
                    content
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            appIsActive = true
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
            appIsActive = false
        }
        .windowChrome(model: nil, title: title)
        .scaledFrame(minWidth: ShellWindow.minimumSize.width)
        .frame(minHeight: ShellWindow.minimumSize.height)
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
                Text(Words.noMarfaToOpen.string), actionTitle: Text(Words.signIn.string), actionSymbol: nil,
                isDefaultAction: true,
                onAction: signIn)
        case .unreachable(let address, let reason, let tryAgain, let useDifferent):
            EmptyState(
                Text(Words.cantReach(address)), detail: Text(Words.cantReachDetail.string),
                reason: Text(verbatim: reason),
                actionTitle: Text(DesignWords.tryAgain), actionSymbol: nil, isDefaultAction: true, onAction: tryAgain
            )
            .otherAction(Text(Words.useDifferentMarfa.string), action: useDifferent)
        case .noMarfa(let reason):
            EmptyState(Text(Words.noMarfaToOpen.string), detail: Text(verbatim: reason))
        }
    }
}
