import BrowserCore
import Foundation
import Marfa
import MarfaTesting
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
        let listing = CopyOrServerListing(first: refusing) {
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
        let listing = CopyOrServerListing(first: answering) {
            madeFallback += 1
            return self.paged(fake.copy) { _, _ in ItemPage(items: []) }
        }

        #expect(await eventually { listing.count == 2 })
        try await Task.sleep(for: .milliseconds(50))
        #expect(!listing.readsTheMarfa)
        #expect(madeFallback == 0)
    }

    @Test func aFailureThatIsNotARefusedFilterStaysOnTheCopy() async throws {
        let fake = Fixtures.fake(Self.items(["a"]))
        let offline = paged(fake.copy) { _, _ in throw MarfaError.noConnection(message: "Offline.") }
        var madeFallback = 0
        let listing = CopyOrServerListing(first: offline) {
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
        let listing = CopyOrServerListing(first: refusing) { fallback }
        #expect(await eventually { listing.readsTheMarfa })

        var changed = ItemQuery()
        changed.filters.tags = ["trip"]
        listing.change(to: changed)
        #expect(listing.query == changed)
        #expect(fallback.query == changed)
    }

    @Test func onlyAFilterWithAnEdgeIntoTheItemNeedsTheFallback() {
        #expect(MarfaData.needsServerFallback("backref[parent-of] not_exists"))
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
        var top = ItemQuery()
        top.filters.filter = "backref[parent-of] not_exists"
        let listing = data.listing(for: top)
        // The fake copy holds no edges, so either it answers with both items or it refuses and the listing, with no
        // Marfa to ask, says why. It never hangs.
        #expect(await eventually { listing.count == 2 || listing.error != nil })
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
}
