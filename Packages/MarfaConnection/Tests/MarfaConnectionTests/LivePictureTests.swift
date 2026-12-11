import BrowserCore
import Foundation
import Marfa
import Testing

@testable import MarfaConnection

@Suite(.enabled(if: Live.mayDelete), .serialized)
@MainActor
struct LivePictureTests {
    /// A picture put into a note's text becomes a file item attached to the note, and the reference the editor writes
    /// names that item and no other, the second time too.
    ///
    /// The items it makes are deleted for good, even when a step fails.
    @Test func aPictureIsAttachedToItsNoteAndItsReferenceNamesThatPicture() async throws {
        let live = try #require(Live())
        let folder = try Live.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let (copy, backend, counting) = try await live.backend(in: folder, filling: ["core.file"])
        var made: [String] = []
        var failure: (any Error)?
        do {
            try await exercise(live, copy, backend, counting, folder: folder, made: &made)
        } catch {
            failure = error
        }
        if !made.isEmpty, let preview = try? await backend.deletePreview(of: made, progress: { _ in }) {
            _ = await backend.delete(preview) { _ in }
        }
        if !made.isEmpty {
            _ = await backend.purge(await backend.purgePlan(of: (try? await live.shown(made)) ?? []))
        }
        for id in made where (try? await live.serverItem(id)) != nil { try? await live.serverPurge(id) }
        await counting.driver.close()
        if let failure { throw failure }
    }

    private func exercise(
        _ live: Live, _ copy: WorkingCopy, _ backend: MarfaShellBackend, _ counting: CountingKeeper, folder: URL,
        made: inout [String]
    ) async throws {
        let tag = "live-picture-\(UUID().uuidString.prefix(8).lowercased())"
        let note = try await backend.make(NewItemDraft(type: "core.note", title: tag, tier: .feed)).id
        made.append(note)
        let document = try #require(MarfaDocuments(copy: copy, keeper: counting).document(for: note) as? MarfaDocument)

        let name = "\(tag) [a #picture?].png"
        let file = folder.appending(path: name)
        let png = try #require(Data(base64Encoded: Self.png))
        try png.write(to: file)
        let first = try await document.attachPicture(file, mimeType: "image/png")
        made.append(first.id)
        let second = try await document.attachPicture(file, mimeType: "image/png")
        made.append(second.id)

        #expect(first.id != second.id)
        #expect(first.reference == "\(tag)%20%5Ba%20%23picture%3F%5D.png")
        #expect(second.reference == "\(tag)%20%5Ba%20%23picture%3F%5D%202.png")
        for picture in [first, second] {
            let title = try await copy.items.get(picture.id)?.title
            #expect(MarfaDocument.name(at: picture.reference) == title)
            let edges = try await copy.edges.from(picture.id)
            #expect(edges.contains { $0.edgeType == "attached-to" && $0.toId == note })
            #expect(await document.picture(at: picture.reference) == PictureBytes(data: png, mimeType: "image/png"))
        }

        let text = try #require(try await document.read())
        let body = "![one](\(first.reference))\n\n![two](\(second.reference))\n"
        _ = try await document.save(DocumentEdit(body: body), readAt: text.version)
        let reopened = try #require(
            MarfaDocuments(copy: copy, keeper: counting).document(for: note) as? MarfaDocument)
        let shown = try await live.readEventually { await reopened.picture(at: second.reference) }
        #expect(shown?.data == png)
        let embeds = try await copy.items.links(in: note).embeds
        #expect(embeds.map(\.target) == [.item(id: first.id), .item(id: second.id)])

        for picture in [first, second] {
            let held = try await live.readEventually {
                try await live.serverEdges(of: picture.id).contains(
                    Live.ServerEdge(type: "attached-to", from: picture.id, to: note)) ? true : nil
            }
            #expect(held == true)
        }
        #expect(try await live.serverHolds(note) { $0.properties["body"] == .string(body) })
    }

    /// One transparent pixel.
    private static let png =
        "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=="
}
