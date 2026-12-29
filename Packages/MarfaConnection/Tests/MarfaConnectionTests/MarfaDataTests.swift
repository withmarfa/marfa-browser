import BrowserCore
import Foundation
import Marfa
import MarfaTesting
import Synchronization
import TestSupport
import Testing

@testable import MarfaConnection

/// How many items the copy was asked to name, which is how many rows were read for display.
private final class NamedItems: Sendable {
    private let ids = Mutex<[String]>([])

    var count: Int { ids.withLock { $0.count } }
    var all: [String] { ids.withLock { $0 } }

    func answer(_ input: ItemDisplayInput) -> ItemDisplay {
        ids.withLock { $0.append(input.id ?? "") }
        let title = input.properties["title"]?.string
        return ItemDisplay(name: title.map { "Name: \($0)" }, preview: title.map { "Preview of \($0)" })
    }
}

@MainActor
struct MarfaDataTests {
    private func data(_ items: [Item], named: NamedItems = NamedItems()) -> (MarfaData, FakeCopy, NamedItems) {
        let fake = Fixtures.fake(items, displays: { named.answer($0) })
        return (MarfaData(copy: fake.copy, keeper: RecordingKeeper(copy: fake.copy)), fake, named)
    }

    /// Details that read a row again only at once, for a test of what is read.
    ///
    /// The fake copy cannot count, so without this a row is read again a second after its first read, for its failed
    /// count.
    private func detailsThatOnlyReadAtOnce(_ fake: FakeCopy) -> RowDetails {
        RowDetails(
            copy: fake.copy, sources: SourceNames(load: nil),
            rest: { _ in try? await Task.sleep(for: .seconds(86_400)) })
    }

    @Test func aRowTakesItsFieldsFromTheItemAndItsNameFromTheCopy() async throws {
        let (data, _, _) = data([Fixtures.item("a", title: "A note", tags: [], source: "device")])
        let listing = data.listing(for: ItemQuery())
        #expect(await eventually { listing.count == 1 })
        listing.prefetch(0..<1)
        #expect(await eventually { listing.row(at: 0)?.title == "Name: A note" })
        let row = try #require(listing.row(at: 0))
        #expect(row.id == "a")
        #expect(row.type == "core.note")
        #expect(row.tier == .library)
        #expect(row.state == .active)
        #expect(row.sourceName == "device")
        #expect(row.updated > row.created)
        #expect(row.hasThumbnail == false)
        #expect(row.childCount == nil)
        #expect(row.preview == "Preview of A note")
    }

    @Test func aRowWithAThumbnailFieldSaysSo() async throws {
        let withCover = Fixtures.item("a", title: "Pic", extra: ["cover": .string("blob-1")])
        let (data, _, _) = data([withCover, Fixtures.item("b", title: "Plain")])
        let listing = data.listing(for: ItemQuery(sort: Sort(field: .property(name: "title"), direction: .ascending)))
        #expect(await eventually { listing.count == 2 })
        listing.prefetch(0..<2)
        #expect(await eventually { listing.row(at: 0)?.hasThumbnail == true })
        #expect(listing.row(at: 1)?.hasThumbnail == false)
    }

    @Test func aListingKeepsTheQueryItWasMadeWithAndChangesIt() async throws {
        let (data, _, _) = data([Fixtures.item("a", title: "A"), Fixtures.item("b", title: "B")])
        let query = ItemQuery(sort: Sort(field: .property(name: "title"), direction: .ascending))
        let listing = data.listing(for: query)
        #expect(listing.query == query)
        #expect(await eventually { listing.count == 2 })
        #expect(listing.id(at: 0) == "a")

        listing.change(to: ItemQuery(sort: Sort(field: .property(name: "title"), direction: .descending)))
        #expect(await eventually { listing.id(at: 0) == "b" })
    }

