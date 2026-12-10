import AppKit
import BrowserCore
import BrowserDesign
import Foundation
import Testing

@testable import ItemEditor

/// A report shown in an alert of its own leaves the app's other main-actor work running, and counts as read only once
/// the person answers.
@MainActor
struct StandaloneReportTests {
    /// A presenter that waits until the test answers each alert it shows, in the order they came.
    @MainActor
    final class AlertDesk {
        private(set) var titles: [String] = []
        private var open: [CheckedContinuation<Void, Never>] = []
        private var arrived: CheckedContinuation<Void, Never>?
        var shown: Bool { !titles.isEmpty }

        var presenter: StandaloneAlert.Presenter {
            { alert in
                self.titles.append(alert.messageText)
                self.arrived?.resume()
                self.arrived = nil
                await withCheckedContinuation { self.open.append($0) }
                return .alertFirstButtonReturn
            }
        }

        /// Returns once `count` alerts have been shown.
        func waitUntilShown(_ count: Int = 1) async {
            while titles.count < count { await withCheckedContinuation { arrived = $0 } }
        }

        /// Answers the oldest alert still waiting.
        func answer() { if !open.isEmpty { open.removeFirst().resume() } }
    }

    @Test func otherMainActorWorkRunsWhileTheAlertWaitsAndTheReportIsReleasedOnlyAfterTheAnswer() async throws {
        let unsaved = UnsavedText()
        let gate = AlertDesk()
        let reports = UnkeptTextReports(
            unsavedText: unsaved, standalone: { await UnkeptTextReports.alert($0, presenter: gate.presenter) })
        let field = unsaved.register("Title") { .failed(reason: "Refused.") }
        let report = UnkeptTextReport(
            item: "Plan", failures: [FlushReport.Failure(name: "Title", reason: "Refused.")], files: [],
            fields: [field])
        var ran = false
        let work = Task {
            while !gate.shown { await Task.yield() }
            ran = true
        }

        reports.tell(report)
        await gate.waitUntilShown()
        await work.value

        #expect(ran, "A main-actor task started before the alert runs while the alert waits.")
        #expect(unsaved.holds(field), "Until the person answers, the report still holds its field.")

        gate.answer()
        await reports.answered()

        #expect(!unsaved.holds(field), "Once the person answers, the field is let go.")
    }

    /// A report held in a window moves to an alert of its own when the window closes, and stays registered until the
    /// person answers it.
    @Test func aReportMovedFromAClosedWindowIsReleasedOnlyAfterTheAnswer() async throws {
        let unsaved = UnsavedText()
        let gate = AlertDesk()
        let reports = UnkeptTextReports(
            unsavedText: unsaved, standalone: { await UnkeptTextReports.alert($0, presenter: gate.presenter) })
        let field = unsaved.register("Title") { .failed(reason: "Refused.") }
        let report = UnkeptTextReport(
            item: "Plan", failures: [FlushReport.Failure(name: "Title", reason: "Refused.")], files: [],
            fields: [field])
        let window = UUID()
        reports.windows.appeared(window, active: true)
        reports.tell(report)
        reports.closeWindow(window)
        await gate.waitUntilShown()

        #expect(await unsaved.flushAll(reportShown: true).canProceed == false, "The alert is up, so the report counts.")
        #expect(unsaved.holds(field))

        gate.answer()
        await reports.answered()

        #expect(await unsaved.flushAll(reportShown: true).canProceed, "The person answered, so the report is read.")
    }

    @Test func severalReportsWithNoWindowShowOneAtATimeInTheOrderTold() async throws {
        let unsaved = UnsavedText()
        let gate = AlertDesk()
        let reports = UnkeptTextReports(
            unsavedText: unsaved, standalone: { await UnkeptTextReports.alert($0, presenter: gate.presenter) })
        for name in ["First", "Second", "Third"] {
            reports.tell(
                UnkeptTextReport(
                    item: name, failures: [FlushReport.Failure(name: "Title", reason: "Refused.")], files: [],
                    fields: []))
        }
        await gate.waitUntilShown()
        await Task.yield()
        #expect(gate.titles.count == 1, "The second alert waits for the first.")
        gate.answer()
        await gate.waitUntilShown(2)
        gate.answer()
        await gate.waitUntilShown(3)
        gate.answer()
        await reports.answered()

        #expect(gate.titles.map { $0.contains("First") ? 1 : $0.contains("Second") ? 2 : 3 } == [1, 2, 3])
    }
}
