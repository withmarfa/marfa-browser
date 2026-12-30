import BrowserCore
import Foundation
import Marfa
import SQLite3
import TestSupport
import Testing

@testable import MarfaConnection

/// A collection's card and its page, read from a real copy on disk with no Marfa: the fake copy refuses every filter,
/// and a collection's page lists its members by one.
///
/// Counts are what a Marfa would answer from the same links, and nothing rests between two reads.
@MainActor
final class CardCopy {
    nonisolated static let trip = "app.cardtests.trip"
    static let picture: JSONValue = .string(
        "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg=="
    )

    let copy: WorkingCopy
    let details: RowDetails
    private let store: URL
    private var made = 0

    /// - Parameters:
    ///   - store: A store made before, or `nil` for a new one.
    ///   - updates: What the card follows in place of the copy's own updates; the page always follows the copy.
    init(store: URL? = nil, updates: SentUpdates? = nil) async throws {
        self.store =
            store ?? FileManager.default.temporaryDirectory.appending(path: "collection-card-\(UUID().uuidString)")
        copy = try await WorkingCopy.open(store: self.store)
        try await copy.declareTypes([
            ["id": .string(Self.trip), "label": "Trip", "parent": .string(RowDetails.collectionType)]
        ])
        details = RowDetails(
            copy: copy, sources: SourceNames(load: nil), updates: updates, rest: { _ in },
            counts: { [copy] ids, counted in try await Self.counts(of: ids, counted, in: copy) })
    }

    private nonisolated static func counts(
        of ids: [String], _ counted: Counted, in copy: WorkingCopy
    ) async throws -> [ItemCount] {
        var counts: [ItemCount] = []
        for id in ids {
            let linked: [String] =
                switch counted {
                case .backref(let type): try await copy.edges.from(id, types: [type]).edges.map(\.toId)
                case .edge(let type): try await copy.edges.to(id, types: [type]).edges.map(\.fromId)
                case .rows: []
                }
            let active = try await copy.items.get(linked).rows.filter { $0.state == .active }
            counts.append(ItemCount(id: id, total: active.count, held: false))
        }
        return counts
    }

    func close() async {
        await copy.close()
        try? FileManager.default.removeItem(at: store)
    }

    /// Makes an item whose ID sorts after every one made before it, or before them all with `idsFalling`.
    func make(
        _ type: String = "core.note", _ title: String, properties: JSONObject = [:], idsFalling: Bool = false
    ) async throws -> String {
        made += 1
        let number = idsFalling ? 1_000 - made : made
        let id = String(format: "01900000-0000-7000-8000-%012d", number)
        var properties = properties
        properties["title"] = .string(title)
        return try #require(try await copy.items.create(Draft(type: type, properties: properties, id: id)).itemId)
    }

