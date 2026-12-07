import BrowserCore
import Foundation
import Testing

@testable import ItemEditor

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
        reports.windowAppeared(UUID())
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
        reports.windowAppeared(UUID())
        let field = Self.refusingField(unsaved)
        await unsaved.letGo(field, text: { "Lisbon" }).value

        let quit = await unsaved.flushAll()
        #expect(quit.failures.map(\.name) == ["New Collection"], "Listed once: the report stands for the field.")

        reports.dismiss(reports.current?.id ?? UUID())
        #expect(!unsaved.holds(field))
        #expect(await unsaved.flushAll().canProceed, "Once read, the next quit does not ask.")
    }

    @Test func quitAnywayReadsTheFieldsReport() async {
        let unsaved = UnsavedText()
        let reports = UnkeptTextReports(unsavedText: unsaved, standalone: { _ in Issue.record("A window was open.") })
        reports.windowAppeared(UUID())
        await unsaved.letGo(Self.refusingField(unsaved)).value

        unsaved.wentAhead()

        #expect(reports.waiting.isEmpty)
        #expect(unsaved.count == 0)
    }

    @Test func dontQuitShowsTheFieldsReportAgain() async throws {
        let unsaved = UnsavedText()
        let reports = UnkeptTextReports(unsavedText: unsaved, standalone: { _ in Issue.record("A window was open.") })
        let window = UUID()
        reports.windowAppeared(window)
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
        reports.windowAppeared(first)
        reports.windowAppeared(second)
        let field = Self.refusingField(unsaved)
        await unsaved.letGo(field).value

        reports.windowClosed(second)

        #expect(reports.holder == first)
        #expect(unsaved.count == 1, "Moving registers nothing new.")
        reports.dismiss(reports.current?.id ?? UUID())
        #expect(!unsaved.holds(field))
    }
}
