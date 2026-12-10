import BrowserCore
import Foundation
import TestSupport
import Testing

@testable import ItemEditor

extension UnkeptTextReports {
    /// Closes `window` as the window's view does: ``windows`` drops it, then the reports it showed move.
    func closeWindow(_ window: UUID) {
        windows.closed(window)
        windowClosed(window)
    }
}

/// A text field of another package whose view went without keeping its text is reported as the editor's text is, and
/// stays listed by a quit until the person reads the report.
@MainActor
struct UnkeptFieldReportsTests {
    private static func refusingField(_ unsaved: UnsavedText) -> UnsavedText.Registration {
        unsaved.register("New Collection") { .failed(reason: "The Marfa refused it.") }
    }

    @Test func aFieldThatWentUnkeptShowsAtOnceWithItsText() async throws {
        let unsaved = UnsavedText()
        let reports = UnkeptTextReports(unsavedText: unsaved, standalone: { _ in Issue.record("A window was open.") })
        reports.windows.appeared(UUID(), active: true)
        let field = Self.refusingField(unsaved)

        await unsaved.letGo(field, text: { "Lisbon, May 2027" }).value

        let shown = try #require(reports.shown)
        #expect(shown.text == "Lisbon, May 2027")
        #expect(shown.title == "Some Text Isn’t Saved")
        #expect(shown.message.contains("New Collection: The Marfa refused it."))
        #expect(shown.message.contains("Lisbon, May 2027"))
    }

    @Test func aQuitListsTheFieldOnceUntilTheReportIsRead() async {
        let unsaved = UnsavedText()
        let reports = UnkeptTextReports(unsavedText: unsaved, standalone: { _ in Issue.record("A window was open.") })
        reports.windows.appeared(UUID(), active: true)
        let field = Self.refusingField(unsaved)
        await unsaved.letGo(field, text: { "Lisbon" }).value

        let quit = await unsaved.flushAll(reportShown: true)
        #expect(quit.failures.map(\.name) == ["New Collection"], "Listed once: the report stands for the field.")

        reports.dismiss(reports.current?.id ?? UUID())
        #expect(!unsaved.holds(field))
        #expect(await unsaved.flushAll(reportShown: true).canProceed, "Once read, the next quit does not ask.")
    }

    @Test func quitAnywayReadsTheFieldsReport() async {
        let unsaved = UnsavedText()
        let reports = UnkeptTextReports(unsavedText: unsaved, standalone: { _ in Issue.record("A window was open.") })
        reports.windows.appeared(UUID(), active: true)
        await unsaved.letGo(Self.refusingField(unsaved)).value

        unsaved.wentAhead()

        #expect(reports.waiting.isEmpty)
        #expect(unsaved.count == 0)
    }

    @Test func dontQuitShowsTheFieldsReportAgain() async throws {
        let unsaved = UnsavedText()
        let reports = UnkeptTextReports(unsavedText: unsaved, standalone: { _ in Issue.record("A window was open.") })
        let window = UUID()
        reports.windows.appeared(window, active: true)
        await unsaved.letGo(Self.refusingField(unsaved)).value
        let report = try #require(reports.shown)
        unsaved.quitStarted()
        reports.hideForQuit(report.id, in: window)

        unsaved.quitStopped()

        #expect(reports.shown == report)
        #expect(unsaved.count == 1)
    }

    @Test func withNoWindowOpenTheReportIsAnAlertAndReadingItLetsTheFieldGo() async {
        let unsaved = UnsavedText()
        var alerts: [UnkeptTextReport] = []
        let reports = UnkeptTextReports(unsavedText: unsaved, standalone: { alerts.append($0) })
        let field = Self.refusingField(unsaved)

        await unsaved.letGo(field, text: { "Lisbon" }).value

        #expect(alerts.map(\.text) == ["Lisbon"])
        #expect(reports.waiting.isEmpty)
        #expect(!unsaved.holds(field))
    }

    @Test func aFieldReportMovesWithItsWindowAndStillStandsForTheField() async {
        let unsaved = UnsavedText()
        let reports = UnkeptTextReports(unsavedText: unsaved, standalone: { _ in Issue.record("A window was open.") })
        let (first, second) = (UUID(), UUID())
        reports.windows.appeared(first, active: true)
        reports.windows.appeared(second, active: true)
        let field = Self.refusingField(unsaved)
        await unsaved.letGo(field).value

        reports.closeWindow(second)

        #expect(reports.holder == first)
        #expect(unsaved.count == 1, "Moving registers nothing new.")
        reports.dismiss(reports.current?.id ?? UUID())
        #expect(!unsaved.holds(field))
    }

