import BrowserCore
import Foundation
import Marfa
import MarfaTesting
import TestSupport
import Testing

@testable import MarfaConnection

/// Which album lends a song its cover, read from the song's links, and how the card follows the album.
@MainActor
struct AlbumCoverTests {
    private static let fields = [
        TypeField(name: "title", type: "string", declaredBy: "core.media"),
        TypeField(name: "thumbnail", type: "thumbnail", declaredBy: "core.media"),
    ]
    private static let picture: JSONValue = .string("data:image/png;base64,AA==")

    private static func type(_ id: String, parent: String? = nil) -> ItemType {
        ItemType(id: id, label: id, parent: parent, fields: fields, titleField: "title")
    }

    private static let types = [
        type("core.media"), type("core.media.song", parent: "core.media"),
        type("core.media.album", parent: "core.media"), type("user.box-set", parent: "core.media.album"),
        type("core.media.series", parent: "core.media"), type("core.media.episode", parent: "core.media"),
        type(RowDetails.collectionType), type("apple-music.playlist", parent: RowDetails.collectionType),
    ]

    private static func item(
        _ id: String, _ type: String, picture: JSONValue? = nil, state: ItemState = .active
    ) -> Item {
        var item = Fixtures.item(id, title: id, extra: picture.map { ["thumbnail": $0] } ?? [:], state: state)
        item.type = type
        return item
    }

    private static func song(_ id: String = "s", picture: JSONValue? = nil) -> Item {
        item(id, "core.media.song", picture: picture)
    }

    private static func album(_ id: String, picture: JSONValue? = Self.picture, state: ItemState = .active) -> Item {
        item(id, "core.media.album", picture: picture, state: state)
    }

    /// A link from `from` into the collection `to`, made `minute` minutes into the day, which sets its order.
    private static func link(_ from: String, _ to: String, at minute: Int) -> Edge {
        var edge = ReadFixtures.edge("l-\(from)-\(to)", from, to, MarfaShellBackend.inCollection)
        edge.createdAt = String(format: "2026-01-01T00:%02d:00Z", minute)
        return edge
    }

    private static func details(_ items: [Item], _ edges: [Edge]) -> (FakeCopy, RowDetails) {
        let fake = WorkingCopy.fake(items: items, edges: edges, itemTypes: types)
        return (fake, RowDetails(copy: fake.copy, sources: SourceNames(load: nil)))
    }

    private static func lender(of row: ItemRow) -> String? {
        if case .album(let id, _)? = row.card?.cover { id } else { nil }
    }

    private static func changed(_ ids: [String], on fake: FakeCopy, edges: [String] = []) {
        fake.sendUpdate(
            CopyUpdate(reread: .parts(.init(rows: ChangedRows(items: ids, edges: edges))), connection: .following))
    }

    @Test func aSongShowsTheCoverOfItsAlbum() async throws {
        let song = Self.song()
        let (_, details) = Self.details([song, Self.album("al")], [Self.link("s", "al", at: 1)])
        #expect(await eventually { Self.lender(of: details.row(for: song)) == "al" })
    }

    @Test func aSongWithAPictureOfItsOwnBorrowsNone() async throws {
        let song = Self.song(picture: Self.picture)
        let (_, details) = Self.details([song, Self.album("al")], [Self.link("s", "al", at: 1)])
        #expect(await eventually { details.row(for: song).hasThumbnail })
        #expect(details.row(for: song).card?.cover == nil)
    }

    @Test func aPlaylistEarlierInLinkOrderLendsNothing() async throws {
        let song = Self.song()
        let playlist = Self.item("pl", "apple-music.playlist", picture: Self.picture)
        let (_, details) = Self.details(
            [song, playlist, Self.album("al")], [Self.link("s", "pl", at: 1), Self.link("s", "al", at: 2)])
        #expect(await eventually { Self.lender(of: details.row(for: song)) == "al" })
    }

    @Test func theFirstAlbumInLinkOrderWithAPictureLends() async throws {
        let song = Self.song()
        let (_, details) = Self.details(
            [song, Self.album("bare", picture: nil), Self.album("second"), Self.album("third")],
            [Self.link("s", "third", at: 3), Self.link("s", "bare", at: 1), Self.link("s", "second", at: 2)])
        #expect(await eventually { Self.lender(of: details.row(for: song)) == "second" })
    }

    @Test func aTypeBeneathAnAlbumLends() async throws {
        let song = Self.song()
        let (_, details) = Self.details(
            [song, Self.item("box", "user.box-set", picture: Self.picture)], [Self.link("s", "box", at: 1)])
        #expect(await eventually { Self.lender(of: details.row(for: song)) == "box" })
    }

