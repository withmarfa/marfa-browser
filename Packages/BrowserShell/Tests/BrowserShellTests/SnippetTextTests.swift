import Foundation
import Testing

@testable import BrowserShell

struct SnippetTextTests {
    @Test func aMatchIsReadOutOfItsTagsAndNoMarkupIsLeft() {
        let parsed = SnippetText.parse("The <mark>plan</mark> for the <mark>plan</mark>ning day")
        #expect(parsed.text == "The plan for the planning day")
        #expect(parsed.matched == ["plan", "plan"])
    }

    @Test func escapedTextIsShownAsThePersonWroteIt() {
        let parsed = SnippetText.parse("a &lt;b&gt; &amp; &quot;c&quot; &#39;d&#39; &#x27;e&#x27; &amp;lt;")
        #expect(parsed.text == "a <b> & \"c\" 'd' 'e' &lt;")
        #expect(parsed.matches.isEmpty)
    }

    @Test func aTagThePersonTypedIsTextAndNeverAHighlight() {
        let parsed = SnippetText.parse("write &lt;mark&gt;this&lt;/mark&gt; in <mark>HTML</mark>")
        #expect(parsed.text == "write <mark>this</mark> in HTML")
        #expect(parsed.matched == ["HTML"])
    }

    @Test func anyOtherTagIsDroppedAndAnUnknownEntityIsKept() {
        let parsed = SnippetText.parse("<p>one</p> <b>two</b> &unknown; 5 < 6 &")
        #expect(parsed.text == "one two &unknown; 5 < 6 &")
    }

    @Test func aMatchLeftOpenAtTheCutRunsToTheEnd() {
        let parsed = SnippetText.parse("the <mark>pla")
        #expect(parsed.text == "the pla")
        #expect(parsed.matched == ["pla"])
    }

    @Test func aLineBreakIsASpaceSoTheExcerptStaysOnItsLines() {
        #expect(SnippetText.parse("one\ntwo\r\nthree").text == "one two three")
    }

    @Test func theStyledTextEmphasisesOnlyTheMatches() {
        let styled = SnippetText.attributed("The <mark>plan</mark> &amp; more")
        #expect(String(styled.characters) == "The plan & more")
        let strong = styled.runs.filter { $0.inlinePresentationIntent == .stronglyEmphasized }
        #expect(strong.map { String(styled[$0.range].characters) } == ["plan"])
    }
}
