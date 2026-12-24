import Foundation
import Marfa
import MarfaAPI
import MarfaInstall

/// What installs and looks after the connector host on this Mac: `LocalConnectorHost`, or a stand-in in a test.
protocol ConnectorHostInstalling: Sendable {
    func checkRelease(progress: @escaping @Sendable (LocalConnectorHost.Progress) -> Void) async throws(InstallFailure)
        -> ConnectorHostRelease
    func install(
        _ release: ConnectorHostRelease, link: URL, arguments: [String],
        progress: @escaping @Sendable (LocalConnectorHost.Progress) -> Void
    ) async throws(InstallFailure)
    func status() async throws(InstallFailure) -> ConnectorHostStatus?
    func checkForUpdate() async throws(InstallFailure) -> ConnectorHostUpdate
    func update() async throws(InstallFailure)
    func setDailyUpdates(_ on: Bool) async throws(InstallFailure)
    func remove() async throws(InstallFailure)
}

extension LocalConnectorHost: ConnectorHostInstalling {}

/// Why the open Marfa refused or failed a call, in words a person can read.
public struct ControlFailure: Error, Sendable, Hashable {
    public let reason: String
    /// Whether the Marfa holds no such thing, such as a host already deleted or a plugin not installed.
    let isNotFound: Bool

    init(reason: String, isNotFound: Bool = false) {
        self.reason = reason
        self.isNotFound = isNotFound
    }
}

/// A connector host the open Marfa made, and its one-time link.
public struct NewConnectorHost: Sendable, Hashable {
    public let id: String
    public let link: URL
}

/// The release a Marfa runs, the newest it found, and how far an update to it has come.
public struct ServerUpdate: Sendable, Hashable {
    /// How the last update ended.
    public enum Outcome: Sendable, Hashable {
        case succeeded
        case failed
        case rolledBack
    }

    /// The last update that finished.
    public struct Finished: Sendable, Hashable {
        let outcome: Outcome
        /// The release the update moved to, or tried to.
        let release: String
        // periphery:ignore - Equality compares it, which tells a new update from the one before.
        let finishedAt: Date
        public let reason: String?

        init(outcome: Outcome, release: String, finishedAt: Date, reason: String? = nil) {
            self.outcome = outcome
            self.release = release
            self.finishedAt = finishedAt
            self.reason = reason
        }
    }

    /// The release the server runs.
    let release: String
    /// The newest release found, or `nil` where none was.
    let newest: String?
    /// Whether ``newest`` is newer than ``release``.
    let isAvailable: Bool
    /// Whether the server moves to a newer release itself, as one installed as a service does.
    let updatesItself: Bool
    /// Whether an update is under way.
    let isMoving: Bool
    /// The release an update under way moves to.
    let movingTo: String?
    public let last: Finished?

    init(
        release: String, newest: String?, isAvailable: Bool, updatesItself: Bool, isMoving: Bool = false,
        movingTo: String? = nil, last: Finished? = nil
    ) {
        self.release = release
        self.newest = newest
        self.isAvailable = isAvailable
        self.updatesItself = updatesItself
        self.isMoving = isMoving
        self.movingTo = movingTo
        self.last = last
    }
}

/// What This Mac asks of the Marfa open in the window: making and deleting its connector host, the server's own
/// updates, and the Apple bridge's settings of a plugin.
public protocol MarfaControl: Sendable {
    /// The address the Marfa signs in at.
    var address: URL { get }
    func createConnectorHost(named name: String) async throws(ControlFailure) -> NewConnectorHost
    func deleteConnectorHost(id: String) async throws(ControlFailure)
    func updateStatus() async throws(ControlFailure) -> ServerUpdate
    func startUpdate() async throws(ControlFailure) -> ServerUpdate
    /// Changes settings of `plugin`'s connector in one call; ``ControlFailure/isNotFound`` when the Marfa doesn't hold
    /// the plugin's connector.
    func changeConnectorSettings(_ changes: [String: ConnectorSettingChange], ofPlugin plugin: String)
        async throws(ControlFailure)
    /// The ID of the connector host `plugin`'s connector runs on, or `nil`; ``ControlFailure/isNotFound`` when the
    /// Marfa doesn't hold the plugin.
    func connectorHost(ofPlugin plugin: String) async throws(ControlFailure) -> String?
}

