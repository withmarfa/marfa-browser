import AppKit
import AppleBridgeControl
import BrowserCore
import Foundation

/// How the bridge's service stands.
enum BridgeServiceState: Sendable, Equatable, Codable {
    case off
    /// Set to run, whether or not it runs now.
    case on
    case turnedOffInLoginItems
    /// Another program runs as the bridge.
    case anotherProgram
}

/// What the bridge last wrote of itself.
struct BridgeReading: Sendable, Equatable {
    var server: BridgeStatus.Server
    /// The port in its settings, whatever the server's state.
    var port: Int
    var permissions: [BridgePermission: PermissionState]
    var musicSignedIn: Bool?
    /// Whether its process runs and wrote lately, and hasn't started again and again.
    var isRunning: Bool
}

/// Why the bridge didn't do what was asked.
enum BridgeFailure: Error, Sendable, Equatable {
    case anotherProgram
    case turnedOffInLoginItems
    /// WithMarfa's team didn't sign the copy on this Mac.
    case notSigned
    /// The copy on this Mac is incomplete, or was changed after it was signed.
    case damaged
    case notRunning
    case timedOut
    /// Its process is still ending.
    case stillStopping
    /// A new version didn't start, so the one before it is back.
    case putBack
    /// There is no connector host on this Mac to install it.
    case noHost
    /// Other work on the connector host is under way.
    case hostBusy
    /// The connector host is too old to install it and didn't update, for the reason given.
    case hostNotUpdated(String)
    /// It isn't on this Mac, and there is no connection to download it.
    case noConnection
    case needsNewerMacOS
    /// A Debug build was given a bridge that ignores its test home.
    case wouldServeOwnFolder
    /// The connector host refused the release or the copy on this Mac, for the reason given.
    case refused(String)
    /// The connector host didn't install it, for the reason given.
    case notInstalled(String)
    /// The person or the app stopped the wait.
    case cancelled
    /// Anything else, in the words of the package or the system.
    case other(String)

    /// The failure for an error of the package's files, or one the system words.
    init(_ error: any Error) {
        self = .other((error as? BridgeFileError)?.description ?? ErrorWords.reason(for: error))
    }
}

/// What looks after the Apple bridge on this Mac: ``LocalBridge``, or a stand-in in a test.
///
/// It holds the plugins' keys, and gives one out only to `approve`'s `store`.
protocol BridgeManaging: Sendable {
    /// The bridge's name, as System Settings lists it.
    var displayName: String { get }
    func service() async -> BridgeServiceState
    /// The build of the bridge on this Mac, empty when it names none, or `nil` when there is no bridge.
    func installedBuild() -> String?
    /// Whether this Mac has a connector host, which installs the bridge.
    @MainActor var hasHost: Bool { get }
    /// Has the connector host install the bridge, and doesn't turn it on.
    func install() async throws(BridgeFailure)
    /// What the bridge last wrote, or `nil` when there is nothing it can read.
    func status() -> BridgeReading?
    /// The port in the bridge's settings, or the default one when they name none it can read.
    func savedPort() -> Int
    /// Turns on the bridge that is on this Mac.
    func turnOn() async throws(BridgeFailure)
    func restart() async throws(BridgeFailure)
    func turnOff() async throws(BridgeFailure)
    /// Turns the bridge off and removes it; answers whether macOS was asked to forget its permissions.
    func uninstall() async throws(BridgeFailure) -> Bool
    func setPort(_ port: Int) async throws(BridgeFailure)
    /// Asks the running bridge, and answers why it couldn't do it, or `nil`.
    func ask(_ ask: BridgeRequests.Ask, waitingUpTo limit: Duration) async throws(BridgeFailure) -> String?
    /// When each plugin was approved.
    func approvals() throws(BridgeFailure) -> [BridgePlugin: Date]
    /// Makes a new key for `plugin` and puts it in force once `store` returns; a `store` that throws changes nothing.
    func approve(_ plugin: BridgePlugin, storingKeyWith store: @escaping @Sendable (String) async throws -> Void)
        async throws
    func revoke(_ plugin: BridgePlugin) throws(BridgeFailure)
    /// What the bridge on `port` answers `plugin` now, or `nil` when it doesn't answer it.
    func answer(_ plugin: BridgePlugin, port: Int) async -> ThisMacBridgeAnswer?
    /// Has the bridge take Music's library at its size now.
    func acceptLibrarySize() throws(BridgeFailure)
    func revealInstalledCopy()
    /// Stops what the app started for this run alone, as it quits.
    @MainActor func appEnded()
}

/// The Apple bridge on this Mac, served from a home.
///
/// A Release build looks after the person's own bridge: the copy the connector host installs, run as a service that
/// outlives the app. A Debug build never touches it: it runs a bridge that a developer built as its own child, in a test
/// home, until it quits.
struct LocalBridge: BridgeManaging {
    let home: BridgeHome
    let runner: Runner

    enum Runner: Sendable {
        /// The person's own bridge, which the connector host in `programs` installs.
        case service(BridgeService, programs: LocalPrograms)
        case child(ChildBridge, program: URL)
    }

