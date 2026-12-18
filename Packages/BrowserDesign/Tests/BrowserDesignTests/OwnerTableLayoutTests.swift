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

    /// The Jobs table's widths: the name's column, then runs, last run, outcome and next run, as `JobsPage` gives them.
    private let jobsWidths: [CGFloat] = [
        190, ColumnWidth.access, ColumnWidth.date, ColumnWidth.narrowValue, ColumnWidth.date,
    ]
    private let jobsPriorities = [2, 1, 3, 4, 3]
    /// Jobs keeps no room for Run Now, which shows over its last column, and its name keeps the base of a short name.
    private func jobsShown(available: CGFloat) -> [Bool] {
        OwnerTableLayout.shown(
            widths: jobsWidths, priorities: jobsPriorities, inset: 24,
            reserved: OwnerActionRoom.overLastColumn.reservedWidth, available: available,
            nameBase: PartSize.shortNameMinimum)
    }

    @Test func jobsAtItsPagesWidthShowsEveryColumn() {
        // 960 less the 24 inset and the 654 of the columns leaves 282 for the name, more than its base of 200.
        #expect(jobsShown(available: PageWidth.yourMarfaWide.rawValue) == [true, true, true, true, true])
    }

    @Test func jobsDropsRunsOnceTheNameIsShortOfItsBase() {
        // At 878 the room is exactly 0, so every column stays. At 877 it is 1 short, so Runs (the lowest priority) goes.
        #expect(jobsShown(available: 878) == [true, true, true, true, true])
        #expect(jobsShown(available: 877) == [true, false, true, true, true])
    }

    @Test func jobsAt720DropsTheColumnsOfLowestPriorityFirst() {
        // Dropping Runs leaves the name 28 short of its base, so Job goes too.
        #expect(jobsShown(available: 720) == [false, false, true, true, true])
    }
}
