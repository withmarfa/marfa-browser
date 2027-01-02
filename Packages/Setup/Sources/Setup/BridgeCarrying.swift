import AppKit
import AppleBridgeControl
import BrowserCore
import Foundation

/// How the bridge's service stands.
enum BridgeServiceState: Sendable, Equatable, Codable {
    case off
    /// Set to run, whether or not it runs now, including a newer build the app leaves alone.
    case on
    case turnedOffInLoginItems
    case carriedByAnother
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
    case carriedByAnother
    case turnedOffInLoginItems
    case signedWithoutTeam
    /// The helper this build carries isn't one the service can install.
    case notAnApp
    case notRunning
    case timedOut
    /// The person or the app stopped the wait.
    case cancelled
    /// Anything else, in the words of the package or the system.
    case other(String)

    /// The failure for an error of the package's files, or one the system words.
    init(_ error: any Error) {
        self = .other((error as? BridgeFileError)?.description ?? ErrorWords.reason(for: error))
    }
}

/// The Apple bridge this build carries: ``CarriedBridge``, or a stand-in in a test.
///
/// It holds the plugins' keys, and gives one out only to `approve`'s `store`.
protocol BridgeCarrying: Sendable {
    /// The bridge's name, as System Settings lists it.
    var displayName: String { get }
    func service() async -> BridgeServiceState
    /// The build of the bridge's copy on this Mac, or `nil` when it has none.
    func installedBuild() -> String?
    /// What the bridge last wrote, or `nil` when there is nothing it can read.
    func status() -> BridgeReading?
    func turnOn(replacingAnother: Bool) async throws(BridgeFailure)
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

/// The bridge in this app's `Contents/Helpers`, served from a home.
///
/// A Release build runs the person's own bridge as a service, which outlives the app. A Debug build never touches it:
/// it runs the helper as its own child, in a test home, until it quits.
struct CarriedBridge: BridgeCarrying {
    let home: BridgeHome
    let program: BridgeProgram
    let runner: Runner

    enum Runner: Sendable {
        case service(BridgeService)
        case child(ChildBridge)
    }

    var displayName: String { program.displayName }

    func service() async -> BridgeServiceState {
        switch runner {
        case .child(let child): return await child.isRunning ? .on : .off
        case .service(let service):
            switch await service.state(carrying: program) {
            case .off: return .off
            case .on, .newerInstalled: return .on
            case .turnedOffInLoginItems: return .turnedOffInLoginItems
            case .carriedByAnother: return .carriedByAnother
            }
        }
    }

    func installedBuild() -> String? {
        switch runner {
        case .child: nil
        case .service: BridgeProgram(helperAt: home.installedProgram)?.build
        }
    }

    func status() -> BridgeReading? {
        guard let status = BridgeStatus.read(home: home) else { return nil }
        return BridgeReading(
            server: status.server, port: status.port, permissions: status.permissions,
            musicSignedIn: status.musicSignedIn, isRunning: status.isCurrent() && !status.keepsStopping())
    }

    func turnOn(replacingAnother: Bool) async throws(BridgeFailure) {
        switch runner {
        case .child(let child): try await child.start(program, home: home)
        case .service(let service):
            try await Self.failing { () throws(BridgeServiceError) in
                try await service.turnOn(program, replacingAnother: replacingAnother)
            }
        }
    }

    func restart() async throws(BridgeFailure) {
        switch runner {
        case .child(let child):
            await child.stop()
            try await child.start(program, home: home)
        case .service(let service):
            try await Self.failing { () throws(BridgeServiceError) in _ = try await service.restart(program) }
        }
    }

    func turnOff() async throws(BridgeFailure) {
        switch runner {
        case .child(let child): await child.stop()
        case .service(let service):
            try await Self.failing { () throws(BridgeServiceError) in try await service.turnOff() }
        }
    }

    func uninstall() async throws(BridgeFailure) -> Bool {
        switch runner {
        case .child(let child):
            await child.stop()
            return false
        case .service(let service):
            var forgot = false
            try await Self.failing { () throws(BridgeServiceError) in forgot = try await service.uninstall() }
            return forgot
        }
    }

    func setPort(_ port: Int) async throws(BridgeFailure) {
        switch runner {
        case .child(let child):
            do {
                try BridgeSettings(port: port).save(to: home)
            } catch {
                throw BridgeFailure(error)
            }
            if await child.isRunning { try await restart() }
        case .service(let service):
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
            case .child: program.bundle
            }
        if let copy { NSWorkspace.shared.activateFileViewerSelecting([copy]) }
    }

    @MainActor func appEnded() {
        if case .child(let child) = runner { child.stop() }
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
            case .carriedByAnother: throw .carriedByAnother
            case .turnedOffInLoginItems: throw .turnedOffInLoginItems
            case .signedWithoutTeam: throw .signedWithoutTeam
            case .notOn: throw .notRunning
            case .notAnApp: throw .notAnApp
            case .signature(let detail), .launchd(let detail): throw .other(detail)
            case .file(let file): throw .other(file.description)
            }
        }
    }
}

/// A Debug build's bridge: the carried helper, run as the app's own child in a test home, and stopped by its PID.
///
/// It serves on a free port it saves in the test home before it first starts, never the port the person's own
/// bridge serves on.
@MainActor final class ChildBridge {
    private var process: Process?

    var isRunning: Bool { process?.isRunning == true }

    func start(_ program: BridgeProgram, home: BridgeHome) throws(BridgeFailure) {
        guard !isRunning else { return }
        let child = Process()
        child.executableURL = program.executable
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
