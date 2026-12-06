import Foundation
import Testing

@testable import BrowserShell

struct WebVTTTests {
    private let sample = """
        WEBVTT

        00:00:01.000 --> 00:00:03.500
        So the wall comes out.

        00:00:04.000 --> 00:00:06.000
        Yes.
        """

    @Test func cuesComeInOrderWithTheirTimes() {
        let cues = WebVTT.cues(in: sample)
        #expect(cues.map(\.text) == ["So the wall comes out.", "Yes."])
        #expect(cues.map(\.start) == [1, 4])
        #expect(cues.map(\.end) == [3.5, 6])
        #expect(cues.map(\.id) == [0, 1])
    }

    @Test func aByteOrderMarkBeforeTheHeaderIsIgnored() {
        #expect(WebVTT.cues(in: "\u{FEFF}" + sample).count == 2)
    }

    @Test func everyKindOfLineEndingIsRead() {
        for ending in ["\n", "\r\n", "\r"] {
            let text = sample.replacing("\n", with: ending)
            let said = WebVTT.cues(in: text).map(\.text)
            #expect(said == ["So the wall comes out.", "Yes."], "\(ending.debugDescription)")
        }
    }

    @Test func settingsAfterTheTimesAreNotPartOfTheCue() {
        let text = "WEBVTT\n\n00:01.000 --> 00:02.000 align:start position:10%\nHello\n"
        let cue = WebVTT.cues(in: text).first
        #expect(cue?.text == "Hello")
        #expect(cue?.end == 2)
    }

    @Test func hoursMayBeLeftOutAndMayBeLong() {
        let text = "WEBVTT\n\n01:02.500 --> 01:04.000\nShort\n\n1:01:02.250 --> 1:01:04.000\nLong\n"
        #expect(WebVTT.cues(in: text).map(\.start) == [62.5, 3662.25])
    }

    @Test func aCueOfSeveralLinesKeepsThemApart() {
        let text = "WEBVTT\n\n00:00:01.000 --> 00:00:02.000\nFirst line\nSecond line\n\n"
        #expect(WebVTT.cues(in: text).first?.text == "First line\nSecond line")
    }

    @Test func anIdentifierLineBeforeTheTimesIsLeftOut() {
        let text = "WEBVTT\n\nintro\n00:00:01.000 --> 00:00:02.000\nHello\n"
        #expect(WebVTT.cues(in: text).map(\.text) == ["Hello"])
    }

    @Test func notesStylesAndHeaderTextAreLeftOut() {
        let text = """
            WEBVTT - a call

            NOTE
            this is a note --> not a cue

            STYLE
            ::cue { color: red }

            00:00:01.000 --> 00:00:02.000
            Real
            """
        #expect(WebVTT.cues(in: text).map(\.text) == ["Real"])
    }

    @Test func markupIsStrippedAndReferencesAreDecoded() {
        let text = "WEBVTT\n\n00:00:01.000 --> 00:00:02.000\n<v Ana><i>Tom</i> &amp; me &lt;3</v>\n"
        #expect(WebVTT.cues(in: text).first?.text == "Tom & me <3")
    }

    @Test func aCueWithBrokenTimesOrNoWordsIsLeftOut() {
        let text = """
            WEBVTT

            00:00:01.000 --> later
            Lost

            00:00:02.000 --> 00:00:03.000

            00:00:04.000 --> 00:00:05.000
            Kept
            """
        #expect(WebVTT.cues(in: text).map(\.text) == ["Kept"])
    }

    @Test func aFileThatIsNotWebVTTHasNoCues() {
        #expect(WebVTT.cues(in: "").isEmpty)
        #expect(WebVTT.cues(in: "Just some words.\nNo times here.").isEmpty)
    }

    @Test func theCurrentCueIsTheOneBeingSaid() {
        let cues = WebVTT.cues(in: sample)
        #expect(WebVTT.current(in: cues, at: 0.5) == nil)
        #expect(WebVTT.current(in: cues, at: 1) == 0)
        #expect(WebVTT.current(in: cues, at: 3.5) == nil)
        #expect(WebVTT.current(in: cues, at: 5) == 1)
        #expect(WebVTT.current(in: cues, at: 6) == nil)
    }

    @Test func ofCuesThatOverlapTheLastToStartIsCurrent() {
        let text = "WEBVTT\n\n00:00:01.000 --> 00:00:05.000\nA\n\n00:00:02.000 --> 00:00:03.000\nB\n"
        let cues = WebVTT.cues(in: text)
        #expect(WebVTT.current(in: cues, at: 2.5) == 1)
        #expect(WebVTT.current(in: cues, at: 4) == 0)
    }
}
