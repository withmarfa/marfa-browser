import AuthenticationServices
import Foundation
import Observation
import SwiftUI

/// What the Account settings show of the Marfa the app is signed in to, and what they ask of it.
///
/// The settings package reads and acts through it, and the data layer answers it from the connection, the copy and the
/// Marfa. Neither package may depend on the other, so the protocol lives here, where both can reach it.
///
/// An implementation is `Observable`, so a view that reads ``account`` draws again when the connection, the sign-in or
/// the count of unsent changes moves.
@MainActor
public protocol AccountControl: AnyObject, Observable {
    /// The Marfa signed in to, or `nil` while none is open.
    var account: AccountState? { get }

    /// Asks the Marfa what only it can say: the owner's username, and for a key, what the key holds.
    ///
    /// It asks only while the Marfa can be reached. What the Marfa does not answer stays as it was.
    func refresh() async

    /// Measures the files the copy keeps on this Mac.
    func measureFiles() async throws(AccountFailure) -> FileSizes

    /// Removes the opened files the Marfa can send again, and answers how many bytes went.
    ///
    /// Attachments kept for offline use, files waiting to be sent and files part fetched all stay.
    func clearOpenedFiles() async throws(AccountFailure) -> Int64

    /// Signs out as the app's own Sign Out does, asking first about changes the Marfa has not taken.
    func signOut() async

    /// Signs in again through `session`, so the owner can allow what this sign-in left out, and gives the open copy
    /// the new sign-in.
    ///
    /// The copy stays open and keeps every unsent change. Closing the browser changes nothing.
    func allowMore(using session: WebAuthenticationSession) async throws(AccountFailure)

    /// Writes an archive of everything the Marfa holds, the bin included, to `destination`.
    ///
    /// The archive arrives in a temporary file and moves to `destination` only once all of it has arrived. Cancelling
    /// the task stops it and leaves `destination` as it was.
    func exportEverything(to destination: URL) async throws(AccountFailure)
}

/// How the account stands now.
public struct AccountState: Sendable, Hashable {
    /// The host of the address signed in to, such as `mira.marfa.so`.
    public var host: String
    /// The owner's username, or `nil` until the Marfa has said it.
    public var username: String?
    /// The release the Marfa runs, or `nil` until it has said.
    public var version: String?
    public var reach: AccountReach
    /// What the sign-in holds, or `nil` when that is not known.
    public var permissions: AccountPermissions?
    /// The changes the Marfa has not answered yet.
    public var unsent: Int

    public init(
        host: String, username: String? = nil, version: String? = nil, reach: AccountReach,
        permissions: AccountPermissions? = nil, unsent: Int = 0
    ) {
        self.host = host
        self.username = username
        self.version = version
        self.reach = reach
        self.permissions = permissions
        self.unsent = unsent
    }
}

/// Whether the Marfa can be reached now.
public enum AccountReach: Sendable, Hashable {
    /// The copy follows its Marfa.
    case reachable
    /// The copy is asking its Marfa, or filling from it.
    case connecting
    /// The Marfa cannot be reached, or refused the sign-in.
    case unreachable
}

/// Which of the owner's permissions the sign-in or key holds.
public struct AccountPermissions: Sendable, Hashable {
    /// What the Marfa was reached with.
    public enum Holder: Sendable, Hashable {
        case signIn
        case key
    }

    /// How many of the owner's permissions it holds.
    public var held: Int
    /// How many permissions an owner can hold.
    public var total: Int
    /// What it does not allow, each as a person reads it, such as "managing backups".
    public var notAllowed: [String]
    public var holder: Holder

    public init(held: Int, total: Int, notAllowed: [String], holder: Holder) {
        self.held = held
        self.total = total
        self.notAllowed = notAllowed
        self.holder = holder
    }

    /// Whether it lacks something the app asks for.
    public var isShort: Bool { !notAllowed.isEmpty }

    /// Whether signing in again could allow more: only a sign-in can, never a key.
    public var canAllowMore: Bool { holder == .signIn && isShort }
}

/// The bytes of the files the copy keeps on this Mac.
public struct FileSizes: Sendable, Hashable {
    /// Files attached to items, kept so they open offline, or `nil` until the copy has measured them.
    public var attachments: Int64?
    /// Files fetched when they were opened, or `nil` until the copy has measured them.
    public var opened: Int64?

    public init(attachments: Int64?, opened: Int64?) {
        self.attachments = attachments
        self.opened = opened
    }

    /// Nothing measured yet.
    public static let unmeasured = FileSizes(attachments: nil, opened: nil)
}

/// Why an account action did not happen, in words for the person.
public struct AccountFailure: Error, Sendable, Hashable {
    public var reason: String

    public init(reason: String) {
        self.reason = reason
    }
}
