import Foundation
import Testing

@testable import MarfaConnection

struct PageTitleTests {
    @Test func theTitleIsReadWithItsEntitiesAndItsSpacesTidied() {
        let html = """
            <!doctype html><HTML><head><meta charset="utf-8">
            <Title data-x="1">
              Fish &amp; Chips &#8211; the &quot;best&quot; in&nbsp;Lisbon &#x2014; caf&eacute;
            </TITLE></head><body><title>Not this</title></body></html>
            """
        #expect(PageTitle.title(in: html) == "Fish & Chips – the \"best\" in Lisbon — café")
    }

    @Test func aPageWithNoTitleOrAnEmptyOneHasNone() {
        #expect(PageTitle.title(in: "<html><head></head><body>Hi</body></html>") == nil)
        #expect(PageTitle.title(in: "<title>  \n </title>") == nil)
        #expect(PageTitle.title(in: "<title>Never closed") == nil)
        #expect(PageTitle.title(in: "<titles>No</titles>") == nil)
    }

    @Test func aVeryLongTitleIsCut() throws {
        let title = try #require(PageTitle.title(in: "<title>\(String(repeating: "a", count: 1_000))</title>"))
        #expect(title.count == PageTitle.longest)
    }

    @Test func aPageThatCannotBeReachedHasNoTitle() async throws {
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let closed = try #require(URL(string: "http://127.0.0.1:9/"))
        #expect(await PageTitle.read(closed, session: session) == nil)
    }
}
