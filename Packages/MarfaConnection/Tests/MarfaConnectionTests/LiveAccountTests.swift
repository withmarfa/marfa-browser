import BrowserCore
import Foundation
import Marfa
import TestSupport
import Testing

@testable import MarfaConnection

/// The Account settings against a test Marfa, through the same connection the app opens.
///
/// They run only when `MARFA_API_URL` and `MARFA_API_KEY` name a test instance. They read from it and export it; they
/// change nothing on it.
@MainActor
@Suite(.enabled(if: Live.isConfigured), .serialized)
struct LiveAccountTests {
    private func folder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: "live-account-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    /// Opens the test Marfa as the app does, and the account over it, once its copy follows the Marfa.
    private func open(in folder: URL) async throws -> (Connection, MarfaAccount) {
        let live = try #require(Live())
        let connection = Connection(
            address: live.url, method: .key(live.key), stores: StoreLocation(root: folder.appending(path: "stores")))
        await connection.open()
        let opened = try #require(connection.opened)
        let sync = SyncStatus(copy: opened.copy, keeper: opened.driver)
        let account = MarfaAccount(connection: { connection }, sync: { sync }, signOut: {}, unsavedText: UnsavedText())
        #expect(await eventually(timeout: .seconds(60)) { account.account?.reach == .reachable })
        return (connection, account)
    }

    @Test func theAccountNamesTheOwnerTheReleaseAndWhatTheKeyHolds() async throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let (connection, account) = try await open(in: folder)

        await account.refresh()

        let state = try #require(account.account)
        #expect(state.username?.isEmpty == false)
        #expect(state.version?.isEmpty == false)
        let permissions = try #require(state.permissions)
        #expect(permissions.holder == .key)
        #expect(permissions.total == OwnerAccess.permissions.count)
        #expect(permissions.held + permissions.notAllowed.count == permissions.total)
        await connection.close()
    }

    @Test func anExportArrivesWholeAtItsDestination() async throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let (connection, account) = try await open(in: folder)
        let destination = folder.appending(path: "export.tar")

        try await account.exportEverything(to: destination)

        let archive = try Data(contentsOf: destination)
        #expect(archive.count >= 1024)
        #expect(archive.suffix(1024).allSatisfy { $0 == 0 }, "A whole tar archive ends with its trailer.")
        await connection.close()
    }

    @Test func aCancelledExportLeavesNoFile() async throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let (connection, account) = try await open(in: folder)
        let exports = folder.appending(path: "exports")
        try FileManager.default.createDirectory(at: exports, withIntermediateDirectories: true)
        let destination = exports.appending(path: "export.tar")

        let export = Task { try await account.exportEverything(to: destination) }
        export.cancel()
        let result = await export.result

        #expect(throws: AccountFailure.self) { try result.get() }
        #expect(!FileManager.default.fileExists(atPath: destination.path(percentEncoded: false)))
        #expect(try FileManager.default.contentsOfDirectory(atPath: exports.path(percentEncoded: false)).isEmpty)
        await connection.close()
    }

    @Test func clearingOpenedFilesKeepsTheAttachments() async throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let (connection, account) = try await open(in: folder)

        let before = try await account.measureFiles()
        let freed = try await account.clearOpenedFiles()
        let after = try await account.measureFiles()

        #expect(freed >= 0)
        #expect(after.attachments == before.attachments)
        if let opened = after.opened { #expect(opened == 0) }
        await connection.close()
    }
}
