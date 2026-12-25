import BrowserCore
import Foundation
import Marfa
import MarfaTesting
import Synchronization
import TestSupport
import Testing

@testable import MarfaConnection

/// Reading collections by the edges between them, from the copy or from the Marfa's pages, and the Bin's setting.
@MainActor
struct CollectionReadingTests {
    private nonisolated static func items(_ ids: [String]) -> [Item] { ids.map { Fixtures.item($0, title: $0) } }

    private func paged(
        _ copy: WorkingCopy, reader: @escaping PagedListing.Reader
    ) -> PagedListing {
        PagedListing(
            copy: copy, query: ItemQuery(), details: RowDetails(copy: copy, sources: SourceNames(load: nil)),
            following: .items, reader: reader)
    }

    @Test func aListingWhoseFilterTheCopyRefusesReadsTheMarfasPagesInstead() async throws {
        let fake = Fixtures.fake(Self.items(["a", "b"]))
        let refusing = paged(fake.copy) { _, _ in
            throw MarfaError.invalid(message: "The copy does not hold parent-of whole.")
        }
        var madeFallback = 0
        let listing = CopyOrServerListing(first: refusing) { _ in
            madeFallback += 1
            return self.paged(fake.copy) { _, _ in ItemPage(items: Self.items(["x", "y", "z"])) }
        }

        #expect(await eventually { listing.count == 3 && listing.error == nil })
        #expect(listing.id(at: 0) == "x")
        #expect(listing.readsTheMarfa)
        #expect(madeFallback == 1)
    }

    @Test func aListingTheCopyAnswersNeverAsksTheMarfa() async throws {
        let fake = Fixtures.fake(Self.items(["a", "b"]))
        let answering = paged(fake.copy) { _, _ in ItemPage(items: Self.items(["a", "b"])) }
        var madeFallback = 0
        let listing = CopyOrServerListing(first: answering) { _ in
            madeFallback += 1
            return self.paged(fake.copy) { _, _ in ItemPage(items: []) }
        }

        // A refused filter is the only way to the fallback, and the copy's read has landed with none.
        #expect(await eventually { listing.count == 2 && !listing.isLoading })
        #expect(!listing.readsTheMarfa)
        #expect(madeFallback == 0)
    }

    @Test func aFailureThatIsNotARefusedFilterStaysOnTheCopy() async throws {
        let fake = Fixtures.fake(Self.items(["a"]))
        let offline = paged(fake.copy) { _, _ in throw MarfaError.noConnection(message: "Offline.") }
        var madeFallback = 0
        let listing = CopyOrServerListing(first: offline) { _ in
            madeFallback += 1
            return self.paged(fake.copy) { _, _ in ItemPage(items: []) }
        }

        #expect(await eventually { listing.error != nil })
        #expect(!listing.readsTheMarfa)
        #expect(madeFallback == 0)
    }

    @Test func aChangeOfQueryReachesTheListingThatReads() async throws {
        let fake = Fixtures.fake(Self.items(["a"]))
        let refusing = paged(fake.copy) { _, _ in throw MarfaError.invalid(message: "No.") }
        let fallback = paged(fake.copy) { _, _ in ItemPage(items: []) }
        let listing = CopyOrServerListing(first: refusing) { _ in fallback }
        #expect(await eventually { listing.readsTheMarfa })

        var changed = ItemQuery()
        changed.filters.tags = ["trip"]
        listing.change(to: changed)
        #expect(listing.query == changed)
        #expect(fallback.query == changed)
    }

    @Test func whileTheMarfaCannotBeReachedTheReadSaysWhyAndTryAgainAsksTheMarfaAgain() async throws {
        let fake = Fixtures.fake(Self.items(["a"]))
        let refusing = paged(fake.copy) { _, _ in throw MarfaError.invalid(message: "No.") }
        let marfaReads = Mutex(0)
        let listing = CopyOrServerListing(first: refusing) { _ in
            self.paged(fake.copy) { _, _ in
                marfaReads.withLock { $0 += 1 }
                throw MarfaError.noConnection(message: "Offline.")
            }
        }

        #expect(await eventually { listing.readsTheMarfa && listing.error != nil })
        #expect(listing.count == 0)
        // The copy's opening update reads once more; the count starts after it.
        #expect(await eventually { marfaReads.withLock { $0 } == 2 && !listing.isLoading })
        let before = marfaReads.withLock { $0 }

        await listing.refresh()
        #expect(marfaReads.withLock { $0 } > before, "Try Again asks the Marfa again.")
        #expect(listing.error != nil)
    }