    @Test func aTagPlaceListsTheItemsWithThatTag() async throws {
        let (data, _, _) = data([
            Fixtures.item("a", title: "A", tags: ["work"]), Fixtures.item("b", title: "B", tags: ["home"]),
        ])
        let listing = data.listing(for: .tag("work"))
        #expect(await eventually { listing.count == 1 })
        #expect(listing.id(at: 0) == "a")
    }

    @Test func aTierPlaceListsOnlyThatTier() async throws {
        let (data, _, _) = data([
            Fixtures.item("a", title: "A", tier: .library), Fixtures.item("b", title: "B", tier: .feed),
        ])
        let library = data.listing(for: .library)
        let feed = data.listing(for: .feed)
        #expect(await eventually { library.count == 1 && feed.count == 1 })
        #expect(library.id(at: 0) == "a")
        #expect(feed.id(at: 0) == "b")
    }

    @Test func theStatesOfAQueryChooseActiveArchivedOrBothItems() async throws {
        let (data, _, _) = data([
            Fixtures.item("a", title: "A"), Fixtures.item("b", title: "B", state: .archived),
        ])
        let hidden = data.listing(for: ItemQuery())
        let shown = data.listing(for: ItemQuery(filters: ListFilters(states: [.active, .archived])))
        let only = data.listing(for: ItemQuery(filters: ListFilters(states: [.archived])))
        #expect(await eventually { hidden.count == 1 && shown.count == 2 && only.count == 1 })
        #expect(hidden.id(at: 0) == "a")
        #expect(only.id(at: 0) == "b")
    }

    @Test func aTypePlaceListsOnlyThatType() async throws {
        let (data, _, _) = data([Fixtures.item("a", title: "A")])
        let notes = data.listing(for: .type("core.note"))
        #expect(await eventually { notes.count == 1 })
        let other = data.listing(for: .type("core.task"))
        // The list has read its answer, which is no item: the copy knows no such type.
        #expect(await eventually { !other.isLoading })
        #expect(other.count == 0)
    }

    @Test func aCollectionPlaceAsksForItsMembersByTheMembershipEdge() throws {
        let reading = try PlaceReading.reading(of: .collection("col-1"), narrowedBy: ListFilters())
        guard case .items(let filters) = reading else {
            Issue.record("The collection reads as \(reading).")
            return
        }
        let text = try #require(filters.filter)
        #expect(text.contains("in-collection"))
        #expect(text.contains("col-1"))
    }

    @Test func aCollectionKeepsTheNarrowingThePersonAdded() throws {
        let narrowing = ListFilters(tags: ["work"], filter: nil)
        let reading = try PlaceReading.reading(of: .collection("col-1"), narrowedBy: narrowing)
        guard case .items(let filters) = reading else {
            Issue.record("The collection reads as \(reading).")
            return
        }
        #expect(filters.tags == ["work"])
    }

