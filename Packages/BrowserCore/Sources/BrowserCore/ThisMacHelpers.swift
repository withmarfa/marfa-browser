import AuthenticationServices
import Observation
import SwiftUI

/// A program on this Mac that a plugin can need before it runs, such as the connector host.
///
/// `Setup` looks after the programs on this Mac and `OwnerPages` shows a plugin's page; neither may depend on the
/// other, so a plugin's page asks each helper `AppRoot` gives it what the plugin needs of it here. An implementation is
/// `Observable`, so a page that asks draws again when the helper's state moves.
@MainActor
public protocol ThisMacHelper: AnyObject, Observable {
    /// What `plugin` needs of this helper before it runs, or `nil` when it needs nothing.
    func need(of plugin: ThisMacPlugin) -> ThisMacNeed?
}

/// What a helper is told of a plugin.
public struct ThisMacPlugin: Hashable, Sendable {
    /// The connector host the plugin's connector runs on, by its ID in the open Marfa, or `nil` for none.
    public let host: String?

    public init(host: String?) {
        self.host = host
    }
}

/// One thing a plugin needs of a helper, in the words its page's next-step line shows.
public struct ThisMacNeed: Hashable, Sendable {
    /// Where the need comes in the order a plugin's page meets its needs.
    ///
    /// Choosing where it runs comes first, then what this Mac must do for it; the plugin's own settings and sign-in
    /// come after both.
    public enum Step: Int, Comparable, Sendable {
        /// Instead of choosing where the plugin runs, while no host runs it.
        case whereItRuns
        /// Once it has a host.
        case onThisMac

        public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    public let step: Step
    /// The need as one sentence for the person, which ends with a period.
    public let words: String

    public init(_ step: Step, words: String) {
        self.step = step
        self.words = words
    }
}

/// The connector host on this Mac, as a plugin's page shows it and runs a connector on it.
@MainActor
public protocol ThisMacConnectorHost: ThisMacHelper {
    /// How the host on this Mac stands for the open Marfa, as the last read found it.
    var state: ThisMacHostState { get }

    /// Reads the host on this Mac again. A read while the host is being installed waits for nothing and changes nothing.
    func read() async

    /// Gives the open Marfa a host on this Mac, and answers its ID there, or `nil` when there is none.
    ///
    /// A host already linked to the open Marfa is answered at once. With none, it installs one and links it, as This
    /// Mac's Install does; an install already under way is waited for, never started twice. A failed install leaves
    /// ``state`` at ``ThisMacHostState/failed(_:)``, and one that cannot be tried again installs nothing.
    ///
    /// The Marfa makes a host only for an owner who signed in lately, so an install can have the owner confirm it's them
    /// through `session`, the page's. When they don't, nothing is installed, and the install can be tried again.
    func link(confirmingWith session: WebAuthenticationSession?) async -> String?

    /// Opens the log of the install that failed.
    func showLog()
}

/// How the connector host on this Mac stands for the open Marfa.
public enum ThisMacHostState: Hashable, Sendable {
    /// Not read yet.
    case unknown
    /// None is linked to the open Marfa, and ``ThisMacConnectorHost/link(confirmingWith:)`` can install one.
    case canInstall
    /// One is being installed and linked.
    case installing
    /// The last install failed, and ``ThisMacConnectorHost/need(of:)`` says why.
    case failed(ThisMacHostFailure)
    /// One is linked to the open Marfa, with this ID there.
    case linked(String)
    /// One is linked to another Marfa, at the address given, so the plugins this Mac's Apple bridge approved are that
    /// Marfa's.
    case linkedToAnother(String)
    /// None can be linked from a plugin's page, for the reason given, such as a build that can't install one.
    case unavailable(String)

    /// What a plugin's page may offer after the last install failed, or `nil` when it did not.
    public var failure: ThisMacHostFailure? {
        if case .failed(let failure) = self { failure } else { nil }
    }
}

/// What a plugin's page may offer after an install of the connector host failed.
public struct ThisMacHostFailure: Hashable, Sendable {
    /// Whether ``ThisMacConnectorHost/showLog()`` has a log to open.
    public let hasLog: Bool
    /// Whether ``ThisMacConnectorHost/link(confirmingWith:)`` tries again; when it cannot, nothing is installed until
    /// something else changes, such as an update to the app.
    public let canTryAgain: Bool

    public init(hasLog: Bool, canTryAgain: Bool) {
        self.hasLog = hasLog
        self.canTryAgain = canTryAgain
    }
}