    @Test func theMarfasPagesReadAgainOnceForARunOfChangesInTheCopy() async throws {
        let fake = Fixtures.fake(Self.items(["a"]))
        let reads = Mutex(0)
        let held = Mutex(Self.items(["x"]))
        let listing = PagedListing(
            copy: fake.copy, query: ItemQuery(), details: RowDetails(copy: fake.copy, sources: SourceNames(load: nil)),
            following: .items, settle: .milliseconds(40)
        ) { _, _ in
            reads.withLock { $0 += 1 }
            return ItemPage(items: held.withLock { $0 })
        }
        #expect(await eventually { listing.count == 1 })
        // The copy's opening update reads once more; the count starts after it.
        #expect(await eventually { reads.withLock { $0 } == 2 && !listing.isLoading })
        let first = reads.withLock { $0 }

        held.withLock { $0 = Self.items(["x", "y"]) }
        for _ in 0..<5 {
            fake.sendUpdate(
                CopyUpdate(reread: .parts(.init(rows: ChangedRows(items: ["a"]))), connection: .following))
        }
        #expect(await eventually { listing.count == 2 }, "What changed arrives.")
        // A read that came too late would show before this ends, which counts only the time the wait had its turns.
        #expect(!(await eventually(timeout: .milliseconds(200)) { reads.withLock { $0 } > first + 1 }))
        #expect(reads.withLock { $0 } == first + 1, "Five changes in a run read the Marfa once.")

        fake.sendUpdate(CopyUpdate(reread: .parts(.init(queue: true)), connection: .following))
        #expect(!(await eventually(timeout: .milliseconds(200)) { reads.withLock { $0 } > first + 1 }))
        #expect(reads.withLock { $0 } == first + 1, "A change to the queue alone reads nothing.")
    }

    @Test func onlyAFilterWithAnEdgeIntoTheItemNeedsTheFallback() {
        #expect(MarfaData.needsServerFallback("backref[parent-of] eq \"c1\""))
        #expect(MarfaData.needsServerFallback("type eq \"core.note\" AND backref[parent-of] eq \"c1\""))
        #expect(MarfaData.needsServerFallback("(tags contains \"a\" OR backref[parent-of] eq \"c1\")"))
        #expect(!MarfaData.needsServerFallback("edge[in-collection] eq \"c1\""))
        #expect(!MarfaData.needsServerFallback(nil))
        #expect(!MarfaData.needsServerFallback("not a filter"))
    }

    @Test func theSourceWrapsOnlyAQueryWithAnEdgeIntoTheItem() {
        let fake = Fixtures.fake(Self.items(["a"]))
        let data = MarfaData(copy: fake.copy, keeper: RecordingKeeper(copy: fake.copy))
        var nested = ItemQuery()
        nested.filters.filter = "backref[parent-of] eq \"c1\""
        #expect(data.listing(for: nested) is CopyOrServerListing)

        var members = ItemQuery()
        members.filters.filter = "edge[in-collection] eq \"c1\""
        #expect(data.listing(for: members) is LiveListing)
    }

    @Test func theCopyItselfAnswersOrRefusesAnEdgeIntoTheItemAndTheListingShowsEitherWay() async throws {
        let fake = Fixtures.fake(Self.items(["a", "b"]))
        let data = MarfaData(copy: fake.copy, keeper: RecordingKeeper(copy: fake.copy))
        var nested = ItemQuery()
        nested.filters.filter = "backref[parent-of] eq \"a\""
        let listing = data.listing(for: nested)
        // The fake copy holds no edges, so either it answers with no item or it refuses and the listing, with no Marfa
        // to ask, says why. It never hangs.
        #expect(await eventually { (!listing.isLoading && listing.count == 0) || listing.error != nil })
    }

    // MARK: The Bin's setting

