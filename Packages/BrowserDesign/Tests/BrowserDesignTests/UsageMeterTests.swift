import CoreGraphics
import Testing

@testable import BrowserDesign

@Suite struct UsageMeterTests {
    @Test func segmentsAndGapsFillTheBar() {
        let widths = UsageBar.widths(shares: [3.1, 1.9, 0.9, 0.3], length: 300, gap: 2, sliver: 2)
        let gaps: CGFloat = 3 * 2
        let used: CGFloat = widths.reduce(0, +) + gaps
        #expect(widths.count == 4)
        #expect(abs(used - 300) < 0.0001)
    }

    @Test func aSegmentTooSmallToSeeIsTwoWideAndTakesRoomFromTheLargest() {
        let widths = UsageBar.widths(shares: [0.99, 0.01], length: 100, gap: 2, sliver: 2)
        let used: CGFloat = widths.reduce(0, +) + 2
        #expect(widths[1] == 2)
        #expect(abs(used - 100) < 0.0001)
        #expect(widths[0] < 98)
    }

    @Test func aKindWithNoShareHasNoWidth() {
        let widths = UsageBar.widths(shares: [1, 0], length: 100, gap: 2, sliver: 2)
        #expect(widths == [98, 0])
    }

    @Test func noKindsDrawNoSegments() {
        #expect(UsageBar.widths(shares: [], length: 100, gap: 2, sliver: 2).isEmpty)
    }

    @Test func theSpokenSentenceReadsTheFiguresThenTheKinds() {
        let sentence = UsageBar.spokenSentence(
            figures: [
                UsageFigure(label: "Items", value: "4,812"),
                UsageFigure(label: "Files", value: "6.2 GB", note: "2,946 files"),
            ],
            parts: [UsagePart(label: "Images", value: "3.1 GB", share: 1, family: .sky)])
        #expect(sentence == "4,812 Items, 6.2 GB Files 2,946 files; Images 3.1 GB.")
    }

    @Test func theSpokenSentenceWithoutKindsEndsAfterTheFigures() {
        let sentence = UsageBar.spokenSentence(figures: [UsageFigure(label: "Items", value: "3")], parts: [])
        #expect(sentence == "3 Items.")
    }
}

@Suite struct OwnerTableLayoutTests {
    private let widths: [CGFloat] = [120, 100, 80]
    private let priorities = [3, 1, 2]

    private func shown(available: CGFloat, reserved: CGFloat = 0) -> [Bool] {
        OwnerTableLayout.shown(
            widths: widths, priorities: priorities, reserved: reserved, available: available, nameMinimum: 320)
    }

    @Test func everyColumnShowsWhileTheNameHasItsMinimum() {
        #expect(shown(available: 900) == [true, true, true])
    }

    @Test func theLowestPriorityColumnDropsFirst() {
        #expect(shown(available: 600) == [true, false, true])
    }

    @Test func columnsDropInPriorityOrderUntilTheNameFits() {
        #expect(shown(available: 400) == [false, false, false])
        #expect(shown(available: 560) == [true, false, true])
    }

    @Test func theRoomForButtonsCountsAgainstTheName() {
        #expect(shown(available: 700, reserved: 180) == [true, false, true])
        #expect(shown(available: 600, reserved: 180) == [false, false, false])
    }
}