    @Test func anEpisodeInASeriesBorrowsNothing() async throws {
        let episode = Self.item("e", "core.media.episode")
        let series = Self.item("se", "core.media.series", picture: Self.picture)
        let (_, details) = Self.details([episode, series], [Self.link("e", "se", at: 1)])
        #expect(await eventually { details.row(for: episode).card?.cover == CardCover.none })
    }

    @Test func anAlbumInTheBinOrMissingFromTheCopyLendsNothing() async throws {
        let song = Self.song()
        let (_, details) = Self.details(
            [song, Self.album("binned", state: .trashed)],
            [Self.link("s", "gone", at: 1), Self.link("s", "binned", at: 2)])
        #expect(await eventually { details.row(for: song).card?.cover == CardCover.none })
    }

    @Test func anItemThatIsNotMediaBorrowsNothing() async throws {
        let note = Fixtures.item("n", title: "Note")
        let fake = WorkingCopy.fake(
            items: [note, Self.album("al")], edges: [Self.link("n", "al", at: 1)],
            itemTypes: Self.types + [Fixtures.note])
        let details = RowDetails(copy: fake.copy, sources: SourceNames(load: nil))
        #expect(await eventually { details.row(for: note).card != nil })
        #expect(details.row(for: note).card?.cover == nil)
    }

    // The fake copy refuses a write to a thumbnail field, so an album gains something to lend here by coming back
    // from the Bin, and changes by its title. A new picture reaches the songs the same way: as a change to the album.
    @Test func anAlbumBackFromTheBinLendsAgain() async throws {
        let song = Self.song()
        let (fake, details) = Self.details(
            [song, Self.album("al", state: .trashed)], [Self.link("s", "al", at: 1)])
        #expect(await eventually { details.row(for: song).card?.cover == CardCover.none })

        _ = try await fake.copy.items.restore("al")
        Self.changed(["al"], on: fake)
        #expect(await eventually { Self.lender(of: details.row(for: song)) == "al" })
    }

    /// The fake neither writes a thumbnail nor moves an item's update time, so the change here is a new type; the
    /// card names the lent picture by the album's update time, which a change from the server moves.
    @Test func anAlbumThatChangesIsReadAgain() async throws {
        let song = Self.song()
        let (fake, details) = Self.details([song, Self.album("al")], [Self.link("s", "al", at: 1)])
        #expect(await eventually { Self.lender(of: details.row(for: song)) == "al" })

        _ = try await fake.copy.items.update("al", Edit(baseVersion: 1, type: "core.media.series"))
        Self.changed(["al"], on: fake)
        #expect(await eventually { details.row(for: song).card?.cover == CardCover.none })
    }

    @Test func anAlbumMovedToTheBinStopsLending() async throws {
        let song = Self.song()
        let (fake, details) = Self.details([song, Self.album("al")], [Self.link("s", "al", at: 1)])
        #expect(await eventually { Self.lender(of: details.row(for: song)) == "al" })

        _ = try await fake.copy.items.delete("al")
        Self.changed(["al"], on: fake)
        #expect(await eventually { details.row(for: song).card?.cover == CardCover.none })
    }

    @Test func aSongThatJoinsAnAlbumShowsItsCover() async throws {
        let song = Self.song()
        let (fake, details) = Self.details([song, Self.album("al")], [])
        #expect(await eventually { details.row(for: song).card?.cover == CardCover.none })

        let made = try await fake.copy.edges.create(from: "s", to: "al", type: MarfaShellBackend.inCollection)
        Self.changed([], on: fake, edges: [made.edgeId ?? "l"])
        #expect(await eventually { Self.lender(of: details.row(for: song)) == "al" })
    }

    @Test func aCollectionsFrontSongShowsItsAlbumsCover() async throws {
        let playlist = Self.item("pl", "apple-music.playlist")
        let (_, details) = Self.details(
            [playlist, Self.song(), Self.album("al")], [Self.link("s", "pl", at: 1), Self.link("s", "al", at: 2)])
        #expect(
            await eventually {
                guard case .first(let front)? = details.row(for: playlist).card?.member else { return false }
                return Self.lender(of: front) == "al"
            })
    }

    @Test func manySongsOfOneAlbumAreLentTheSamePicture() async throws {
        let songs = (0..<20).map { Self.song("s\($0)") }
        let (_, details) = Self.details(
            songs + [Self.album("al")], songs.enumerated().map { Self.link($1.id, "al", at: $0) })
        #expect(await eventually { songs.allSatisfy { Self.lender(of: details.row(for: $0)) == "al" } })
        #expect(Set(songs.map { details.row(for: $0).card?.cover }).count == 1)
    }
}