    @Test func eachPlaceFixesWhatItIsAbout() throws {
        #expect(
            try PlaceReading.reading(of: .library, narrowedBy: ListFilters(tier: .feed))
                == .items(ListFilters(tier: .library)))
        #expect(
            try PlaceReading.reading(of: .type("core.note"), narrowedBy: ListFilters())
                == .items(ListFilters(types: ["core.note"])))
        #expect(try PlaceReading.reading(of: .view("v1"), narrowedBy: ListFilters()) == .none)
        #expect(try PlaceReading.reading(of: .bin, narrowedBy: ListFilters()) == .bin)
        #expect(try PlaceReading.reading(of: .yourMarfa(.overview), narrowedBy: ListFilters()) == .none)
    }

    @Test func theBinSaysItNeedsTheMarfaWhenOffline() {
        let offline = MarfaError.network(message: "offline")
        #expect(MarfaData.binError(offline) as? DataError == .binNeedsMarfa)
        #expect(MarfaData.binError(MarfaError.noServer(message: "none")) as? DataError == .binNeedsMarfa)
        #expect(MarfaData.binError(MarfaError.noConnection(message: "no route")) as? DataError == .binNeedsMarfa)
    }

    @Test func aListThatIsNotFilledYetSaysItIsNotHereYet() {
        let error = MarfaError.hydrationIncomplete(message: "still filling")
        #expect(DataError.shown(error) as? DataError == .notHereYet)
    }

    @Test func aFilterThatCannotBeMadeIsReportedNotThrown() async throws {
        let (data, _, _) = data([Fixtures.item("a")])
        let narrowing = ListFilters(filter: "this is not a filter")
        let listing = data.listing(for: .collection("col-1"), narrowedBy: ItemQuery(filters: narrowing))
        #expect(listing.count == 0)
        #expect(listing.error != nil)
    }

    @Test func aListingWhoseFilterCannotBeMadeRecoversWhenTheNarrowingChanges() async throws {
        let (data, _, _) = data([Fixtures.item("a")])
        let listing = data.listing(
            for: .collection("col-1"), narrowedBy: ItemQuery(filters: ListFilters(filter: "this is not a filter")))
        #expect(listing.error != nil)
        listing.change(to: ItemQuery())
        #expect(listing.error == nil)
        #expect(listing.query == ItemQuery())
    }

    // MARK: Long lists

    @Test func aListOfFiftyThousandItemsShowsItsFirstScreenWithoutReadingTheRest() async throws {
        let items = (0..<50_000).map { Fixtures.item(String(format: "item-%05d", $0), title: "Item \($0)") }
        let (data, _, named) = data(items)
        let listing = data.listing(for: ItemQuery(sort: Sort(field: .createdAt, direction: .ascending)))

        #expect(await eventually(timeout: .seconds(60)) { listing.count == 50_000 })
        listing.prefetch(0..<30)
        #expect(await eventually { listing.row(at: 0)?.title?.hasPrefix("Name:") == true })
        #expect(listing.id(at: 49_999) != nil)
        // The first batch has been read. A read of more would follow at once, so it would show in this window.
        #expect(!(await eventually(timeout: .milliseconds(300)) { named.count > RowDetails.batch }))

        #expect(named.count > 0)
        #expect(named.count <= RowDetails.batch)
        #expect(named.all.allSatisfy { Int($0.dropFirst(5)) ?? Int.max < 200 })
    }

    @Test func anEditOutsideTheWindowReadsNoVisibleRowAgainAndAnEditInsideUpdatesItsRow() async throws {
        let items = (0..<300).map { Fixtures.item(String(format: "item-%03d", $0), title: "Item \($0)") }
        let (_, fake, named) = data(items)
        let listing = LiveListing(
            copy: fake.copy, place: .allItems,
            query: ItemQuery(sort: Sort(field: .createdAt, direction: .ascending)),
            details: detailsThatOnlyReadAtOnce(fake))
        #expect(await eventually { listing.count == 300 })
        listing.prefetch(0..<20)
        #expect(
            await eventually {
                (0..<20).allSatisfy { listing.row(at: $0)?.title == "Name: Item \($0)" }
            })
        // The list may still be reading rows past the screen, so the test counts only the two edited items' reads.
        let readsOfThree = named.all.count { $0 == "item-003" }

        _ = try await fake.copy.items.update(
            "item-290", Edit(properties: ["title": .string("Far away")], baseVersion: 1))
        _ = try await fake.copy.items.update(
            "item-003", Edit(properties: ["title": .string("Changed here")], baseVersion: 1))

        // The listing hears the edits in the order they were made, so it has heard the first when it shows the second.
        #expect(await eventually { listing.row(at: 3)?.title == "Name: Changed here" })
        #expect(named.all.count { $0 == "item-003" } == readsOfThree + 1, "Only the row that changed was read again.")
        for index in 0..<20 { _ = listing.row(at: index) }
        // A row read again for the edit outside the window would start at once, so it would show in this window.
        #expect(!(await eventually(timeout: .milliseconds(200)) { named.all.contains("item-290") }))
    }

    /// Home left alone while its Marfa syncs: three lists, two of which share their items, with their rows drawn.
    @Test func whileNothingShownChangesNoRowIsReadAgain() async throws {
        let items = (0..<40).flatMap { index -> [Item] in
            let title = String(format: "%02d", index)
            return [
                Fixtures.item("library-\(index)", title: title, tier: .library),
                Fixtures.item("feed-\(index)", title: title, tier: .feed),
            ]
        }
        let (_, fake, _) = data(items)
        let details = detailsThatOnlyReadAtOnce(fake)
        let byTitle = ItemQuery(sort: Sort(field: .property(name: "title"), direction: .ascending))
        let lists = [Place.library, .feed, .allItems].map {
            LiveListing(copy: fake.copy, place: $0, query: byTitle, details: details)
        }
        for list in lists { list.prefetch(0..<5) }
        let shown = Set((0..<5).flatMap { ["library-\($0)", "feed-\($0)"] })
        func reads() -> Int {
            for list in lists { for index in 0..<5 { _ = list.row(at: index) } }
            return details.itemsRead
        }
        func change(_ ids: [String], edges: [String] = []) {
            fake.sendUpdate(
                CopyUpdate(
                    reread: .parts(.init(rows: ChangedRows(items: ids, edges: edges))), connection: .following))
        }
        #expect(await eventually { reads() == shown.count })

        change(["library-30"])
        change(["feed-31", "library-32"], edges: ["e-1"])
        // The updates are heard in order, so the two before it have been heard once this one has its row read.
        change(["feed-1", "library-33"], edges: ["e-2"])
        #expect(await eventually { reads() > shown.count })
        #expect(!(await eventually(timeout: .milliseconds(200)) { reads() > shown.count + 1 }))

        _ = try await fake.copy.items.update("library-2", Edit(properties: ["body": .string("New")], baseVersion: 1))
        #expect(await eventually { reads() > shown.count + 1 })
    }

    @Test func aSourceShowsItsNameOnceTheConnectionComesBackAfterAFailedRead() async throws {
        // A copy's own opening update can say the Marfa is reachable, which would read the names again.
        let updates = SentUpdates()
        let reads = Mutex(0)
        let sources = SourceNames {
            let attempt = reads.withLock { count in
                count += 1
                return count
            }
            guard attempt > 1 else { throw MarfaError.network(message: "Offline.") }
            return [ItemSource(code: "readwise", name: "Readwise", nameOrigin: .app)]
        }
        let details = RowDetails(copy: Fixtures.fake([]).copy, sources: sources, updates: updates)
        let item = Fixtures.item("a", title: "A", source: "readwise")

        #expect(details.row(for: item).sourceName == "readwise")
        #expect(await eventually { reads.withLock { $0 } == 1 && sources.failed })

        // Offline and connecting say nothing about the Marfa being reachable.
        try await updates.changed([], connection: .offline(.network(message: "Offline.")))
        try await updates.changed([], connection: .connecting)
        #expect(reads.withLock { $0 } == 1)
        try await updates.changed([], connection: .following)
        #expect(await eventually { reads.withLock { $0 } == 2 })
        #expect(await eventually { details.row(for: item).sourceName == "Readwise" })

        // A read that answered is not made again.
        try await updates.changed([], connection: .following)
        try await updates.changed([], connection: .needsHydration(nil))
        #expect(await eventually { details.row(for: item).sourceName == "Readwise" })
        #expect(reads.withLock { $0 } == 2)
    }

    @Test func aRowCarriesTheItemsLastActivityApartFromWhenItWasChanged() async throws {
        let (_, fake, _) = data([])
        var item = Fixtures.item("c", title: "Planning", updated: "2026-01-03T03:04:05Z")
        item.lastActivityAt = "2026-02-04T05:06:07.250Z"
        let row = RowDetails(copy: fake.copy, sources: SourceNames(load: nil)).row(for: item)
        #expect(row.updated == ItemDate.parse("2026-01-03T03:04:05Z")?.date)
        #expect(row.lastActivity == ItemDate.parse("2026-02-04T05:06:07.250Z")?.date)
    }

    // MARK: Paged sources

    /// Pages of `total` items, `size` at a time, that tell each read as it starts.
    private final class Pages: Sendable {
        private let total: Int
        private let size: Int
        private let started = Mutex<[String?]>([])
        private let continuation: AsyncStream<String?>.Continuation
        /// The cursor of each read as it starts, `nil` for a read from the first page.
        let reads: AsyncStream<String?>

        init(_ total: Int, size: Int) {
            self.total = total
            self.size = size
            (reads, continuation) = AsyncStream.makeStream(of: String?.self)
        }

        /// The cursors of the reads started so far.
        var cursors: [String?] { started.withLock { $0 } }

        @Sendable func read(_ query: ItemQuery, _ cursor: String?) async throws -> ItemPage {
            started.withLock { $0.append(cursor) }
            continuation.yield(cursor)
            let start = cursor.flatMap(Int.init) ?? 0
            let end = min(start + size, total)
            let items = (start..<end).map { Fixtures.item("p-\($0)", title: "P \($0)") }
            return ItemPage(items: items, next: end < total ? String(end) : nil)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aPagedListingReadsTheNextPageOnlyNearTheEnd() async throws {
        let (_, fake, _) = data([])
        let pages = Pages(500, size: 100)
        let listing = PagedListing(
            copy: fake.copy, query: ItemQuery(), details: RowDetails(copy: fake.copy, sources: SourceNames(load: nil)),
            following: .items, reader: pages.read)
        // The copy's opening update reads from the start once more, and the rows asked for next wait for it to land.
        var fromTheStart = 0
        for await cursor in pages.reads where cursor == nil {
            fromTheStart += 1
            if fromTheStart == 2 { break }
        }
        await until { listing.count == 100 && !listing.isLoading }

        // Rows far from the end of the page read nothing.
        listing.prefetch(0..<10)
        #expect(!(await eventually(timeout: .milliseconds(100)) { pages.cursors.count > 2 }))
        #expect(pages.cursors == [nil, nil])

        listing.prefetch(60..<90)
        await until { listing.count == 200 }
        #expect(listing.id(at: 150) == "p-150")
        #expect(pages.cursors == [nil, nil, "100"], "One read of the next page, from where the first ended.")
    }

    @Test func aPagedListingThatCannotReadShowsWhy() async throws {
        let (_, fake, _) = data([])
        let listing = PagedListing(
            copy: fake.copy, query: ItemQuery(), details: RowDetails(copy: fake.copy, sources: SourceNames(load: nil)),
            following: .bin, showing: MarfaData.binError
        ) { _, _ in throw MarfaError.network(message: "offline") }
        #expect(await eventually { listing.error != nil })
        #expect(listing.error as? DataError == .binNeedsMarfa)
        #expect(listing.count == 0)
    }

    @Test func theBinsListReadsAgainOnlyForChangesThatCanMoveTheBinAndOnceForARun() async throws {
        let (_, fake, _) = data([Fixtures.item("a", title: "A")])
        let reads = Mutex(0)
        let listing = PagedListing(
            copy: fake.copy, query: ItemQuery(), details: RowDetails(copy: fake.copy, sources: SourceNames(load: nil)),
            following: .bin, settle: .milliseconds(40)
        ) { _, _ in
            reads.withLock { $0 += 1 }
            return ItemPage(items: [Fixtures.item("x", title: "X", state: .trashed)])
        }
        #expect(await eventually { listing.count == 1 })
        // The copy's opening update reads once more; the count starts after it.
        #expect(await eventually { reads.withLock { $0 } == 2 && !listing.isLoading })
        let first = reads.withLock { $0 }

        // An edit to an item out of the Bin, as the editor saves it.
        for _ in 0..<5 {
            fake.sendUpdate(
                CopyUpdate(reread: .parts(.init(rows: ChangedRows(items: ["a"]), queue: true)), connection: .following))
        }
        #expect(!(await eventually(timeout: .milliseconds(200)) { reads.withLock { $0 } > first }))

        // A run of changes to a row the Bin shows, as an empty of the Bin makes.
        for _ in 0..<5 {
            fake.sendUpdate(
                CopyUpdate(reread: .parts(.init(rows: ChangedRows(removedItems: ["x"]))), connection: .following))
        }
        #expect(await eventually { reads.withLock { $0 } == first + 1 })
        #expect(!(await eventually(timeout: .milliseconds(200)) { reads.withLock { $0 } > first + 1 }))

        // A restore by id of an item the copy does not hold changes only the queue.
        _ = try await fake.copy.items.restore("far")
        fake.sendUpdate(CopyUpdate(reread: .parts(.init(queue: true)), connection: .following))
        #expect(await eventually { reads.withLock { $0 } == first + 2 })
    }

    // MARK: When the Marfa is away

    @Test func aCopyWhoseMarfaIsAbsentStillListsAndReads() async throws {
        let (data, fake, _) = data([Fixtures.item("a", title: "A", body: "Body")])
        let status = data.sync
        fake.sendUpdate(CopyUpdate(reread: .everything, connection: .offline(.network(message: "away"))))
        let listing = data.listing(for: ItemQuery())
        #expect(await eventually { listing.count == 1 })
        #expect(try await data.documents.document(for: "a").read()?.body == "Body")
        #expect(await eventually { if case .offline = status.connection { true } else { false } })
    }
}

/// A list that leaves parts out, read from a real copy: the fake copy refuses every filter.
@MainActor
struct PartsListingTests {
    @Test func anItemLeavesTheListWhileItCommentsOnAnotherAndComesBackAfter() async throws {
        let store = FileManager.default.temporaryDirectory.appending(path: "parts-listing-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: store) }
        let copy = try await WorkingCopy.open(store: store)
        let host = try #require(
            try await copy.items.create(Draft(type: "core.note", properties: ["title": "Plan"])).itemId)
        let part = try #require(
            try await copy.items.create(Draft(type: "core.note", properties: ["body": "Ship it"])).itemId)
        let data = MarfaData(copy: copy, keeper: RecordingKeeper(copy: copy))
        let plain = data.listing(for: ItemQuery(filters: ListFilters(filter: "part eq false")))
        let anyOf = data.listing(
            for: ItemQuery(
                filters: ListFilters(filter: #"(type eq "core.note" OR type eq "core.task") AND part eq false"#)))
        #expect(await eventually { plain.count == 2 && anyOf.count == 2 })

        let edge = try #require(try await copy.edges.create(from: part, to: host, type: "comments-on").edgeId)
        #expect(await eventually { plain.count == 1 && anyOf.count == 1 })
        plain.prefetch(0..<1)
        #expect(await eventually { plain.row(at: 0)?.id == host })

        _ = try await copy.edges.delete(edge)
        #expect(await eventually { plain.count == 2 && anyOf.count == 2 })
        #expect(plain.error == nil)
    }
}

/// A list whose filter counts from today, read from a real copy: the fake copy refuses every filter.
@MainActor
struct RelativeDateListingTests {
    @Test func aFilterThatNamesTodayListsWhatIsDueToday() async throws {
        let store = FileManager.default.temporaryDirectory.appending(path: "dates-listing-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: store) }
        let copy = try await WorkingCopy.open(store: store)
        func task(due date: Date) async throws -> String {
            let properties: JSONObject = ["title": "Pay rent", "due_at": .string(ItemDate.day(date))]
            return try #require(try await copy.items.create(Draft(type: "core.task", properties: properties)).itemId)
        }
        let due = try await task(due: .now)
        _ = try await task(due: .now + 10 * 86_400)
        // Yesterday is asked for too, so a midnight during the test changes no answer.
        let listing = MarfaData(copy: copy, keeper: RecordingKeeper(copy: copy)).listing(
            for: ItemQuery(filters: ListFilters(filter: "properties.due_at in [today, today-1]")))
        #expect(await eventually { !listing.isLoading && listing.total == 1 })
        #expect(listing.id(at: 0) == due)
        #expect(listing.error == nil)
    }
}
