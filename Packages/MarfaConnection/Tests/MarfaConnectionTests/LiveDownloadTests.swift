import BrowserCore
import Foundation
import Marfa
import TestSupport
import Testing

@testable import MarfaConnection

@Suite(.enabled(if: Live.mayDelete), .serialized)
@MainActor
struct LiveDownloadTests {
    /// The note it makes is deleted for good, even when a step fails.
    @Test func anEditMadeWhileTheMarfaCannotBeReachedIsOnItAfterADownloadAndAListKeepsItsRows() async throws {
        let live = try #require(Live())
        let folder = try Live.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let relay = try await Relay.start(to: live.url)
        defer { relay.stop() }
        let connection = Connection(
            address: relay.url, method: .key(live.key), stores: StoreLocation(root: folder.appending(path: "stores")))
        let title = "live-download-\(UUID().uuidString.prefix(8).lowercased())"
        let note = try await live.serverNote(titled: title)
        var failure: (any Error)?
        do {
            try await exercise(live, connection, relay, note: note, title: title)
        } catch {
            failure = error
        }
        await connection.close()
        try? await live.serverPurge(note)
        if let failure { throw failure }
    }

    private func exercise(
        _ live: Live, _ connection: Connection, _ relay: Relay, note: String, title: String
    ) async throws {
        await connection.open()
        let opened = try #require(connection.opened)
        let data = MarfaData(copy: opened.copy, keeper: opened.driver, server: connection.server)
        let account = MarfaAccount(
            connection: { connection }, sync: { data.sync }, signOut: {}, unsavedText: UnsavedText())
        // The other live tests make and delete items meanwhile, so the list holds this note alone.
        let list = data.listing(
            for: .allItems, narrowedBy: ItemQuery(filters: ListFilters(filter: "id eq \"\(note)\"")))
        let isListed = { list.count == 1 && list.row(at: 0)?.title == title && list.error == nil }
        #expect(await eventually(timeout: .seconds(60)) { account.account?.reach == .reachable && isListed() })
        var keptItsRows = true
        let download = {
            account.downloadAgain()
            return await eventually(timeout: .seconds(60)) {
                keptItsRows = keptItsRows && isListed()
                return account.account?.download.isUnderWay == false
            }
        }

        relay.cut()
        let document = data.documents.document(for: note)
        let version = try #require(try await document.read()).version
        let text = "Edited while away"
        _ = try await document.save(DocumentEdit(body: text), readAt: version)
        #expect(await download())
        #expect(account.account?.download == .failed(Words.downloadCantReach.string))
        #expect(try await live.serverItem(note)?.properties["body"] == nil)

        relay.mend()
        #expect(await download())
        #expect(account.account?.download == .idle)
        #expect(try await live.serverHolds(note) { $0.properties["body"] == .string(text) })
        #expect(keptItsRows)
    }
}