    /// A field whose save answers only when the test lets it, after the time limit has run out.
    /// `answered` is called on the main actor as the field gives its answer, and the list takes the answer in the same
    /// turn.
    private static func lateField(
        _ unsaved: UnsavedText, answer: FlushOutcome = .kept, answered: @escaping @MainActor () -> Void = {}
    ) -> (
        UnsavedText.Registration, AsyncStream<Void>.Continuation
    ) {
        let (gate, open) = AsyncStream<Void>.makeStream()
        let field = unsaved.register("New Collection") {
            for await _ in gate { break }
            answered()
            return answer
        }
        return (field, open)
    }

    @Test func aLateSaveChangesTheReportShowingToSayTheTextWasSaved() async throws {
        let unsaved = UnsavedText(timeout: .milliseconds(30))
        let reports = UnkeptTextReports(unsavedText: unsaved, standalone: { _ in Issue.record("A window was open.") })
        reports.windows.appeared(UUID(), active: true)
        let (field, open) = Self.lateField(unsaved)
        await unsaved.letGo(field, item: "Lisbon", text: { "Porto" }).value
        let report = try #require(reports.shown)
        #expect(report.title == "Some Text in “Lisbon” Isn’t Saved")

        open.yield()
        try await reach { !unsaved.holds(field) }

        #expect(!unsaved.holds(field))
        #expect(reports.shown?.id == report.id, "The alert on screen stays, so it does not vanish under the pointer.")
        #expect(reports.isSaved(report.id))
        #expect(reports.title(of: report) == "The Text in “Lisbon” Is Saved")
        #expect(!reports.message(of: report).contains("Porto"), "No text to copy: it is saved.")
        #expect(await unsaved.flushAll(reportShown: true).canProceed, "A quit has nothing to ask about.")
        reports.dismiss(report.id)
        #expect(reports.waiting.isEmpty)
    }

    @Test func aLateSaveTakesAwayAReportNotYetShown() async throws {
        let unsaved = UnsavedText(timeout: .milliseconds(30))
        let reports = UnkeptTextReports(unsavedText: unsaved, standalone: { _ in Issue.record("A window was open.") })
        reports.windows.appeared(UUID(), active: true)
        await unsaved.letGo(Self.refusingField(unsaved)).value
        let first = try #require(reports.shown)
        let (field, open) = Self.lateField(unsaved)
        await unsaved.letGo(field, text: { "Porto" }).value
        #expect(reports.waiting.count == 2)

        open.yield()
        try await reach { !unsaved.holds(field) }

        #expect(reports.waiting.map(\.id) == [first.id], "The report of the saved text is gone, unseen.")
        #expect(!reports.isSaved(first.id))
    }

    @Test func aLateSaveTakesAwayAReportAQuitHid() async throws {
        let unsaved = UnsavedText(timeout: .milliseconds(30))
        let reports = UnkeptTextReports(unsavedText: unsaved, standalone: { _ in Issue.record("A window was open.") })
        let window = UUID()
        reports.windows.appeared(window, active: true)
        let (field, open) = Self.lateField(unsaved)
        await unsaved.letGo(field, text: { "Porto" }).value
        let report = try #require(reports.shown)
        unsaved.quitStarted()
        reports.hideForQuit(report.id, in: window)

        open.yield()
        try await reach { !unsaved.holds(field) }
        unsaved.quitStopped()

        #expect(reports.waiting.isEmpty)
        #expect(reports.shown == nil)
    }

    @Test func aLateRefusalLeavesTheReportAsItIs() async throws {
        let unsaved = UnsavedText(timeout: .milliseconds(30))
        let reports = UnkeptTextReports(unsavedText: unsaved, standalone: { _ in Issue.record("A window was open.") })
        reports.windows.appeared(UUID(), active: true)
        var answered = false
        let (field, open) = Self.lateField(unsaved, answer: .failed(reason: "No."), answered: { answered = true })
        await unsaved.letGo(field, text: { "Porto" }).value
        let report = try #require(reports.shown)

        open.yield()
        try await reach { answered }

        #expect(unsaved.holds(field))
        #expect(reports.shown == report)
        #expect(!reports.isSaved(report.id))
    }
}
