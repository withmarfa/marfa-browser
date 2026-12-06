import Foundation
import Marfa
import Testing

@testable import BrowserShell

struct ExcerptTests {
    @Test func theStyledExcerptEmphasisesOnlyTheMatchesAndShowsATypedTagAsText() {
        let styled = SearchExcerpt(html: "write &lt;b&gt;this&lt;/b&gt; in <mark>plan</mark> &amp; more").styled
        #expect(String(styled.characters) == "write <b>this</b> in plan & more")
        let strong = styled.runs.filter { $0.inlinePresentationIntent == .stronglyEmphasized }
        #expect(strong.map { String(styled[$0.range].characters) } == ["plan"])
    }
}
