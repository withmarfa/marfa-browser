import BrowserCore
import Foundation
import Testing

@testable import ItemLinks

@MainActor
struct ItemLinksTests {
    @Test func aLinkNotUnderstoodIsLeftAlone() throws {
        let hub = NavigationHub()
        let router = ItemLinkRouter(navigation: hub)
        let handled = router.handle(try #require(URL(string: "https://example.com")))
        #expect(!handled)
        #expect(hub.place == .home)
    }
}
