import CoreGraphics
import Testing

@testable import BrowserDesign

/// Which columns an owner table shows at a width.
///
/// The name column is not among the widths, so it is never dropped.
@Suite struct OwnerTableLayoutTests {
    private let widths: [CGFloat] = [120, 100, 80]
    private let priorities = [3, 1, 2]

    private func shown(available: CGFloat, reserved: CGFloat = 0) -> [Bool] {
        OwnerTableLayout.shown(
            widths: widths, priorities: priorities, inset: 24, reserved: reserved, available: available,
            nameBase: 120)
    }

    @Test func everyColumnShowsWhileTheNameHasItsBase() {
        #expect(shown(available: 900) == [true, true, true])
    }

    @Test func theLowestPriorityColumnDropsFirst() {
        #expect(shown(available: 400) == [true, false, true])
    }

    @Test func columnsDropInPriorityOrderUntilTheNameFits() {
        #expect(shown(available: 300) == [true, false, false])
        #expect(shown(available: 380) == [true, false, true])
    }

    @Test func theRoomForButtonsCountsAgainstTheName() {
        #expect(shown(available: 700, reserved: 180) == [true, true, true])
        #expect(shown(available: 600, reserved: 180) == [true, false, true])
        #expect(shown(available: 500, reserved: 180) == [true, false, false])
    }

    @Test func theRowsInsetCountsAgainstTheName() {
        // The columns need 300 and the name its base of 120; the 24 inset is the last room that decides whether all fit.
        #expect(shown(available: 444) == [true, true, true])
        #expect(shown(available: 443) == [true, false, true])
    }

    /// The Jobs table's widths: the name's column, then runs, last run, outcome and next run.
    private let jobsWidths: [CGFloat] = [190, 150, 90, 130, 150]
    private let jobsPriorities = [2, 1, 3, 4, 3]
    /// Jobs keeps the room of its one action, Run Now, at the row's end.
    private let jobsActions: CGFloat = 180

    private func jobsShown(available: CGFloat) -> [Bool] {
        OwnerTableLayout.shown(
            widths: jobsWidths, priorities: jobsPriorities, inset: 24, reserved: jobsActions, available: available,
            nameBase: PartSize.ownerNameBase)
    }

    @Test func jobsAt960DropsOnlyTheLowestPriorityColumn() {
        // 960 less 24, 180, and the 710 of the columns leaves 46, which is 74 short of the name's base, so Runs goes.
        #expect(jobsShown(available: 960) == [true, false, true, true, true])
    }

    @Test func jobsAt720DropsTheColumnsOfLowestPriorityFirst() {
        #expect(jobsShown(available: 720) == [false, false, true, true, true])
    }

    @Test func jobsAt960ShowsEveryColumnWhenItsRowHasRoomForOneButton() {
        // With 106 for the action, the name keeps its base and every column stays.
        let every = OwnerTableLayout.shown(
            widths: jobsWidths, priorities: jobsPriorities, inset: 24, reserved: 106, available: 960,
            nameBase: PartSize.ownerNameBase)
        #expect(every == [true, true, true, true, true])
    }
}
