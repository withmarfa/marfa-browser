import BrowserCore
import Foundation
import Marfa
import MarfaTesting
import Testing

@testable import MarfaConnection

@MainActor
struct MarfaDataTests {
    @Test func aRowTakesItsFieldsFromTheItem() {
        let item = Item(
            id: "item-1", type: "core.note", properties: [:], state: .active, tier: .library, version: 3,
            schemaVersion: 1, source: "marfa", sourceId: nil, occurredAt: "2026-01-02T03:04:05Z",
            createdAt: "2026-01-02T03:04:05Z", updatedAt: "2026-01-03T03:04:05Z", tags: [], title: "A note")
        let row = LiveListing.row(item)
        #expect(row.id == "item-1")
        #expect(row.title == "A note")
        #expect(row.type == "core.note")
        #expect(row.updated > row.created)
    }

    @Test func aSaveThatIsNotBuiltThrowsSoTheTextStaysWithTheCaller() async {
        let document = UnbuiltDocument(id: "item-1")
        await #expect(throws: DocumentNotBuilt.self) {
            _ = try await document.save(DocumentEdit(body: "text"), readAt: 1)
        }
    }

    @Test func aListingKeepsTheQueryItWasMadeWith() async {
        let data = MarfaData(copy: WorkingCopy.fake().copy)
        let query = ItemQuery(filters: ListFilters(), sort: Sort(field: .updatedAt, direction: .descending))
        let listing = data.listing(for: query)
        #expect(listing.query == query)
        listing.change(to: ItemQuery())
        #expect(listing.query == ItemQuery())
    }
}
