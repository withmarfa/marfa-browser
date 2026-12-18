import BrowserCore
import Foundation
import Marfa
import MarfaTesting
import TestSupport
import Testing

@testable import MarfaConnection

/// How the details store keeps a row's card while it fills, overflows and follows a catalog change.
@MainActor
struct RowDetailsTests {
    private let items = ["a", "b", "c", "d"].map { Fixtures.item($0, title: $0.uppercased(), body: "Text of \($0)") }

    private func hasText(_ details: RowDetails, _ item: Item) -> Bool {
        details.row(for: item).card?.text?.isEmpty == false
    }

    @Test func aFullStoreLetsGoOfTheRowsAskedForLeastRecently() async throws {
        let details = RowDetails(copy: Fixtures.fake(items).copy, sources: SourceNames(load: nil), held: 3)
        #expect(await eventually { items.prefix(3).allSatisfy { hasText(details, $0) } })
        #expect(await eventually { hasText(details, items[3]) })
        #expect(details.row(for: items[2]).card != nil)
        #expect(details.row(for: items[1]).card != nil)
        #expect(details.row(for: items[0]).card == nil)
    }

    @Test func aCatalogChangeKeepsEachCardUntilItsNewDetailsLand() async throws {
        let details = RowDetails(copy: Fixtures.fake(items).copy, sources: SourceNames(load: nil))
        #expect(await eventually { hasText(details, items[0]) })
        details.catalogChanged()
        #expect(hasText(details, items[0]))
    }

    @Test func aRowNotDrawnAsACardHasNoTextCleanedForIt() async throws {
        let details = RowDetails(copy: Fixtures.fake(items).copy, sources: SourceNames(load: nil))
        let item = items[0]
        #expect(await eventually { details.row(for: item, card: false).card != nil })
        #expect(details.row(for: item, card: false).card?.text == nil)
        #expect(await eventually { details.row(for: item).card?.text == [CardBlock(.paragraph, "Text of a")] })
    }

    @Test func anItemWithNoTextHasAnEmptyCardTextAtOnce() async throws {
        let bare = Fixtures.item("e", title: "E")
        let details = RowDetails(copy: Fixtures.fake([bare]).copy, sources: SourceNames(load: nil))
        #expect(await eventually { details.row(for: bare, card: false).card?.text == [] })
    }
}
