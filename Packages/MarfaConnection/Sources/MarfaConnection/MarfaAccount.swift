import AuthenticationServices
import BrowserCore
import Foundation
import Marfa
import MarfaAPI
import Observation
import SwiftUI

/// Answers the Account settings from the connection, the open copy and its Marfa.
///
/// Every value comes from the package: the address, the release and the download from the connection, the reach, the
/// fill and the unsent count from the copy's sync, the sizes from the copy's file cache, and the username and a key's
/// permissions from the Marfa. An export is the Marfa's own archive, which the package writes.
@MainActor
@Observable
public final class MarfaAccount: AccountControl {
    /// The calls that reach the Marfa itself, which a test replaces.
    public struct Calls: Sendable {
        /// The owner's username, or `nil` when the sign-in cannot read it.
        public var username: @Sendable (Server) async throws -> String?
        /// The wire names of the permissions the key in use holds.
        public var keyPermissions: @Sendable (Server) async throws -> [String]
        /// Writes everything the Marfa holds to the file, moving it into place once whole, and says where the archive is
        /// and whether it holds every file's contents.
        public var export: @Sendable (Server, URL) async throws -> (savedAt: URL, files: ArchiveFileCheck)
        /// The bytes the store file at the URL takes on disk.
        public var storeSize: @Sendable (URL) async throws -> Int64

        public init(
            username: @escaping @Sendable (Server) async throws -> String?,
            keyPermissions: @escaping @Sendable (Server) async throws -> [String],
            export: @escaping @Sendable (Server, URL) async throws -> (savedAt: URL, files: ArchiveFileCheck),
            storeSize: @escaping @Sendable (URL) async throws -> Int64 = { try await WorkingCopy.sizeOnDisk(of: $0) }
        ) {
            self.username = username
            self.keyPermissions = keyPermissions
            self.export = export
            self.storeSize = storeSize
        }

        public static let live = Calls(
            username: { try await $0.ownerProfile().username },
            keyPermissions: { try await $0.currentKey().permissions.map(\.rawValue) },
            export: { server, destination in
                let made = try await server.exportArchive(to: destination, filter: ArchiveFilter(state: .any))
                return (made.savedAt, made.files)
            })
    }

    /// What the Marfa said about the sign-in at one address.
    private struct Asked {
        let address: URL
        var username: String?
        var keyHolds: Set<String>?
    }

    private let connection: @MainActor () -> Connection?
    private let sync: @MainActor () -> SyncStatus?
    private let signingOut: @MainActor () async -> Void
    private let unsavedText: UnsavedText
    private let calls: Calls
    private var asked: Asked?

    /// - Parameters:
    ///   - connection: The connection the app shows now, if any.
    ///   - sync: The sync status of the open copy, if any.
    ///   - signOut: The app's own sign-out, which asks about unsent changes first.
    ///   - unsavedText: Every text field that writes Marfa data, which saves before the copy takes a new sign-in.
    public init(
        connection: @escaping @MainActor () -> Connection?, sync: @escaping @MainActor () -> SyncStatus?,
        signOut: @escaping @MainActor () async -> Void, unsavedText: UnsavedText, calls: Calls = .live
    ) {
        self.connection = connection
        self.sync = sync
        signingOut = signOut
        self.unsavedText = unsavedText
        self.calls = calls
    }

    public var account: AccountState? {
        guard let connection = connection(), let opened = connection.opened else { return nil }
        let address = opened.instance.address
        let known = asked?.address == address ? asked : nil
        let sync = sync()
        let counts = sync?.counts ?? .none
        let isDownloading = connection.download == .running || sync?.fill != nil
        return AccountState(
            host: address.host() ?? address.absoluteString, username: known?.username, version: connection.version,
            reach: sync.map { Self.reach($0.connection, isDownloading: isDownloading) } ?? .connecting,
            permissions: permissions(of: connection, keyHolds: known?.keyHolds),
            unsent: counts.unsent + counts.stuck, stuck: counts.stuck,
            isFilling: sync.map { Self.isFilling($0.connection, fill: $0.fill) } ?? false,
            fill: sync?.fill.map(CatchUp.init), download: connection.download,
            isAllowingMore: connection.isAllowingMore, isSigningOut: connection.isSigningOut)
    }

    public func refresh() async {
        guard let connection = connection(), let address = connection.opened?.instance.address,
            let server = connection.server, account?.reach == .reachable
        else { return }
        if asked?.address != address { asked = Asked(address: address) }
        if let username = try? await calls.username(server), asked?.address == address {
            asked?.username = username
        }
        guard connection.usesKey else { return }
        if let held = try? await calls.keyPermissions(server), asked?.address == address {
            asked?.keyHolds = Set(held)
        }
    }

    public func measureFiles() async throws(AccountFailure) -> FileSizes {
        guard let copy = connection()?.opened?.copy else { return .unmeasured }
        let cache: FileCache
        do {
            cache = try await copy.blobs.cache()
        } catch {
            throw AccountFailure(reason: Connection.reason(for: error))
        }
        if cache.held == nil, let reason = cache.heldUnreadable { throw AccountFailure(reason: reason) }
        return Self.sizes(of: cache)
    }

