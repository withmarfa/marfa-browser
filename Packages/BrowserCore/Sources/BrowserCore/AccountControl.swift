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

    /// Measures the copy's own store: how many items it holds and the bytes its store takes on this Mac.
    ///
    /// The files the copy fetched are not counted: ``measureFiles()`` answers for them.
    func measureCopy() async throws(AccountFailure) -> CopySize

    /// Removes the opened files the Marfa can send again, and answers how many bytes went.
    ///
    /// Attachments kept for offline use, files waiting to be sent and files part fetched all stay.
    func clearOpenedFiles() async throws(AccountFailure) -> Int64

    /// Starts downloading everything the copy holds from its Marfa again, unless a download runs.
    ///
    /// It goes on when the view that asked goes, and ``AccountState/download`` says how it stands. A sign-out, a quit
    /// and a new sign-in cancel it first.
    func downloadAgain()

    /// Cancels the download and waits for it to end.
    func cancelDownload() async

    /// Signs out as the app's own Sign Out does, asking first about changes the Marfa has not taken.
    func signOut() async

    /// Signs in again through `session`, so the owner can allow what this sign-in left out, and gives the open copy
    /// the new sign-in.
    ///
    /// The copy stays open and keeps every unsent change. Closing the browser changes nothing. Sign Out is refused
    /// while ``AccountState/isAllowingMore`` is true.
    func allowMore(using session: WebAuthenticationSession) async throws(AccountFailure)

    /// Writes an archive of everything the Marfa holds, the bin included, to `destination`.
    ///
    /// The archive arrives in a temporary file and moves to `destination` only once all of it has arrived and holds
    /// every file's contents. An archive that lacks some, or whose file list cannot be read, is kept beside
    /// `destination` instead, and the call throws words that say where it is. Cancelling the task stops it and leaves
    /// `destination` as it was.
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
    /// The changes the Marfa has not taken: those it has not answered yet and those it did not take, the same changes
    /// Sign Out asks about.
    public var unsent: Int
    /// The changes among ``unsent`` that are not sent until the person or the app acts: the Marfa refused or blocked
    /// them, or they are dead, or they are held behind one that is.
    public var stuck: Int
    /// Whether the copy is filling from its Marfa, so the sizes of its files are not known until the fill ends.
    public var isFilling: Bool
    /// How far the fill has come, or `nil` while none has started.
    public var fill: CatchUp?
    /// How the download the person asked for stands.
    public var download: DownloadAgain
    /// Whether Allow More is under way, so Sign Out is refused.
    public var isAllowingMore: Bool
    /// Whether a sign-out is under way, so Allow More does nothing.
    public var isSigningOut: Bool

    public init(
        host: String, username: String? = nil, version: String? = nil, reach: AccountReach,
        permissions: AccountPermissions? = nil, unsent: Int = 0, stuck: Int = 0, isFilling: Bool = false,
        fill: CatchUp? = nil, download: DownloadAgain = .idle, isAllowingMore: Bool = false, isSigningOut: Bool = false
    ) {
        self.host = host
        self.username = username
        self.version = version
        self.reach = reach
        self.permissions = permissions
        self.unsent = unsent
        self.stuck = stuck
        self.isFilling = isFilling
        self.fill = fill
        self.download = download
        self.isAllowingMore = isAllowingMore
        self.isSigningOut = isSigningOut
    }
}

/// How a download of everything the copy holds stands.
public enum DownloadAgain: Sendable, Hashable {
    case idle
    case running
    /// The copy has to be emptied and downloaded from the start, which it does by itself.
    case startsOver
    /// It stopped, for this reason.
    case failed(String)
}

/// Whether the Marfa can be reached now.
public enum AccountReach: Sendable, Hashable {
    /// The copy follows its Marfa.
    case reachable
    /// The copy is asking its Marfa, which has not answered yet.
    case connecting
    /// The Marfa cannot be reached.
    case unreachable
    /// The Marfa refused the sign-in or key, so nothing reaches it until the person signs in again.
    case signInRefused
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
    /// The permissions it does not hold, each as a person reads it, such as "managing backups".
    public var notAllowed: [String]
    /// Whether it lacks some of the access to items and settings that the app asks for.
    ///
    /// That access is not one of the permissions ``held`` and ``total`` count.
    public var lacksItemAccess: Bool
    public var holder: Holder

    public init(held: Int, total: Int, notAllowed: [String], lacksItemAccess: Bool = false, holder: Holder) {
        self.held = held
        self.total = total
        self.notAllowed = notAllowed
        self.lacksItemAccess = lacksItemAccess
        self.holder = holder
    }

    /// Whether it lacks something the app asks for: a permission or access to items and settings.
    public var isShort: Bool { !notAllowed.isEmpty || lacksItemAccess }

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

/// What the copy's store holds and takes on this Mac.
public struct CopySize: Sendable, Hashable {
    /// How many items the copy holds.
    public var items: Int
    /// The bytes of the store, without the files the copy fetched.
    public var bytes: Int64

    public init(items: Int, bytes: Int64) {
        self.items = items
        self.bytes = bytes
    }
}

/// Why an account action did not happen, in words for the person.
public struct AccountFailure: Error, Sendable, Hashable {
    public var reason: String

    public init(reason: String) {
        self.reason = reason
    }
}
