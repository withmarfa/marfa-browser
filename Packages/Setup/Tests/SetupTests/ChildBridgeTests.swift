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
        // It ignores a request to stop, then says it runs; it ends by itself after 120 seconds, whatever the test does.
        // A stop that waits for that takes longer than the time limit.
        let program = try Self.program(
            in: folder,
            script: """
                trap '' TERM
                echo $$ > "$APPLE_BRIDGE_HOME/pid"
                i=0
                while [ $i -lt 120 ]; do sleep 1; i=$((i+1)); done
                """)
        let home = BridgeHome(folder: folder.appending(path: "home", directoryHint: .isDirectory))
        let child = ChildBridge()
        try child.start(program, home: home)
        #expect(FileManager.default.fileExists(atPath: home.settingsFile.path(percentEncoded: false)))
        let pidFile = home.folder.appending(path: "pid", directoryHint: .notDirectory)
        try await reach { Self.pid(in: pidFile) != nil }
        let pid = try #require(Self.pid(in: pidFile))

        child.stop(waitingUpTo: .milliseconds(300))
        #expect(!child.isRunning)
        #expect(kill(pid, 0) == -1 && errno == ESRCH)
    }

    // A released bridge sits in an app, and `swift build -c release` leaves a bare one in `.build`.
    @Test(arguments: [
        "Marfa Apple Bridge.app/Contents/MacOS", ".build/arm64-apple-macosx/release", ".build/out/Products/Release",
    ])
    func aBridgeThatIgnoresTheTestHomeIsNotStarted(place: String) throws {
        let folder = try Self.scratchFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let inside = folder.appending(path: place, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: inside, withIntermediateDirectories: true)
        let program = try Self.program(in: inside, script: "exit 0")
        let link = folder.appending(path: "linked-bridge", directoryHint: .notDirectory)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: program)
        let home = BridgeHome(folder: folder.appending(path: "home", directoryHint: .isDirectory))
        let child = ChildBridge()

        for path in [program, link] {
            #expect(throws: BridgeFailure.wouldServeOwnFolder) { try child.start(path, home: home) }
        }

        #expect(!child.isRunning)
        #expect(!FileManager.default.fileExists(atPath: home.folder.path(percentEncoded: false)))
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

    @Test func theSavedPortIsTheOneInTheBridgesSettings() throws {
        let folder = try Self.scratchFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let home = BridgeHome(folder: folder)
        let bridge = LocalBridge(home: home, runner: .child(ChildBridge(), program: folder))
        #expect(bridge.savedPort() == BridgeProtocol.defaultPort)
        try BridgeSettings(port: 47300).save(to: home)
        #expect(bridge.savedPort() == 47300)
    }

    private static func scratchFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(
            path: "child-bridge-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    /// A program that runs `script` with `sh`.
    private static func program(in folder: URL, script: String) throws -> URL {
        let executable = folder.appending(path: BridgeProgram.executableName, directoryHint: .notDirectory)
        try Data("#!/bin/sh\n\(script)\n".utf8).write(to: executable)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)
        return executable
    }

    private static func pid(in file: URL) -> pid_t? {
        (try? String(contentsOf: file, encoding: .utf8)).flatMap {
            pid_t($0.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }
}