    @discardableResult
    func link(_ member: String, to collection: String, position: Double? = nil) async throws -> String {
        let properties: JSONObject = position.map { ["position": .number($0)] } ?? [:]
        return try #require(
            try await copy.edges.create(
                from: member, to: collection, type: MarfaShellBackend.inCollection, properties: properties
            ).edgeId)
    }

    func item(_ id: String) async throws -> Item { try #require(try await copy.items.get(id)) }

    /// The copy opened again after each item named is given its creation time, written into the store, since the copy
    /// stamps each item it makes with the time it was made.
    func reopened(giving made: [String: String]) async throws -> CardCopy {
        await copy.close()
        for (id, time) in made {
            #expect(try write("UPDATE items SET created_at = '\(time)' WHERE id = '\(id)'") == 1)
        }
        return try await CardCopy(store: store)
    }

    /// What a copy refuses to read: its links while a download runs, and its lists too before one begins.
    enum Refusal { case nothing, links, everything }

    /// Has the open copy refuse as `refusal` says, through the marks a fill leaves in the store.
    func refuse(_ refusal: Refusal) throws {
        _ = try write("DELETE FROM meta WHERE key IN ('slice_types', 'slice_tier', 'refill')")
        guard refusal != .nothing else { return }
        _ = try write("INSERT INTO meta VALUES ('slice_types', '[\"*\"]'), ('slice_tier', 'library')")
        if refusal == .links { _ = try write("INSERT INTO meta VALUES ('refill', 'reset')") }
    }

    /// What `read` answers when it is asked while the copy refuses its links, which is only once they can be read.
    func askedWhileLinksAreRefused<Value: Sendable>(
        _ read: @escaping @MainActor () async throws -> Value
    ) async throws -> Value {
        try refuse(.links)
        var hasAnswered = false
        let reading = Task {
            defer { hasAnswered = true }
            return try await read()
        }
        #expect(!(await eventually(timeout: .milliseconds(200)) { hasAnswered }))
        try refuse(.nothing)
        try await link(make("core.note", "Note"), to: make(RowDetails.collectionType, "Trip"))
        return try await reading.value
    }

    /// Writes `sql` into the store, and returns how many rows it changed.
    private func write(_ sql: String) throws -> Int32 {
        var database: OpaquePointer?
        defer { sqlite3_close(database) }
        try #require(sqlite3_open_v2(store.path, &database, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK)
        try #require(sqlite3_exec(database, sql, nil, nil, nil) == SQLITE_OK)
        return sqlite3_changes(database)
    }

    /// What the item page reads this copy through.
    func backend() throws -> MarfaShellBackend {
        MarfaShellBackend(
            instanceID: "instance-a", address: try #require(URL(string: "https://marfa.example")),
            data: MarfaData(copy: copy, keeper: RecordingKeeper(copy: copy)))
    }

    /// The collection's page as the browser window lists it as it opens.
    func page(of collection: String) throws -> LiveListing {
        let query = try #require(ItemQuery.collectionPage(collection))
        return LiveListing(copy: copy, place: .allItems, query: query, details: details)
    }

    func card(of collection: Item) -> CardMember? { details.row(for: collection).card?.member }

    func front(of collection: Item) -> String? {
        if case .first(let member)? = card(of: collection) { member.id } else { nil }
    }
}

@MainActor
struct CollectionCardTests {
    @Test func theCardShowsWhatThePageListsFirstNotWhatItsLinksPutFirst() async throws {
        let marfa = try await CardCopy()
        let trip = try await marfa.item(marfa.make(RowDetails.collectionType, "Trip"))
        let older = try await marfa.make("core.note", "Older")
        let newer = try await marfa.make("core.note", "Newer")
        // The newer item is linked first and placed second, so link order and placing both put the older one first.
        try await marfa.link(newer, to: trip.id, position: 2)
        try await marfa.link(older, to: trip.id, position: 1)
        let page = try marfa.page(of: trip.id)

        #expect(await eventually { page.count == 2 && marfa.front(of: trip) == newer })
        #expect(page.id(at: 0) == newer)
        await marfa.close()
    }

    @Test func anEmptyCollectionHasNoMemberAndAnEmptyPage() async throws {
        let marfa = try await CardCopy()
        let trip = try await marfa.item(marfa.make(RowDetails.collectionType, "Trip"))
        let page = try marfa.page(of: trip.id)

        #expect(await eventually { marfa.card(of: trip) == CardMember.none })
        #expect(page.count == 0)
        await marfa.close()
    }

    @Test func aCollectionOfOneShowsIt() async throws {
        let marfa = try await CardCopy()
        let trip = try await marfa.item(marfa.make(RowDetails.collectionType, "Trip"))
        let only = try await marfa.make("core.note", "Only")
        try await marfa.link(only, to: trip.id)

        #expect(await eventually { marfa.front(of: trip) == only })
        await marfa.close()
    }

