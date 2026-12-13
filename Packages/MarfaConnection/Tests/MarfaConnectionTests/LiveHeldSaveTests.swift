import BrowserCore
import Foundation
import Marfa
import Testing

@testable import MarfaConnection

@Suite(.enabled(if: Live.mayDelete), .serialized)
@MainActor
struct LiveHeldSaveTests {
    /// A text of 540,000 characters of two bytes each, which is under the body's own limit of 1,000,000 characters
    /// and over the request limit the Marfa takes by default (1,048,576 bytes), then shorter text that is sent.
    ///
    /// The note it makes is deleted for good, even when a step fails.
    @Test func aSaveOverTheRequestLimitIsHeldWithItsTextAndASmallerOneIsSent() async throws {
        let live = try #require(Live())
        let folder = try Live.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let (copy, backend, keeper) = try await live.backend(in: folder, filling: ["core.note"])
        var made: [String] = []
        var failure: (any Error)?
        do {
            try await exercise(live, copy, backend, keeper, made: &made)
        } catch {
            failure = error
        }
        for id in made { try? await live.serverPurge(id) }
        await keeper.driver.close()
        if let failure { throw failure }
    }

    private func exercise(
        _ live: Live, _ copy: WorkingCopy, _ backend: MarfaShellBackend, _ keeper: CountingKeeper,
        made: inout [String]
    ) async throws {
        let note = try await backend.make(
            NewItemDraft(type: "core.note", title: "live-held-\(UUID().uuidString.prefix(8).lowercased())", tier: .feed)
        ).id
        made.append(note)
        let document = try #require(MarfaDocuments(copy: copy, keeper: keeper).document(for: note) as? MarfaDocument)
        let version = try #require(try await document.read()).version

        let long = DocumentEdit(body: String(repeating: "\u{E9}", count: 540_000))
        guard case .held(let unsent) = try await document.save(long, readAt: version) else {
            Issue.record("A body over the request limit was not held.")
            return
        }
        #expect(unsent.edit == long)
        #expect(unsent.reason.contains("isn’t saved to your Marfa"), "\(unsent.reason)")
        #expect(try await updates(of: copy).count == 1, "The text stays in the queue.")

        let more = DocumentEdit(body: (long.body ?? "") + "more")
        guard case .held(let newest) = try await document.save(more, readAt: version) else {
            Issue.record("A longer body over the request limit was not held.")
            return
        }
        #expect(newest.edit == more, "The newest text is returned to the editor, which keeps it in a file.")
        // The copy knows the limit now, so it refuses the newest save as it is made, and the older held write goes.
        #expect(try await updates(of: copy).isEmpty, "No held text waits in the queue, the older least of all.")

        // The limit counts the bytes of the request, so as many characters of one byte each are sent.
        let short = DocumentEdit(body: String(repeating: "e", count: 540_000))
        guard case .saved = try await document.save(short, readAt: version) else {
            Issue.record("A body under the request limit was not saved.")
            return
        }
        #expect(try await updates(of: copy).isEmpty, "Nothing is held once the smaller text is accepted.")
        #expect(try await live.serverHolds(note) { $0.properties["body"] == .string(short.body ?? "") })
    }

    private func updates(of copy: WorkingCopy) async throws -> [QueuedWrite] {
        try await copy.queue.all().filter { $0.kind == .updateItem }
    }
}
