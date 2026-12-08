import BrowserDesign
import Foundation
import Marfa
import Testing

@testable import BrowserShell

struct ExcerptTests {
    @Test func anExcerptMarksOnlyTheMatchesAndShowsATypedTagAsText() {
        let runs = PaletteResults.runs(
            of: SearchExcerpt(html: "write &lt;b&gt;this&lt;/b&gt; in <mark>plan</mark> &amp; more"))
        #expect(runs.map(\.text).joined() == "write <b>this</b> in plan & more")
        #expect(runs.filter(\.isMatch).map(\.text) == ["plan"])
    }

    @Test func anExcerptThatOnlyRepeatsTheTitleSaysNothingMore() {
        let title = "Book club: pick the next book"
        let same = SearchExcerpt(html: "<mark>Book</mark> club: pick the next <mark>book</mark>")
        #expect(!PaletteResults.excerpt(same, saysMoreThan: title))
        #expect(!PaletteResults.excerpt(SearchExcerpt(html: "…pick  the NEXT <mark>book</mark>…"), saysMoreThan: title))
        #expect(PaletteResults.excerpt(SearchExcerpt(html: "the <mark>book</mark> for March"), saysMoreThan: title))
        #expect(PaletteResults.excerpt(same, saysMoreThan: nil))
        #expect(!PaletteResults.excerpt(SearchExcerpt(html: " … "), saysMoreThan: nil))
    }
}