    /// Two members made at one moment go in the order of their IDs, the higher first, as the page orders them.
    ///
    /// The one made first has the higher ID here, so the order they were made in would put the other first.
    @Test func membersMadeAtTheSameMomentGoInThePagesOrder() async throws {
        let maker = try await CardCopy()
        let trip = try await maker.make(RowDetails.collectionType, "Trip")
        let older = try await maker.make("core.note", "Older", idsFalling: true)
        let higher = try await maker.make("core.note", "Higher", idsFalling: true)
        let lower = try await maker.make("core.note", "Lower", idsFalling: true)
        try await maker.link(older, to: trip)
        try await maker.link(higher, to: trip)
        try await maker.link(lower, to: trip)
        let moment = "2026-06-01T00:00:00.000Z"
        let marfa = try await maker.reopened(
            giving: [older: "2026-05-01T00:00:00.000Z", higher: moment, lower: moment])
        let page = try marfa.page(of: trip)
        let collection = try await marfa.item(trip)

        #expect(await eventually { page.count == 3 && marfa.front(of: collection) == higher })
        #expect(page.id(at: 0) == higher)
        #expect(page.id(at: 1) == lower)
        await marfa.close()
    }

    @Test func aMemberMovedToTheBinLeavesTheFront() async throws {
        let marfa = try await CardCopy()
        let trip = try await marfa.item(marfa.make(RowDetails.collectionType, "Trip"))
        let older = try await marfa.make("core.note", "Older")
        let newer = try await marfa.make("core.note", "Newer")
        try await marfa.link(older, to: trip.id)
        try await marfa.link(newer, to: trip.id)
        let page = try marfa.page(of: trip.id)
        #expect(await eventually { marfa.front(of: trip) == newer })

        _ = try await marfa.copy.items.delete(newer)
        #expect(await eventually { marfa.front(of: trip) == older && page.id(at: 0) == older })
        await marfa.close()
    }

    @Test func anArchivedMemberIsNotTheFrontAsThePageLeavesItOut() async throws {
        let marfa = try await CardCopy()
        let trip = try await marfa.item(marfa.make(RowDetails.collectionType, "Trip"))
        let older = try await marfa.make("core.note", "Older")
        let newer = try await marfa.make("core.note", "Newer")
        try await marfa.link(older, to: trip.id)
        try await marfa.link(newer, to: trip.id)
        let page = try marfa.page(of: trip.id)
        #expect(await eventually { marfa.front(of: trip) == newer })

        _ = try await marfa.copy.items.transition(newer, to: .archived)
        #expect(await eventually { marfa.front(of: trip) == older && page.count == 1 })
        await marfa.close()
    }

    enum Leaving: CaseIterable {
        case binned, deleted, archived
    }

    /// The links stay when an item leaves, so an update names the item and never what holds it.
    @Test(arguments: [CardCopy.trip, "core.note"], Leaving.allCases)
    func whatHoldsAnItemIsCountedAgainAsItLeavesAndComesBack(holder type: String, leaving: Leaving) async throws {
        let marfa = try await CardCopy()
        let holder = try await marfa.item(marfa.make(type, "Holder"))
        let holdsMembers = type == CardCopy.trip
        let older = try await marfa.make("core.note", "Older")
        let newer = try await marfa.make("core.note", "Newer")
        for held in [older, newer] {
            if holdsMembers {
                try await marfa.link(held, to: holder.id)
            } else {
                _ = try await marfa.copy.edges.create(from: holder.id, to: held, type: "parent-of")
            }
        }
        /// Whether the row comes to show `count` and `front` and still does once nothing more is read, drawing it all
        /// the while as a screen does, so what it shows next follows from the next change alone.
        func settles(at count: Int, front: String) async -> Bool {
            func shows() -> Bool {
                marfa.details.row(for: holder).childCount == count
                    && (!holdsMembers || marfa.front(of: holder) == front)
            }
            guard await eventually(shows) else { return false }
            var read = marfa.details.itemsRead
            func readsMore() -> Bool {
                _ = shows()
                return marfa.details.itemsRead > read
            }
            while await eventually(timeout: .milliseconds(100), readsMore) { read = marfa.details.itemsRead }
            return shows()
        }
        #expect(await settles(at: 2, front: newer))

        _ =
            switch leaving {
            case .binned: try await marfa.copy.items.trashNamed(newer)
            case .deleted: try await marfa.copy.items.delete(newer)
            case .archived: try await marfa.copy.items.transition(newer, to: .archived)
            }
        #expect(await settles(at: 1, front: older))

        _ =
            switch leaving {
            case .binned, .deleted: try await marfa.copy.items.restore(newer)
            case .archived: try await marfa.copy.items.transition(newer, to: .active)
            }
        #expect(await settles(at: 2, front: newer))
        await marfa.close()
    }

