import AppleBridgeControl
import Darwin
import Foundation
import TestSupport
import Testing

@testable import Setup

@MainActor struct ChildBridgeTests {
    @Test(.timeLimit(.minutes(1))) func aChildThatIgnoresTheStopIsKilledInTime() async throws {
        let folder = try Self.scratchFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        // It ignores a request to stop, then says it runs; it ends by itself after 30 seconds, whatever the test does.
        let program = try Self.helper(
            in: folder,
            script: """
                trap '' TERM
                echo $$ > "$APPLE_BRIDGE_HOME/pid"
                i=0
                while [ $i -lt 30 ]; do sleep 1; i=$((i+1)); done
                """)
        let home = BridgeHome(folder: folder.appending(path: "home", directoryHint: .isDirectory))
        let child = ChildBridge()
        try child.start(program, home: home)
        #expect(FileManager.default.fileExists(atPath: home.settingsFile.path(percentEncoded: false)))
        let pidFile = home.folder.appending(path: "pid", directoryHint: .notDirectory)
        try await reach { Self.pid(in: pidFile) != nil }
        let pid = try #require(Self.pid(in: pidFile))

        let started = ContinuousClock.now
        child.stop(waitingUpTo: .milliseconds(300))
        #expect(ContinuousClock.now - started < .seconds(5))
        #expect(!child.isRunning)
        #expect(kill(pid, 0) == -1 && errno == ESRCH)
    }

    @Test func aTestHomeTakesAFreePortOnce() throws {
        let folder = try Self.scratchFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let home = BridgeHome(folder: folder)
        try ChildBridge.savePortIfNone(in: home)
        let port = try BridgeSettings.load(from: home).port
        #expect(port != BridgeProtocol.defaultPort)
        #expect(BridgeSettings.portRange.contains(port))
        try ChildBridge.savePortIfNone(in: home)
        #expect(try BridgeSettings.load(from: home).port == port)

        try BridgeSettings(port: 47300).save(to: home)
        try ChildBridge.savePortIfNone(in: home)
        #expect(try BridgeSettings.load(from: home).port == 47300)
    }

    private static func scratchFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(
            path: "child-bridge-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    /// A helper app whose executable is `script`, run by `sh`.
    private static func helper(in folder: URL, script: String) throws -> BridgeProgram {
        let bundle = folder.appending(path: "Helper.app", directoryHint: .isDirectory)
        let macOS = bundle.appending(path: "Contents/MacOS", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: macOS, withIntermediateDirectories: true)
        let info: [String: Any] = [
            "CFBundleExecutable": BridgeProgram.executableName, "CFBundleIdentifier": "so.marfa.apple-bridge.test",
        ]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(
            to: bundle.appending(path: "Contents/Info.plist", directoryHint: .notDirectory))
        let executable = macOS.appending(path: BridgeProgram.executableName, directoryHint: .notDirectory)
        try Data("#!/bin/sh\n\(script)\n".utf8).write(to: executable)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)
        return try #require(BridgeProgram(helperAt: bundle))
    }

    private static func pid(in file: URL) -> pid_t? {
        (try? String(contentsOf: file, encoding: .utf8)).flatMap {
            pid_t($0.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }
}
