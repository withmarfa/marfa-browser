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
    private static func reports(_ unsaved: UnsavedText) -> (UnkeptTextReports, UUID) {
        let reports = UnkeptTextReports(unsavedText: unsaved, standalone: { _ in Issue.record("No window was open.") })
        let window = UUID()
        reports.windows.appeared(window, active: true)
        return (reports, window)
    }

    @Test func aQuitHidesTheReportAndTheQuitStillListsIt() async {
        let unsaved = UnsavedText()
        let (reports, window) = Self.reports(unsaved)
        let report = Self.report()
        reports.tell(report)

        reports.hideForQuit(report.id, in: window)

        #expect(reports.shown == nil, "The quit's alert asks instead.")
        #expect(reports.current == report, "The report is not read.")
        let quit = await unsaved.flushAll(reportShown: true)
        #expect(quit.failures.map(\.name) == ["Text in “Plan”"])
    }

    @Test func dontQuitShowsTheReportAgain() async {
        let unsaved = UnsavedText()
        let (reports, window) = Self.reports(unsaved)
        let report = Self.report()
        reports.tell(report)
        unsaved.quitStarted()
        reports.hideForQuit(report.id, in: window)

        unsaved.quitStopped()

        #expect(!unsaved.quitting)
        #expect(reports.shown == report)
        #expect(!(await unsaved.flushAll(reportShown: true).canProceed), "It still asks until the person reads it.")
    }

    @Test func quitAnywayReadsEveryWaitingReport() async {
        let unsaved = UnsavedText()
        let (reports, window) = Self.reports(unsaved)
        let (first, second) = (Self.report("Plan"), Self.report("Notes"))
        reports.tell(first)
        reports.tell(second)
        reports.hideForQuit(first.id, in: window)

        unsaved.wentAhead()

        #expect(reports.waiting.isEmpty, "No window shows a report the quit's alert listed.")
        #expect(reports.hiddenByQuit == nil)
        #expect(unsaved.count == 0)
    }

    @Test func aButtonStillReadsTheReportAndTheQuitsHideThatFollowsDoesNothing() {
        let unsaved = UnsavedText()
        let (reports, window) = Self.reports(unsaved)
        let (first, second) = (Self.report("Plan"), Self.report("Notes"))
        reports.tell(first)
        reports.tell(second)

        // SwiftUI sets the alert's binding false after a button's action, with the report it showed.
        reports.dismiss(first.id)
        reports.hideForQuit(first.id, in: window)

        #expect(reports.shown == second, "The next report shows, not hidden.")
        #expect(reports.hiddenByQuit == nil)
    }

    @Test func aHiddenReportShowsInTheNextWindowWhenItsWindowCloses() {
        let unsaved = UnsavedText()
        let reports = UnkeptTextReports(unsavedText: unsaved, standalone: { _ in Issue.record("A window was open.") })
        let (first, second) = (UUID(), UUID())
        reports.windows.appeared(first, active: true)
        reports.windows.appeared(second, active: true)
        let report = Self.report()
        reports.tell(report)
        reports.hideForQuit(report.id, in: second)

        reports.closeWindow(second)

        #expect(reports.holder == first)
        #expect(reports.shown == report)
    }

    @Test func theOldWindowLettingGoOfAMovedReportDoesNotHideIt() {
        let unsaved = UnsavedText()
        let reports = UnkeptTextReports(unsavedText: unsaved, standalone: { _ in Issue.record("A window was open.") })
        let (first, second) = (UUID(), UUID())
        reports.windows.appeared(first, active: true)
        reports.windows.appeared(second, active: true)
        let report = Self.report()
        reports.tell(report)
        reports.closeWindow(second)
        #expect(reports.holder == first, "The report moved to the other window.")

        // As the closed window's alert goes, SwiftUI sets its binding false.
        reports.hideForQuit(report.id, in: second)

        #expect(reports.shown == report, "The report still shows in the window it moved to.")
        #expect(reports.hiddenByQuit == nil)
    }

    @Test func aQuitThatStopsWithNothingHiddenChangesNothing() {
        let unsaved = UnsavedText()
        let (reports, _) = Self.reports(unsaved)
        let report = Self.report()
        reports.tell(report)

        unsaved.quitStopped()

        #expect(reports.shown == report)
        #expect(reports.waiting == [report])
    }
}