    @Test func aNewerMemberTakesTheFrontAndALeavingOneGivesItBack() async throws {
        let marfa = try await CardCopy()
        let trip = try await marfa.item(marfa.make(RowDetails.collectionType, "Trip"))
        let older = try await marfa.make("core.note", "Older")
        try await marfa.link(older, to: trip.id)
        #expect(await eventually { marfa.front(of: trip) == older })

        let newer = try await marfa.make("core.note", "Newer")
        let link = try await marfa.link(newer, to: trip.id)
        #expect(await eventually { marfa.front(of: trip) == newer })

        _ = try await marfa.copy.edges.delete(link)
        #expect(await eventually { marfa.front(of: trip) == older })
        await marfa.close()
    }

    /// A member with no picture is still the front, whatever the card draws for it, even beside one with a picture.
    @Test func theFirstMemberIsTheFrontWithNoPictureOfItsOwn() async throws {
        let marfa = try await CardCopy()
        let trip = try await marfa.item(marfa.make(RowDetails.collectionType, "Trip"))
        let song = try await marfa.make("core.media.song", "Song", properties: ["thumbnail": CardCopy.picture])
        let note = try await marfa.make("core.note", "Note")
        try await marfa.link(song, to: trip.id)
        try await marfa.link(note, to: trip.id)

        let pictured = try await marfa.item(song)
        #expect(await eventually { marfa.front(of: trip) == note })
        #expect(await eventually { marfa.details.row(for: pictured).hasThumbnail })
        guard case .first(let front)? = marfa.card(of: trip) else { return }
        #expect(!front.hasThumbnail)
        await marfa.close()
    }

    @Test func aCollectionOfAnyKindShowsThePagesFirstMember() async throws {
        let marfa = try await CardCopy()
        let trip = try await marfa.item(marfa.make(CardCopy.trip, "Trip"))
        let older = try await marfa.make("core.note", "Older")
        let newer = try await marfa.make("core.note", "Newer")
        try await marfa.link(older, to: trip.id)
        try await marfa.link(newer, to: trip.id)
        let page = try marfa.page(of: trip.id)

        #expect(await eventually { page.count == 2 && marfa.front(of: trip) == newer })
        await marfa.close()
    }

    @Test func aMembersOwnMemberIsNeverFollowed() async throws {
        let marfa = try await CardCopy()
        let trip = try await marfa.item(marfa.make(RowDetails.collectionType, "Trip"))
        let note = try await marfa.make("core.note", "Note")
        try await marfa.link(note, to: trip.id)

        #expect(await eventually { marfa.front(of: trip) == note })
        #expect(marfa.details.row(for: trip, isMember: true).card?.member == nil)
        await marfa.close()
    }