    @Test func theBinsSettingIsReadFromTheMarfasSettings() {
        #expect(CopyServerItems.retentionDays(in: [("trash_retention_days", .integer(30))]) == 30)
        #expect(CopyServerItems.retentionDays(in: [("trash_retention_days", .integer(0))]) == 0)
        #expect(
            CopyServerItems.retentionDays(in: [("other", .integer(9)), ("trash_retention_days", .number(45))]) == 45)
        #expect(CopyServerItems.retentionDays(in: [("trash_retention_days", .string("60"))]) == nil)
        #expect(CopyServerItems.retentionDays(in: [("trash_retention_days", .integer(-1))]) == nil)
        #expect(CopyServerItems.retentionDays(in: [("trash_retention_days", .number(1.5))]) == nil)
        #expect(CopyServerItems.retentionDays(in: []) == nil)
    }

    @Test func theBackendGivesTheSettingOrNothingWhenItCannotBeRead() async throws {
        let address = try #require(URL(string: "https://marfa.example"))
        let fake = Fixtures.fake([])
        let data = MarfaData(copy: fake.copy, keeper: RecordingKeeper(copy: fake.copy))
        let server = ScriptedServer()
        let backend = MarfaShellBackend(
            instanceID: "i", address: address, data: data, server: server)
        server.retention = 45
        #expect(await backend.binRetentionDays() == 45)
        server.retention = nil
        #expect(await backend.binRetentionDays() == nil)

        let noServer = MarfaShellBackend(instanceID: "i", address: address, data: data)
        #expect(await noServer.binRetentionDays() == nil, "A copy with no Marfa cannot read the setting.")
    }

    @Test func theBackendGivesTheDatesTheMarfaDoesAndThrowsWhereItGivesNone() async throws {
        let address = try #require(URL(string: "https://marfa.example"))
        let fake = Fixtures.fake([])
        let data = MarfaData(copy: fake.copy, keeper: RecordingKeeper(copy: fake.copy))
        let server = ScriptedServer()
        let backend = MarfaShellBackend(instanceID: "i", address: address, data: data, server: server)
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        server.deletionDates = .success(["a": date, "other": date])
        #expect(try await backend.binDeletionDates(of: ["a", "b"]) == ["a": date])

        let refusal = MarfaError.forbidden(code: "forbidden", message: "The key may not purge.", server: nil)
        server.deletionDates = .failure(refusal)
        await #expect(throws: refusal) { try await backend.binDeletionDates(of: ["a"]) }

        let noServer = MarfaShellBackend(instanceID: "i", address: address, data: data)
        await #expect(throws: MarfaError.self) { try await noServer.binDeletionDates(of: ["a"]) }
    }
}

/// Collections read by the edges between them, and the Bin's setting, on a real Marfa named by the environment.
///
/// It only reads.
@Suite(.enabled(if: Live.isConfigured), .serialized)
@MainActor
struct LiveCollectionReadingTests {
    /// What `filters` select, as the Marfa's pages give them, read to the last page.
    private func fromTheMarfa(_ filters: ListFilters, on server: Server) async throws -> Set<String> {
        var ids: Set<String> = []
        var cursor: String?
        repeat {
            let page = try await MarfaData.page(of: filters, sort: nil, from: cursor, on: server)
            ids.formUnion(page.items.map(\.id))
            cursor = page.next
        } while cursor != nil
        return ids
    }

    @Test func eachCollectionsNestedOnesAreTheSameFromTheCopyAndFromTheMarfa() async throws {
        let live = try #require(Live())
        let folder = try Live.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let (copy, _, _) = try await live.backend(in: folder, filling: ["core.collection"])
        let server = try Server(url: live.url, key: live.key)
        let collections = try await fromTheMarfa(ListFilters(types: ["core.collection"]), on: server)
        #expect(!collections.isEmpty)
        for parent in collections.sorted().prefix(5) {
            let nested = ListFilters(types: ["core.collection"], filter: "backref[parent-of] eq \"\(parent)\"")
            let marfa = try await fromTheMarfa(nested, on: server)
            do {
                let held = try await copy.items.list(nested)
                #expect(Set(held.rows.map(\.id)) == marfa, "The copy answered the edge into the item.")
            } catch MarfaError.invalid {
                // The copy does not hold parent-of whole, which is when the listing reads the Marfa's pages instead.
            }
        }
    }

    @Test func theBinsSettingIsRead() async throws {
        let live = try #require(Live())
        let folder = try Live.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let (_, backend, _) = try await live.backend(in: folder)
        let days = try #require(await backend.binRetentionDays())
        #expect(days >= 0)
    }
}
