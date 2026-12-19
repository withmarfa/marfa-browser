import BrowserCore
import Foundation
import Marfa
import MarfaTesting
import Synchronization
import TestSupport
import Testing

@testable import MarfaConnection

/// Which album lends a song its cover, read from the song's links, and how the card follows the album.
@MainActor
struct AlbumCoverTests {
    static let fields = [
        TypeField(name: "title", type: "string", declaredBy: "core.media"),
        TypeField(name: "thumbnail", type: "thumbnail", declaredBy: "core.media"),
    ]
    static let picture: JSONValue = .string("data:image/png;base64,AA==")

    static func type(_ id: String, parent: String? = nil) -> ItemType {
        ItemType(id: id, label: id, parent: parent, fields: fields, titleField: "title")
    }

    static let types = [
        type("core.media"), type("core.media.song", parent: "core.media"),
        type("core.media.album", parent: "core.media"), type("user.box-set", parent: "core.media.album"),
        type("core.media.series", parent: "core.media"), type("core.media.episode", parent: "core.media"),
        type(RowDetails.collectionType), type("apple-music.playlist", parent: RowDetails.collectionType),
    ]

    static func item(
        _ id: String, _ type: String, picture: JSONValue? = nil, state: ItemState = .active
    ) -> Item {
        var item = Fixtures.item(id, title: id, extra: picture.map { ["thumbnail": $0] } ?? [:], state: state)
        item.type = type
        return item
    }

    static func song(_ id: String = "s", picture: JSONValue? = nil) -> Item {
        item(id, "core.media.song", picture: picture)
    }

    static func album(_ id: String, picture: JSONValue? = Self.picture, state: ItemState = .active) -> Item {
        item(id, "core.media.album", picture: picture, state: state)
    }

    /// A link from `from` into the collection `to`, made `minute` minutes into the day, which sets its order.
    static func link(_ from: String, _ to: String, at minute: Int) -> Edge {
        var edge = ReadFixtures.edge("l-\(from)-\(to)", from, to, MarfaShellBackend.inCollection)
        edge.createdAt = String(format: "2026-01-01T00:%02d:00Z", minute)
        return edge
    }

    static func details(_ items: [Item], _ edges: [Edge]) -> (FakeCopy, RowDetails) {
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

    /// Details that follow only the updates the test sends, since each write to the fake also reads everything again,
    /// unlike a change from the server, and whose extras reads wait at a gate after reading and before keeping.
    private static func held(
        _ items: [Item], _ edges: [Edge], types: [ItemType] = Self.types
    ) -> (FakeCopy, RowDetails, SentUpdates, Gate) {
        let fake = WorkingCopy.fake(items: items, edges: edges, itemTypes: types)
        let updates = SentUpdates()
        let details = RowDetails(copy: fake.copy, sources: SourceNames(load: nil), updates: updates)
        let gate = Gate()
        details.beforeKeepingMore = { await gate.wait() }
        return (fake, details, updates, gate)
    }

    @Test func anAlbumThatChangesWhileItsSongIsReadIsReadOnceMore() async throws {
        let song = Self.song()
        let (fake, details, updates, gate) = Self.held(
            [song, Self.album("al", state: .trashed)], [Self.link("s", "al", at: 1)])
        try await reach {
            _ = details.row(for: song)
            return gate.arrivals == 1
        }

        _ = try await fake.copy.items.restore("al")
        try await updates.changed(["al"])
        gate.open()
        #expect(await eventually { Self.lender(of: details.row(for: song)) == "al" })
        #expect(gate.arrivals == 2)
        #expect(
            !(await eventually(timeout: .milliseconds(100)) {
                _ = details.row(for: song)
                return gate.arrivals > 2
            }))
    }

    @Test func aSongThatJoinsAnAlbumWhileItIsReadIsReadOnceMore() async throws {
        let song = Self.song()
        let (fake, details, updates, gate) = Self.held([song, Self.album("al")], [])
        try await reach {
            _ = details.row(for: song)
            return gate.arrivals == 1
        }

        let made = try await fake.copy.edges.create(from: "s", to: "al", type: MarfaShellBackend.inCollection)
        let readBefore = details.itemsRead
        try await updates.changed([], edges: [made.edgeId ?? "l"])
        // The song's details are read again under the new links while its cover read is still held.
        try await reach {
            _ = details.row(for: song)
            return details.itemsRead > readBefore
        }
        gate.open()
        #expect(await eventually { Self.lender(of: details.row(for: song)) == "al" })
        #expect(gate.arrivals == 2)
    }

    @Test func aFrontMemberThatChangesWhileItsCollectionIsReadIsReadOnceMore() async throws {
        let playlist = Self.item("pl", "apple-music.playlist")
        let (fake, details, updates, gate) = Self.held(
            [playlist, Fixtures.item("n", title: "Before")], [Self.link("n", "pl", at: 1)],
            types: Self.types + [Fixtures.note])
        try await reach {
            _ = details.row(for: playlist)
            return gate.arrivals == 1
        }

        _ = try await fake.copy.items.update("n", Edit(properties: ["title": .string("After")], baseVersion: 1))
        try await updates.changed(["n"])
        gate.open()
        #expect(
            await eventually {
                guard case .first(let front)? = details.row(for: playlist).card?.member else { return false }
                return front.title == "After"
            })
        #expect(gate.arrivals == 2)
        #expect(
            !(await eventually(timeout: .milliseconds(100)) {
                _ = details.row(for: playlist)
                return gate.arrivals > 2
            }))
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

/// The updates a test sends in place of the copy's own, counting each time the details ask for the next one, so the
/// test knows when one it sent has been heard.
final class SentUpdates: AsyncSequence, Sendable {
    typealias Element = CopyUpdate
    typealias Failure = Never

    private let stream: AsyncStream<CopyUpdate>
    private let send: AsyncStream<CopyUpdate>.Continuation
    private let asks = Mutex(0)

    init() {
        (stream, send) = AsyncStream.makeStream(of: CopyUpdate.self)
    }

    /// Sends that the items `ids` and the links `edges` changed, as a change from the server does, and waits until the
    /// details have heard it.
    @MainActor
    func changed(_ ids: [String], edges: [String] = []) async throws {
        let before = asks.withLock { $0 }
        send.yield(
            CopyUpdate(reread: .parts(.init(rows: ChangedRows(items: ids, edges: edges))), connection: .following))
        try await reach { self.asks.withLock { $0 } > before }
    }

    struct AsyncIterator: AsyncIteratorProtocol {
        var base: AsyncStream<CopyUpdate>.Iterator
        let sent: SentUpdates

        mutating func next() async -> CopyUpdate? { await next(isolation: #isolation) }

        mutating func next(isolation actor: isolated (any Actor)?) async -> CopyUpdate? {
            sent.asks.withLock { $0 += 1 }
            return await base.next(isolation: actor)
        }
    }

    func makeAsyncIterator() -> AsyncIterator { AsyncIterator(base: stream.makeAsyncIterator(), sent: self) }
}