/// The open Marfa, reached through its server with the owner's sign-in.
public struct ServerControl: MarfaControl {
    public let address: URL
    private let server: Server

    public init(server: Server, address: URL) {
        self.server = server
        self.address = address
    }

    public func createConnectorHost(named name: String) async throws(ControlFailure) -> NewConnectorHost {
        let made: ConnectorHostLink
        do {
            made = try await server.createConnectorHost(named: name)
        } catch {
            throw Self.failure(error)
        }
        guard let link = URL(string: made.link) else {
            throw ControlFailure(reason: "The Marfa answered with a link this app cannot read.")
        }
        return NewConnectorHost(id: made.host.id, link: link)
    }

    public func deleteConnectorHost(id: String) async throws(ControlFailure) {
        do {
            try await server.deleteConnectorHost(id: id)
        } catch {
            throw Self.failure(error)
        }
    }

    public func updateStatus() async throws(ControlFailure) -> ServerUpdate {
        do {
            return ServerUpdate(try await server.updateStatus())
        } catch {
            throw Self.failure(error)
        }
    }

    public func startUpdate() async throws(ControlFailure) -> ServerUpdate {
        do {
            return ServerUpdate(try await server.startUpdate())
        } catch {
            throw Self.failure(error)
        }
    }

    public func changeConnectorSettings(_ changes: [String: ConnectorSettingChange], ofPlugin plugin: String)
        async throws(ControlFailure)
    {
        do {
            _ = try await server.changeConnectorSettings(changes, ofPlugin: plugin)
        } catch {
            throw Self.failure(error)
        }
    }

    public func connectorHost(ofPlugin plugin: String) async throws(ControlFailure) -> String? {
        do {
            return try await server.plugin(named: plugin).connectorHost
        } catch {
            throw Self.failure(error)
        }
    }

    private static func failure(_ error: MarfaError) -> ControlFailure {
        let isNotFound =
            switch error.connectorRefusal {
            case .connectorHostNotFound, .pluginNotFound, .pluginConnectorNotFound, .connectorNotFound: true
            default: false
            }
        return ControlFailure(reason: error.message, isNotFound: isNotFound)
    }
}

extension ServerUpdate {
    init(_ status: UpdateStatus) {
        let last = status.last.flatMap { finished -> Finished? in
            let outcome: Outcome? =
                switch finished.outcome {
                case .succeeded: .succeeded
                case .failed: .failed
                case .rolledBack: .rolledBack
                case .other: nil
                }
            return outcome.map {
                Finished(
                    outcome: $0, release: finished.release, finishedAt: finished.finishedAt, reason: finished.reason)
            }
        }
        self.init(
            release: status.release, newest: status.latest?.release, isAvailable: status.isAvailable,
            updatesItself: status.method == .server, isMoving: status.progress.state != .idle,
            movingTo: status.progress.release, last: last)
    }
}

/// Whether two addresses name the same Marfa: the same scheme, host and port, with every name for this Mac's loopback
/// taken as one.
enum SameMarfa {
    private static let loopback: Set = ["localhost", "127.0.0.1", "::1", "[::1]"]

    static func matches(_ text: String?, _ address: URL?) -> Bool {
        guard let text, let address, let other = URL(string: text) else { return false }
        return key(other) == key(address)
    }

    /// Whether the Marfa open at `address` is the one `status` reads: at the address it signs in at, or at this Mac's
    /// loopback on its port, which reaches it however others reach it.
    static func isThisMacs(_ status: ServerStatus, open address: URL) -> Bool {
        matches(status.address, address) || (isLoopback(address) && port(of: address) == status.port)
    }

    /// Whether `address` is on this Mac's loopback.
    static func isLoopback(_ address: URL) -> Bool {
        address.host(percentEncoded: false).map { loopback.contains($0.lowercased()) } ?? false
    }

    private static func port(of url: URL) -> Int {
        url.port ?? (url.scheme?.lowercased() == "https" ? 443 : 80)
    }

    private static func key(_ url: URL) -> String? {
        guard let scheme = url.scheme?.lowercased(), var host = url.host(percentEncoded: false)?.lowercased() else {
            return nil
        }
        if loopback.contains(host) { host = "localhost" }
        return "\(scheme)://\(host):\(port(of: url))"
    }
}