    public func measureCopy() async throws(AccountFailure) -> CopySize {
        guard let connection = connection(), let copy = connection.opened?.copy, let store = connection.openedStore
        else {
            throw AccountFailure(reason: Words.accountNoMarfa.string)
        }
        do {
            let items = try await copy.status().items
            return CopySize(items: Int(clamping: items), bytes: try await calls.storeSize(store))
        } catch {
            throw AccountFailure(reason: Connection.reason(for: error))
        }
    }

    public func clearOpenedFiles() async throws(AccountFailure) -> Int64 {
        guard let copy = connection()?.opened?.copy else { return 0 }
        do {
            return Int64(clamping: try await copy.blobs.removeFetchedFiles())
        } catch {
            throw AccountFailure(reason: Connection.reason(for: error))
        }
    }

    public func downloadAgain() {
        connection()?.downloadAgain(registering: unsavedText)
    }

    public func cancelDownload() async {
        await connection()?.cancelDownload()
    }

    public func signOut() async {
        await signingOut()
    }

    public func allowMore(using session: WebAuthenticationSession) async throws(AccountFailure) {
        guard let connection = connection() else { return }
        do {
            try await connection.allowMore(using: session, flushing: unsavedText)
        } catch {
            throw AccountFailure(reason: Connection.reason(for: error))
        }
    }

    public func exportEverything(to destination: URL) async throws(AccountFailure) {
        guard let server = connection()?.server else {
            throw AccountFailure(reason: Words.accountNoMarfa.string)
        }
        let made: (savedAt: URL, files: ArchiveFileCheck)
        do {
            made = try await calls.export(server, destination)
        } catch {
            throw AccountFailure(reason: Connection.reason(for: error))
        }
        // The package leaves `destination` as it was for an archive that is not whole, so this is not an export.
        switch made.files {
        case .complete, .noFileList: return
        case .lacking(let missing):
            throw AccountFailure(
                reason: Words.exportKeptApart(missing: missing.count, wanted: destination, keptAt: made.savedAt))
        case .unreadable:
            throw AccountFailure(reason: Words.exportKeptApart(missing: nil, wanted: destination, keptAt: made.savedAt))
        }
    }

    /// Where the Your Marfa pages read the Marfa's answer from the copy's connection, which the Overview and the account
    /// both show.
    ///
    /// The owner pages call the server directly and report their own failures, so a copy with no server to follow
    /// (`.local`, which includes a reader) is connected too. A copy that needs hydrating before the first fill has
    /// finished is still opening; one that needs it after a fill failed for a reason other than the connection (such as
    /// an expired copy) has reached its Marfa, so the Marfa answers.
    public static func ownerConnection(_ connection: CopyConnection, lastCaughtUp: Date?) -> OwnerConnection {
        switch connection {
        case .following, .local: .connected
        case .connecting, .needsHydration(nil): .opening
        case .needsHydration: .connected
        case .keyRefused: .signedOut
        case .offline, .stopped: .notAnswering(lastAnswered: lastCaughtUp)
        case .closed: .notConnected
        }
    }

    /// How the copy's connection stands for the account.
    ///
    /// Read from ``ownerConnection(_:lastCaughtUp:)``, so the account and the pages agree. A copy that downloads connects
    /// again to do it, and its Marfa stays reachable.
    static func reach(_ connection: CopyConnection, isDownloading: Bool = false) -> AccountReach {
        if isDownloading, connection == .connecting { return .reachable }
        return switch ownerConnection(connection, lastCaughtUp: nil) {
        case .connected: .reachable
        case .opening: .connecting
        case .signedOut: .signInRefused
        case .notAnswering, .notConnected: .unreachable
        }
    }

    /// Whether the copy is filling from its Marfa, or waits to: until a fill ends the cache does not measure its
    /// attachments.
    static func isFilling(_ connection: CopyConnection, fill: FillProgress?) -> Bool {
        if fill != nil { return true }
        if case .needsHydration = connection { return true }
        return false
    }

    /// The attachments in `cache`, and the opened files that ``clearOpenedFiles()`` would remove now.
    static func sizes(of cache: FileCache) -> FileSizes {
        FileSizes(
            attachments: cache.attachments.map { Int64(clamping: $0.heldBytes) },
            opened: cache.removable.map { Int64(clamping: $0) })
    }

    private func permissions(of connection: Connection, keyHolds: Set<String>?) -> AccountPermissions? {
        let total = OwnerAccess.permissions.count
        if connection.usesKey {
            guard let keyHolds else { return nil }
            let missing = OwnerAccess.permissions.filter { !keyHolds.contains($0.rawValue) }
            return AccountPermissions(
                held: total - missing.count, total: total, notAllowed: missing.map(OwnerPermissions.name(of:)),
                holder: .key)
        }
        let permissions = connection.permissions
        guard permissions.held != nil else { return nil }
        return AccountPermissions(
            held: total - permissions.missing.count, total: total,
            notAllowed: permissions.missing.map(OwnerPermissions.name(of:)),
            lacksItemAccess: !permissions.missingScopes.isEmpty, holder: .signIn)
    }
}
