import AuthenticationServices
import Foundation
import Marfa
import SwiftUI

/// What a typed address turned out to be.
public enum AddressAnswer: Sendable, Hashable {
    /// The text is not an address the app can use, for the reason given.
    case notAnAddress(String)
    /// The text is the address `URL`, and this is what answers there.
    case checked(URL, AddressCheck)
}

/// What the setup window asks the browser to open.
public enum SignInRequest: Sendable, Hashable {
    /// The Marfa's own sign-in, which asks for the setup code first when the Marfa has no owner.
    case signIn(address: URL)
    /// A new Marfa's one-time setup link, so the owner is chosen and the app allowed in one visit.
    case setupLink(address: URL, link: URL)

    /// The Marfa signed in to.
    public var address: URL {
        switch self {
        case .signIn(let address), .setupLink(let address, _): address
        }
    }
}

/// How a sign-in through the browser ended.
public enum SignInOutcome: Sendable, Hashable {
    /// The owner allowed the app, and its Marfa is open.
    case opened
    /// The browser was closed before the owner answered.
    case canceled
    /// The owner chose Don't Allow.
    case denied
    /// The sign-in failed, for the reason given, in words a person can read.
    case failed(String)
    /// The Marfa was still opening, so no sign-in started and the browser did not open.
    case busy
}

/// Opens a sign-in in the browser and waits for it to end.
///
/// The view makes it from the window's web authentication session.
public typealias SignInBrowser = @MainActor (SignInRequest) async -> SignInOutcome

/// What the setup window needs from the rest of the app, which the app gives it as closures, so this package depends
/// on no other feature package.
public struct SetupServices: Sendable {
    /// Reads a typed address and what answers there, before anything is saved.
    public var check: @Sendable (String) async -> AddressAnswer
    /// Opens the Marfa a request names, closing any other first, and signs in to it through the browser in `session`.
    public var signIn: @MainActor (SignInRequest, WebAuthenticationSession) async -> SignInOutcome
    /// Whether this app is in an Applications folder, which an install on this Mac needs.
    public var isInApplications: @MainActor () -> Bool
    /// Closes the Marfa open now, saving its text first: `nil` once it closed, or why it did not.
    public var closeMarfa: @MainActor () async -> String?
    /// Opens the Backups page of Your Marfa.
    public var openBackups: @MainActor () -> Void
    /// Whether the app's Quit command is quitting, so the window asks nothing as it closes: the quit's own alert asks
    /// about an install under way, and stops it once the quit goes ahead.
    public var isQuitting: @MainActor () -> Bool = { false }
    /// Brings a window of the open Marfa forward, opening one when none is, once setup is done.
    public var showMarfa: @MainActor () -> Void = {}

    public init(
        check: @escaping @Sendable (String) async -> AddressAnswer,
        signIn: @escaping @MainActor (SignInRequest, WebAuthenticationSession) async -> SignInOutcome,
        isInApplications: @escaping @MainActor () -> Bool,
        closeMarfa: @escaping @MainActor () async -> String?,
        openBackups: @escaping @MainActor () -> Void
    ) {
        self.check = check
        self.signIn = signIn
        self.isInApplications = isInApplications
        self.closeMarfa = closeMarfa
        self.openBackups = openBackups
    }
}
