import SwiftUI
import Testing

@testable import BrowserDesign

@MainActor @Suite struct PartLogicTests {
    @Test func aTextButtonIsAtLeastEightyWide() {
        #expect(PartSize.textButtonMinimum == 80)
    }

    @Test func theFilterEditorAsksAllOrAnyFromTwoConditions() {
        #expect(!FilterEditor<Condition, EmptyView>.showsMatch(count: 1))
        #expect(FilterEditor<Condition, EmptyView>.showsMatch(count: 2))
    }

    @Test func theOnlyConditionCannotBeRemoved() {
        #expect(!FilterEditor<Condition, EmptyView>.canRemove(count: 1))
        #expect(FilterEditor<Condition, EmptyView>.canRemove(count: 2))
    }

    @Test func aViewTakesTenConditionsAtMost() {
        #expect(FilterEditor<Condition, EmptyView>.canAdd(count: 9))
        #expect(!FilterEditor<Condition, EmptyView>.canAdd(count: 10))
    }

    @Test func everyOperatorIsAWordAndNeverASymbol() {
        for filterOperator in FilterOperator.allCases {
            let name = filterOperator.name.string
            #expect(name.first?.isLetter == true, "\(name) is not a word")
        }
    }

    @Test func theStatusPopoverListsFiveChangesThenCountsTheRest() {
        #expect(StatusPopover.shown(of: 3) == (shown: 3, more: 0))
        #expect(StatusPopover.shown(of: 5) == (shown: 5, more: 0))
        #expect(StatusPopover.shown(of: 7) == (shown: 5, more: 2))
        #expect(StatusPopover.shown(of: 0) == (shown: 0, more: 0))
    }

    @Test func aRowOpensOnReturnAndSpace() {
        #expect(Row.keyAction(.return, isExpanded: nil) == .open)
        #expect(Row.keyAction(.space, isExpanded: true) == .open)
    }

    @Test func theArrowsShowAndHideWhatIsInsideARow() {
        #expect(Row.keyAction(.rightArrow, isExpanded: false) == .expand)
        #expect(Row.keyAction(.rightArrow, isExpanded: true) == nil)
        #expect(Row.keyAction(.leftArrow, isExpanded: true) == .collapse)
        #expect(Row.keyAction(.leftArrow, isExpanded: false) == nil)
    }

    @Test func aRowThatHoldsNothingIgnoresTheArrows() {
        #expect(Row.keyAction(.rightArrow, isExpanded: nil) == nil)
        #expect(Row.keyAction(.leftArrow, isExpanded: nil) == nil)
        #expect(Row.keyAction(.upArrow, isExpanded: nil) == nil)
    }

    private struct Condition: Identifiable {
        var id: Int
    }

    private typealias Row = OpeningRow<EmptyView, EmptyView, EmptyView>

    @Test func theWaveformFitsAsManyBarsAsTheWidthHoldsAndTakesTheLoudestOfEach() {
        // 3 wide and 2 apart: ten bars take 48, an eleventh needs 53.
        #expect(Waveform.bars(Array(repeating: 0.5, count: 40), fitting: 48).count == 10)
        #expect(Waveform.bars(Array(repeating: 0.5, count: 40), fitting: 52).count == 10)
        #expect(Waveform.bars(Array(repeating: 0.5, count: 40), fitting: 53).count == 11)
        #expect(Waveform.bars([0.1, 0.9, 0.2, 0.3], fitting: 8) == [0.9, 0.3])
        #expect(Waveform.bars([], fitting: 100).isEmpty)
        #expect(Waveform.bars([0.5], fitting: 3).count == 1)
    }

    @Test func theWaveformPlaysAsManyBarsAsTheRecordingHasPlayed() {
        #expect(Waveform.playedCount(of: 100, played: 0.38) == 38)
        #expect(Waveform.playedCount(of: 100, played: -1) == 0)
        #expect(Waveform.playedCount(of: 100, played: 2) == 100)
    }
}
