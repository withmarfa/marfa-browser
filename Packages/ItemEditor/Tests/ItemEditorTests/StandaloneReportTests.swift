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
    /// A presenter that waits until the test opens its gate, then answers OK.
    @MainActor
    final class Gate {
        private(set) var shown = false
        private var open: CheckedContinuation<Void, Never>?
        private var arrived: CheckedContinuation<Void, Never>?

        var presenter: StandaloneAlert.Presenter {
            { _ in
                self.shown = true
                self.arrived?.resume()
                self.arrived = nil
                await withCheckedContinuation { self.open = $0 }
                return .alertFirstButtonReturn
            }
        }

        func waitUntilShown() async {
            if shown { return }
            await withCheckedContinuation { arrived = $0 }
        }

        func answer() { open?.resume() }
    }

    @Test func otherMainActorWorkRunsWhileTheAlertWaitsAndTheReportIsReleasedOnlyAfterTheAnswer() async throws {
        let unsaved = UnsavedText()
        let gate = Gate()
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
}