    var displayName: String {
        switch runner {
        case .service(let service, _): service.installedCopy?.displayName ?? "Marfa Apple Bridge"
        case .child(_, let program): program.lastPathComponent
        }
    }

    func service() async -> BridgeServiceState {
        switch runner {
        case .child(let child, _): return await child.isRunning ? .on : .off
        case .service(let service, _):
            switch await service.state() {
            // A job whose program is gone runs nothing, and turning the bridge on replaces it.
            case .off, .carriedByAnother(nil): return .off
            case .on, .newerInstalled: return .on
            case .turnedOffInLoginItems: return .turnedOffInLoginItems
            case .carriedByAnother: return .anotherProgram
            }
        }
    }

    func installedBuild() -> String? {
        switch runner {
        case .child: ""
        case .service(let service, _): service.installedCopy.map { $0.build ?? "" }
        }
    }

    @MainActor var hasHost: Bool {
        guard case .service(_, let programs) = runner, case .installed = programs.connectorHost else { return false }
        return true
    }

    func install() async throws(BridgeFailure) {
        if case .service(_, let programs) = runner { try await programs.installBridge() }
    }

    func status() -> BridgeReading? {
        guard let status = BridgeStatus.read(home: home) else { return nil }
        return BridgeReading(
            server: status.server, port: status.port, permissions: status.permissions,
            musicSignedIn: status.musicSignedIn, isRunning: status.isCurrent() && !status.keepsStopping())
    }

    func savedPort() -> Int { (try? BridgeSettings.load(from: home).port) ?? BridgeProtocol.defaultPort }

    func turnOn() async throws(BridgeFailure) {
        switch runner {
        case .child(let child, let program): try await child.start(program, home: home)
        case .service(let service, _):
            guard let copy = service.installedCopy else { throw .damaged }
            try await Self.failing { () throws(BridgeServiceError) in _ = try await service.turnOn(copy) }
        }
    }

    func restart() async throws(BridgeFailure) {
        switch runner {
        case .child(let child, let program):
            await child.stop()
            try await child.start(program, home: home)
        case .service(let service, _):
            guard let copy = service.installedCopy else { throw .damaged }
            try await Self.failing { () throws(BridgeServiceError) in _ = try await service.restart(copy) }
        }
    }

    func turnOff() async throws(BridgeFailure) {
        switch runner {
        case .child(let child, _): await child.stop()
        case .service(let service, _):
            try await Self.failing { () throws(BridgeServiceError) in try await service.turnOff() }
        }
    }

    func uninstall() async throws(BridgeFailure) -> Bool {
        switch runner {
        case .child(let child, _):
            await child.stop()
            return false
        case .service(let service, _):
            var forgot = false
            try await Self.failing { () throws(BridgeServiceError) in forgot = try await service.uninstall() }
            return forgot
        }
    }

    func setPort(_ port: Int) async throws(BridgeFailure) {
        switch runner {
        case .child(let child, _):
            do {
                try BridgeSettings(port: port).save(to: home)
            } catch {
                throw BridgeFailure(error)
            }
            if await child.isRunning { try await restart() }
        case .service(let service, _):
            try await Self.failing { () throws(BridgeServiceError) in _ = try await service.setPort(port) }
        }
    }

    func ask(_ ask: BridgeRequests.Ask, waitingUpTo limit: Duration) async throws(BridgeFailure) -> String? {
        do {
            return try await BridgeRequests(home: home).ask(ask, waitingUpTo: limit).message
        } catch {
            switch error {
            case .notRunning: throw .notRunning
            case .timedOut: throw .timedOut
            case .cancelled: throw .cancelled
            case .file(let file): throw .other(file.description)
            }
        }
    }

    func approvals() throws(BridgeFailure) -> [BridgePlugin: Date] {
        do {
            return try Approvals(home: home).load().mapValues(\.approvedAt)
        } catch {
            throw BridgeFailure(error)
        }
    }

    func approve(_ plugin: BridgePlugin, storingKeyWith store: @escaping @Sendable (String) async throws -> Void)
        async throws
    {
        try await Approvals(home: home).approve(plugin) { key in try await store(key.text) }
    }

    func revoke(_ plugin: BridgePlugin) throws(BridgeFailure) {
        do {
            try Approvals(home: home).revoke(plugin)
        } catch {
            throw BridgeFailure(error)
        }
    }

    func answer(_ plugin: BridgePlugin, port: Int) async -> ThisMacBridgeAnswer? {
        guard let approval = try? Approvals(home: home).load()[plugin],
            let reply = try? await BridgeClient(port: port, timeout: .seconds(5)).get(
                "/v1/status", plugin: plugin, key: approval.key),
            reply.status == 200, let status = try? JSONDecoder().decode(AppStatus.self, from: reply.body)
        else { return nil }
        return Self.answer(status)
    }

    func acceptLibrarySize() throws(BridgeFailure) {
        do {
            try MusicBaseline.forget(in: home)
        } catch {
            throw BridgeFailure(error)
        }
    }

