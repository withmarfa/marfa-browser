import Foundation
import TestSupport
import Testing

@testable import MarfaConnection

struct CardTextSpeedTests {
    /// A note of about 3,000 characters with the Markdown a note usually holds.
    static let note: String = {
        let section = """
            ## Trip to Porto, part one

            We land on **Friday** at 10:40 and take the metro to [Trindade](https://example.com/metro) before \
            the hotel opens. Ask about the _late check-out_ and the bags, and see [[Packing list|the list]] first.

            - [ ] Book the tram on Saturday morning
            - [x] Print the boarding passes
            1. Call Ana about the dinner on the river
            2. Check the museum hours #travel

            > The best views are from the bridge at sunset, so leave room for that.

            A longer paragraph that goes on for a while, as notes do, with a `code` word, a ~~crossed~~ word, and \
            plain words that carry most of the meaning of the note without any marks at all in them.

            """
        var text = ""
        while text.count < CardText.readLimit { text += section }
        return text
    }()

    @Test func aTypicalNoteIsCleanedWellUnderAMillisecond() {
        let runs = 200
        let clock = ContinuousClock()
        let elapsed = clock.measure {
            for _ in 0..<runs { _ = CardText.blocks(of: Self.note) }
        }
        let each = elapsed / runs
        print("CardText: \(each) per note of \(Self.note.count) characters")
        expectWithinSpeedLimit(each, .milliseconds(1))
    }
}
