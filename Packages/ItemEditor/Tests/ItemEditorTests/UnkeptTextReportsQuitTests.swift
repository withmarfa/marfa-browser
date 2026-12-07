import BrowserCore
import Foundation
import Testing

@testable import ItemEditor

/// A quit takes a report's alert away without reading it, so the quit's alert lists the report instead, and the report
/// shows again when the quit does not happen.
@MainActor
struct UnkeptTextReportsQuitTests {
    private static func report(_ item: String = "Plan") -> UnkeptTextReport {
        UnkeptTextReport(item: item, failures: [FlushReport.Failure(name: "Text", reason: "Not saved.")], files: [])
    }

    /// Reports held by one open window, with no alert of their own expected.
    private static func reports(_ unsaved: UnsavedText) -> UnkeptTextReports {
        let reports = UnkeptTextReports(unsavedText: unsaved, standalone: { _ in Issue.record("No window was open.") })
        reports.windowAppeared(UUID())
        return reports
    }

    @Test func aQuitHidesTheReportAndTheQuitStillListsIt() async {
        let unsaved = UnsavedText()
        let reports = Self.reports(unsaved)
        let report = Self.report()
        reports.tell(report)

        reports.hideForQuit(report.id)

        #expect(reports.shown == nil, "The quit's alert asks instead.")
        #expect(reports.current == report, "The report is not read.")
        let quit = await unsaved.flushAll()
        #expect(quit.failures.map(\.name) == ["Text in “Plan”"])
    }

    @Test func dontQuitShowsTheReportAgain() async {
        let unsaved = UnsavedText()
        let reports = Self.reports(unsaved)
        let report = Self.report()
        reports.tell(report)
        unsaved.quitStarted()
        reports.hideForQuit(report.id)

        unsaved.quitStopped()

        #expect(!unsaved.quitting)
        #expect(reports.shown == report)
        #expect(!(await unsaved.flushAll().canProceed), "It still asks until the person reads it.")
    }

    @Test func quitAnywayReadsEveryWaitingReport() async {
        let unsaved = UnsavedText()
        let reports = Self.reports(unsaved)
        let (first, second) = (Self.report("Plan"), Self.report("Notes"))
        reports.tell(first)
        reports.tell(second)
        reports.hideForQuit(first.id)

        unsaved.wentAhead()

        #expect(reports.waiting.isEmpty, "No window shows a report the quit's alert listed.")
        #expect(reports.hiddenByQuit == nil)
        #expect(unsaved.count == 0)
    }

    @Test func aButtonStillReadsTheReportAndTheQuitsHideThatFollowsDoesNothing() {
        let unsaved = UnsavedText()
        let reports = Self.reports(unsaved)
        let (first, second) = (Self.report("Plan"), Self.report("Notes"))
        reports.tell(first)
        reports.tell(second)

        // SwiftUI sets the alert's binding false after a button's action, with the report it showed.
        reports.dismiss(first.id)
        reports.hideForQuit(first.id)

        #expect(reports.shown == second, "The next report shows, not hidden.")
        #expect(reports.hiddenByQuit == nil)
    }

    @Test func aHiddenReportShowsInTheNextWindowWhenItsWindowCloses() {
        let unsaved = UnsavedText()
        let reports = UnkeptTextReports(unsavedText: unsaved, standalone: { _ in Issue.record("A window was open.") })
        let (first, second) = (UUID(), UUID())
        reports.windowAppeared(first)
        reports.windowAppeared(second)
        let report = Self.report()
        reports.tell(report)
        reports.hideForQuit(report.id)

        reports.windowClosed(second)

        #expect(reports.holder == first)
        #expect(reports.shown == report)
    }

    @Test func aQuitThatStopsWithNothingHiddenChangesNothing() {
        let unsaved = UnsavedText()
        let reports = Self.reports(unsaved)
        let report = Self.report()
        reports.tell(report)

        unsaved.quitStopped()

        #expect(reports.shown == report)
        #expect(reports.waiting == [report])
    }
}