    @Test func anEmptyCollectionKeepsShowingItHasNoneWhileItIsReadAgain() async throws {
        let updates = SentUpdates()
        let marfa = try await CardCopy(updates: updates)
        let trip = try await marfa.item(marfa.make(RowDetails.collectionType, "Trip"))
        #expect(await eventually { marfa.card(of: trip) == CardMember.none })
        let readBefore = marfa.details.itemsRead
        try await updates.changed([trip.id], edges: ["e"])
        var shown: [CardMember?] = []
        var looksAfterReading = 0
        #expect(
            await eventually {
                shown.append(marfa.card(of: trip))
                if marfa.details.itemsRead > readBefore { looksAfterReading += 1 }
                return looksAfterReading >= 10
            })
        #expect(!shown.contains(.unread))
        #expect(shown.last == CardMember.none)
        await marfa.close()
    }

    @Test func aCollectionsFrontSongShowsItsAlbumsCover() async throws {
        let marfa = try await CardCopy()
        let playlist = try await marfa.item(marfa.make(CardCopy.trip, "Playlist"))
        let album = try await marfa.make("core.media.album", "Album", properties: ["thumbnail": CardCopy.picture])
        let song = try await marfa.make("core.media.song", "Song")
        try await marfa.link(song, to: playlist.id)
        try await marfa.link(song, to: album)

        #expect(
            await eventually {
                guard case .first(let front)? = marfa.card(of: playlist),
                    case .album(let lender, _)? = front.card?.cover
                else { return false }
                return lender == album
            })
        await marfa.close()
    }

    @Test func aCardKeepsItsMemberAndCoverWhileTheCopyRefusesItsLinksAndReadsThemAgainAfter() async throws {
        let updates = SentUpdates()
        let marfa = try await CardCopy(updates: updates)
        let trip = try await marfa.item(marfa.make(RowDetails.collectionType, "Trip"))
        let album = try await marfa.make("core.media.album", "Album", properties: ["thumbnail": CardCopy.picture])
        let song = try await marfa.item(marfa.make("core.media.song", "Song"))
        try await marfa.link(song.id, to: trip.id)
        try await marfa.link(song.id, to: album)
        func cover() -> String? {
            if case .album(let lender, _)? = marfa.details.row(for: song).card?.cover { lender } else { nil }
        }
        #expect(await eventually { marfa.front(of: trip) == song.id && cover() == album })

        let newer = try await marfa.make("core.note", "Newer")
        try await marfa.link(newer, to: trip.id)
        try marfa.refuse(.links)
        var reads = 0
        marfa.details.beforeKeepingMore = { reads += 1 }
        try await updates.everything()
        try await reach {
            _ = (marfa.card(of: trip), cover())
            return reads > 0
        }
        #expect(marfa.front(of: trip) == song.id)
        #expect(cover() == album)

        try marfa.refuse(.nothing)
        try await updates.everything()
        #expect(await eventually { marfa.front(of: trip) == newer })
        await marfa.close()
    }

    private final class Fill { var isRunning = true }

    @Test func aListHoldsBackTheRefusalOfACopyThatDownloads() async throws {
        let marfa = try await CardCopy()
        _ = try await marfa.make("core.note", "Note")
        let fill = Fill()
        let listing = LiveListing(
            copy: marfa.copy, place: .allItems, query: ItemQuery(), details: marfa.details,
            isFilling: { fill.isRunning })
        #expect(await eventually { listing.count == 1 })

        try marfa.refuse(.everything)
        await listing.refresh()
        #expect(listing.error == nil)
        #expect(listing.count == 1)

        fill.isRunning = false
        #expect(listing.error as? DataError == .notHereYet)
        await marfa.close()
    }

    /// A card whose read is held at a gate, following only the updates the test sends, so a change lands mid-read.
    private static func held() async throws -> (CardCopy, SentUpdates, Gate) {
        let updates = SentUpdates()
        let marfa = try await CardCopy(updates: updates)
        let gate = Gate()
        marfa.details.beforeKeepingMore = { await gate.wait() }
        return (marfa, updates, gate)
    }

    @Test func aFrontMemberThatChangesWhileItsCollectionIsReadIsReadAgain() async throws {
        let (marfa, updates, gate) = try await Self.held()
        let trip = try await marfa.item(marfa.make(RowDetails.collectionType, "Trip"))
        let note = try await marfa.make("core.note", "Before")
        try await marfa.link(note, to: trip.id)
        try await reach {
            _ = marfa.details.row(for: trip)
            return gate.arrivals == 1
        }

        let version = try await marfa.item(note).version
        _ = try await marfa.copy.items.update(note, Edit(properties: ["title": .string("After")], baseVersion: version))
        try await updates.changed([note])
        gate.open()
        #expect(
            await eventually {
                guard case .first(let front)? = marfa.card(of: trip) else { return false }
                return front.title == "After"
            })
        // The change reads the card again, and once more when what holds the note is found only after that.
        #expect(
            !(await eventually(timeout: .milliseconds(100)) {
                _ = marfa.details.row(for: trip)
                return gate.arrivals > 3
            }))
        await marfa.close()
    }
}