    func revealInstalledCopy() {
        let copy: URL? =
            switch runner {
            case .service: home.installedProgram
            case .child(_, let program): program
            }
        if let copy { NSWorkspace.shared.activateFileViewerSelecting([copy]) }
    }

    @MainActor func appEnded() {
        if case .child(let child, _) = runner { child.stop() }
    }

    /// The answer as the plugin's page shows it.
    static func answer(_ status: AppStatus) -> ThisMacBridgeAnswer {
        if status.available { return .available(changesWait: status.capabilities.values.contains(false)) }
        let why: ThisMacBridgeUnavailable =
            switch status.reason {
            case .fullDiskAccess: .fullDiskAccess
            case .storeMissing: .noData
            case .noAccount: .noAccount
            case .storeShape: .unknownShape
            case .notSupported: .notSupported
            case .remindersAccess: .appAccess
            case .shortcutMissing: .shortcut
            case .notesAutomation, .musicAutomation: .appControl
            case .musicSignedOut: .signedOut
            case .musicLibraryShrank: .libraryShrank
            case .storeBusy, .writeFailed, .writeBusy, .notesStarting, .noteSettling, .musicStarting, .musicBusy,
                .musicWriting:
                .busy
            case .sharingUnknown, nil: .other
            }
        return .unavailable(why, message: status.message ?? "")
    }

    private static func failing(_ work: () async throws(BridgeServiceError) -> Void) async throws(BridgeFailure) {
        do {
            try await work()
        } catch {
            switch error {
            case .carriedByAnother: throw .anotherProgram
            case .turnedOffInLoginItems: throw .turnedOffInLoginItems
            case .signedWithoutTeam, .notSignedByTeam: throw .notSigned
            case .notOn: throw .notRunning
            case .notAnApp, .signature: throw .damaged
            case .didNotReport: throw .timedOut
            case .didNotStop: throw .stillStopping
            case .putBack: throw .putBack
            case .launchd(let detail): throw .other(detail)
            case .file(let file): throw .other(file.description)
            }
        }
    }
}

/// A Debug build's bridge: one that a developer built, run as the app's own child in a test home, and stopped by its PID.
///
/// It serves on a free port it saves in the test home before it first starts, never the port the person's own
/// bridge serves on.
@MainActor final class ChildBridge {
    private var process: Process?

    var isRunning: Bool { process?.isRunning == true }

    func start(_ program: URL, home: BridgeHome) throws(BridgeFailure) {
        guard !isRunning else { return }
        guard !Self.ignoresTestHome(program) else { throw .wouldServeOwnFolder }
        let child = Process()
        child.executableURL = program
        child.arguments = ["serve"]
        child.environment = ProcessInfo.processInfo.environment.merging(
            [BridgeHome.environmentVariable: home.folder.path(percentEncoded: false)]
        ) { _, home in home }
        do {
            try FileManager.default.createDirectory(
                at: home.folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try Self.savePortIfNone(in: home)
            try child.run()
        } catch {
            throw BridgeFailure(error)
        }
        process = child
    }

    /// Asks the child to stop, and kills it when it hasn't stopped within `limit`, so a quit never waits on it.
    func stop(waitingUpTo limit: Duration = .seconds(2)) {
        guard let child = process else { return }
        process = nil
        guard child.isRunning else { return }
        child.terminate()
        guard !Self.wait(for: child, upTo: limit) else { return }
        kill(child.processIdentifier, SIGKILL)
        _ = Self.wait(for: child, upTo: limit)
    }

    /// Runs the current run loop until `child` ends or `limit` passes; answers whether it ended.
    private static func wait(for child: Process, upTo limit: Duration) -> Bool {
        let deadline = ContinuousClock.now + limit
        while child.isRunning, ContinuousClock.now < deadline {
            if !RunLoop.current.run(mode: .default, before: .now.addingTimeInterval(0.01)) {
                Thread.sleep(forTimeInterval: 0.01)
            }
        }
        return !child.isRunning
    }

    /// Whether `program` is a release build of the bridge, which serves the person's own folder whatever home it is
    /// given: every released or installed one is in an app, and `swift build -c release` puts one in `.build`.
    private nonisolated static func ignoresTestHome(_ program: URL) -> Bool {
        let folders = program.resolvingSymlinksInPath().pathComponents.dropLast().map { $0.lowercased() }
        return folders.contains { $0.hasSuffix(".app") }
            || folders.drop { $0 != ".build" }.contains("release")
    }

    /// Saves a free port in the settings of `home` when it has none.
    nonisolated static func savePortIfNone(in home: BridgeHome) throws {
        guard !FileManager.default.fileExists(atPath: home.settingsFile.path(percentEncoded: false)) else { return }
        try BridgeSettings(port: freePort()).save(to: home)
    }

    /// A port no program on this Mac serves on now, which the system picks.
    private nonisolated static func freePort() throws -> Int {
        let socket = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        guard socket >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        defer { close(socket) }
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        address.sin_port = 0
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let found = withUnsafeMutablePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { address in
                bind(socket, address, length) == 0 && getsockname(socket, address, &length) == 0
            }
        }
        guard found else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        return Int(UInt16(bigEndian: address.sin_port))
    }
}
