import BrowserCore
import Foundation
import Marfa
import TestSupport
import Testing

@testable import MarfaConnection

@Suite(.enabled(if: Live.mayDelete), .serialized)
@MainActor
struct LiveAlbumCoverTests {
    /// A song made by another app in an album with a cover shows that cover, and a new cover on the album reaches the
    /// song's card, which the fake copy cannot show: it moves no item's update time.
    ///
    /// The items it makes are deleted for good, even when a step fails.
    @Test func aSongShowsItsAlbumsCoverAndFollowsANewOne() async throws {
        let live = try #require(Live())
        let folder = try Live.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let (copy, _, counting) = try await live.backend(in: folder, filling: ["core.media", "core.collection"])
        var made: [String] = []
        var failure: (any Error)?
        do {
            try await exercise(live, copy, counting, made: &made)
        } catch {
            failure = error
        }
        for id in made { try? await live.serverPurge(id) }
        await counting.driver.close()
        if let failure { throw failure }
    }

    private func exercise(
        _ live: Live, _ copy: WorkingCopy, _ counting: CountingKeeper, made: inout [String]
    ) async throws {
        let details = RowDetails(copy: copy, sources: SourceNames(load: nil))
        let tag = "live-cover-\(UUID().uuidString.prefix(8).lowercased())"
        let album = try await live.serverItem(
            "core.media.album", ["title": .string("\(tag) album"), "thumbnail": .string(Self.red)])
        made.append(album)
        let playlist = try await live.serverItem("core.collection", ["title": .string("\(tag) playlist")])
        made.append(playlist)
        let song = try await live.serverItem(
            "core.media.song", ["title": .string("\(tag) song")],
            links: [MarfaShellBackend.inCollection: [playlist, album]])
        made.append(song)

        _ = await counting.driver.catchUpNow()
        let held = try #require(try await live.readEventually { try await copy.items.get(song) })
        #expect(await eventually(timeout: .seconds(20)) { Self.lender(of: details.row(for: held))?.id == album })
        let first = try #require(Self.lender(of: details.row(for: held)))

        let version = try #require(try await live.serverItem(album)?.version)
        try await live.serverUpdate(album, ["thumbnail": .string(Self.blue)], version: version)
        _ = await counting.driver.catchUpNow()
        #expect(
            await eventually(timeout: .seconds(20)) {
                Self.lender(of: details.row(for: held)).map { $0.id == album && $0.updated > first.updated } == true
            })
    }

    private static func lender(of row: ItemRow) -> (id: String, updated: Date)? {
        if case .album(let id, let updated)? = row.card?.cover { (id, updated) } else { nil }
    }

    private static let red =
        "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGM4IScHAAK2AQU0pnWqAAAAAElFTkSuQmCC"
    private static let blue =
        "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGOQkzsBAAFiAQURG6MhAAAAAElFTkSuQmCC"
}
