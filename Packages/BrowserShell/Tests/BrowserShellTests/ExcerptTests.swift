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
}
