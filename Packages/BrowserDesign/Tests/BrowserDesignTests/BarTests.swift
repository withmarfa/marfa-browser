import CoreGraphics
import Testing

@testable import BrowserDesign

@Suite struct BarTests {
    /// The design's bar at 1440: the window's buttons, Back and Forward, the four places, and the end's commands.
    private let room = PartSize.windowButtons
    private let leading: CGFloat = 330
    private let trailing: CGFloat = 170

    @Test func theFieldIsAtItsWidestInTheMiddleOfAWideWindow() {
        let width: CGFloat = 1440
        let frames = BarRowRule.frames(
            width: width, room: room, leading: leading, trailing: trailing, fieldWidest: PartSize.barField)
        #expect(frames.field.upperBound - frames.field.lowerBound == PartSize.barField)
        let middle = (frames.field.lowerBound + frames.field.upperBound) / 2
        #expect(abs(middle - (width - Spacing.barEnd) / 2) <= 1)
        #expect(frames.trailing + trailing == width - Spacing.barEnd)
    }

    @Test func theFieldGivesWayToAWideGroupBeforeItNarrows() {
        let width: CGFloat = 1100
        let frames = BarRowRule.frames(
            width: width, room: room, leading: leading, trailing: trailing, fieldWidest: PartSize.barField)
        #expect(frames.field.lowerBound >= room + leading + Spacing.barGroup)
        #expect(frames.field.upperBound + Spacing.barGroup <= frames.trailing)
    }

    @Test func backKeepsTheBarsEndInsetInFullScreen() {
        let frames = BarRowRule.frames(
            width: 1440, room: 0, leading: leading, trailing: trailing, fieldWidest: PartSize.barField)
        #expect(frames.leading == Spacing.barEnd)
        #expect(BarRowRule.leadingInset(room: room) == room)
    }

    @Test func theFieldNeverGoesUnderItsLeast() {
        let frames = BarRowRule.frames(
            width: 600, room: room, leading: leading, trailing: trailing, fieldWidest: PartSize.barFieldNarrow)
        #expect(frames.field.upperBound - frames.field.lowerBound == PartSize.barFieldMinimum)
    }

    @Test func thePlacesFoldWhenTheFieldWouldGoUnderItsNarrowWidth() {
        let places: CGFloat = 260
        let navigation = leading - places - Spacing.placesLead
        let fits = room + leading + trailing + 2 * Spacing.barGroup + Spacing.barEnd + PartSize.barFieldNarrow
        #expect(
            !BarRowRule.isNarrow(
                width: fits, room: room, navigation: navigation, places: places, trailing: trailing))
        #expect(
            BarRowRule.isNarrow(
                width: fits - 1, room: room, navigation: navigation, places: places, trailing: trailing))
        #expect(!BarRowRule.isNarrow(width: 0, room: room, navigation: navigation, places: places, trailing: trailing))
    }
}
