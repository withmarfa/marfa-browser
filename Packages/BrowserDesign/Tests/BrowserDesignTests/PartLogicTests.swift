import SwiftUI
import Testing

@testable import BrowserDesign

@MainActor @Suite struct PartLogicTests {
    @Test func anUnavailableMainButtonTurnsGrayWithTertiaryWords() {
        let look = CommandLook.of(.main, isEnabled: false)
        #expect(look.fill == .gray)
        #expect(look.words == .tertiary)
        #expect(!look.isMedium)
        #expect(look.opacity == 1)
    }

    @Test func anAvailableMainButtonIsTheAccent() {
        let look = CommandLook.of(.main, isEnabled: true)
        #expect(look.fill == .accent)
        #expect(look.words == .onAccent)
        #expect(look.isMedium)
    }

    @Test func anyOtherUnavailableButtonFades() {
        for kind in CommandKind.allCases where kind != .main {
            #expect(CommandLook.of(kind, isEnabled: false).opacity < 1)
            #expect(CommandLook.of(kind, isEnabled: true).opacity == 1)
        }
    }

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
}
