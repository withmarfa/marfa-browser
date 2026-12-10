import AppKit
import BrowserCore
import Foundation
import TestSupport
import Testing

@testable import ItemEditor

/// Every window close goes ahead, and nothing typed before it is lost.
///
/// The editor saves as it does when leaving an item, and the person is told at once of text it could not save, in a
/// report that outlives the window that raised it.
///
/// The web views here are never shown.
@MainActor
struct EditorClosingTests {
    /// Reports with no window open, so each is shown in an alert of its own, recorded here.
    @MainActor
    final class Told {
        var reports: [UnkeptTextReport] = []
        lazy var reporting = UnkeptTextReports(standalone: { self.reports.append($0) })
    }

    private static func model(
        _ document: FakeDocument, _ unsaved: UnsavedText, _ rescue: TextRescue, _ reports: UnkeptTextReports?,
        folder: URL? = nil
    ) throws -> EditorModel {
        EditorModel(
            folder: try folder ?? #require(ItemEditor.pageFolder), document: document, unsavedText: unsaved,
            links: NoLinks(), navigation: NavigationHub(), rescue: rescue, preferences: try untouchedPreferences(),
            reports: reports)
    }

    /// A page folder whose page says it is ready, then never finishes taking in the item's title or text, as a page on a
    /// busy Mac may still be when its window closes.
    ///
    /// After it says it is ready, it says its title is out of view, which tells the test the app has heard it is ready.
    /// It keeps every call it has not answered: WebKit answers a call whose promise it collects as if the page threw.
    private static func pageThatNeverTakesInTheItem(in scratch: Scratch) throws -> URL {
        try FileManager.default.createDirectory(at: scratch.directory, withIntermediateDirectories: true)
        let page = """
            <!doctype html><title>Taking in the item</title><script>
            const unanswered = []
            const never = () => new Promise((resolve) => unanswered.push(resolve))
            window.editor = {
              setItem() {}, setSettings() {}, setHeading() {}, setHostActive() {},
              showTitle: never, flushTitle: never, load: never, reload: never, flush: never,
            }
            webkit.messageHandlers.host.postMessage({ type: 'ready' })
            webkit.messageHandlers.host.postMessage({ type: 'titleVisibility', visible: false })
            </script>
            """
        try Data(page.utf8).write(to: scratch.directory.appending(path: "index.html"))
        return scratch.directory
    }

    /// A page folder whose page fails as it takes in the item's text, then hands over `typed` when asked.
    private static func pageWhoseLoadFails(in scratch: Scratch, typed: String) throws -> URL {
        try FileManager.default.createDirectory(at: scratch.directory, withIntermediateDirectories: true)
        let page = """
            <!doctype html><title>Failing to take in the item</title><script>
            const fail = () => { throw new Error('The text did not load') }
            window.editor = {
              setItem() {}, setSettings() {}, setHeading() {}, setHostActive() {},
              showTitle: () => 'shown', flushTitle: () => null, load: fail, reload: fail,
              flush: (expected) => ({ markdown: \(typed.debugDescription), generation: expected }),
            }
            webkit.messageHandlers.host.postMessage({ type: 'ready' })
            </script>
            """
        try Data(page.utf8).write(to: scratch.directory.appending(path: "index.html"))
        return scratch.directory
    }

    /// A page folder whose page never says it is ready, as a page still loading on a busy Mac.
    private static func pageThatNeverLoads(in scratch: Scratch) throws -> URL {
        try FileManager.default.createDirectory(at: scratch.directory, withIntermediateDirectories: true)
        try Data("<!doctype html><title>Still loading</title>".utf8)
            .write(to: scratch.directory.appending(path: "index.html"))
        return scratch.directory
    }

    @Test func textTypedThenClosedAtOnceIsSaved() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item())
        let unsaved = UnsavedText()
        let told = Told()
        let model = try Self.model(document, unsaved, scratch.rescue, told.reporting)
        await model.start()
        model.session.title = "Typed just before closing"

        await model.close()

        #expect(document.current?.title == "Typed just before closing")
        #expect(told.reports.isEmpty, "Nothing is reported: \(told.reports)")
        #expect(scratch.files.isEmpty)
        #expect(unsaved.count == 0)
    }

    /// A window can close before its page has loaded, as on a busy Mac.
    ///
    /// Nothing could be typed in a page that never showed the item, so the close waits for no page and reports nothing.
    @Test func anItemClosedBeforeItsPageHasLoadedIsSavedAndNothingIsReported() async throws {
        let scratch = Scratch()
        let page = Scratch()
        defer {
            scratch.remove()
            page.remove()
        }
        let document = FakeDocument(item())
        let unsaved = UnsavedText()
        let told = Told()
        let model = try Self.model(
            document, unsaved, scratch.rescue, told.reporting, folder: try Self.pageThatNeverLoads(in: page))
        await model.start()
        model.session.title = "Typed just before closing"

        await model.close()

        #expect(document.current?.title == "Typed just before closing")
        #expect(told.reports.isEmpty, "Nothing was typed in the page: \(told.reports)")
        #expect(scratch.files.isEmpty)
        #expect(unsaved.count == 0, "The next quit does not ask.")
    }

    /// A page can say it is ready and still be taking in the item when the window closes, as on a busy Mac.
    ///
    /// Nothing could be typed in what the page has not shown, so the close waits for no answer and reports nothing.
    @Test func anItemClosedWhileItsPageTakesInTheItemIsSavedAndNothingIsReported() async throws {
        let scratch = Scratch()
        let page = Scratch()
        defer {
            scratch.remove()
            page.remove()
        }
        let document = FakeDocument(item())
        let unsaved = UnsavedText()
        let told = Told()
        let model = try Self.model(
            document, unsaved, scratch.rescue, told.reporting, folder: try Self.pageThatNeverTakesInTheItem(in: page))
        await model.start()
        model.session.title = "Typed just before closing"
        #expect(
            await eventually(timeout: .seconds(60)) { !model.controller.headingPlace.titleIsVisible },
            "The page is ready, and has been given the item.")

        await model.close()

        #expect(document.current?.title == "Typed just before closing")
        #expect(told.reports.isEmpty, "Nothing was typed in the page: \(told.reports)")
        #expect(scratch.files.isEmpty)
        #expect(unsaved.count == 0, "The next quit does not ask.")
    }

    /// A page that failed as it took in the text may still show part of it, so the close asks it for what it holds.
    @Test func anItemClosedAfterItsPageFailedToTakeInTheTextKeepsWhatThePageHolds() async throws {
        let scratch = Scratch()
        let page = Scratch()
        defer {
            scratch.remove()
            page.remove()
        }
        let document = FakeDocument(item())
        let unsaved = UnsavedText()
        let told = Told()
        let typed = "Typed in a page that failed to load\n"
        let model = try Self.model(
            document, unsaved, scratch.rescue, told.reporting,
            folder: try Self.pageWhoseLoadFails(in: page, typed: typed))
        await model.start()
        #expect(
            await eventually(timeout: .seconds(60)) { model.controller.showsText },
            "The page ran its load, though it failed.")

        await model.close()

        #expect(document.current?.body == typed, "What the page held is saved.")
        #expect(told.reports.isEmpty, "Nothing is reported: \(told.reports)")
    }

    @Test func aFailedSaveOnCloseIsReportedAtOnceAndCountsAsTold() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item(title: "Plan"))
        document.answer = .refused("Your Marfa won’t take this change.")
        let unsaved = UnsavedText()
        let told = Told()
        let model = try Self.model(document, unsaved, scratch.rescue, told.reporting)
        await model.start()
        model.session.title = "Typed just before closing"

        await model.close()

        let report = try #require(told.reports.first, "The person is told as the window closes, not at the next quit.")
        let file = try #require(scratch.files.first)
        #expect(told.reports.count == 1)
        #expect(report.item == "Typed just before closing")
        #expect(report.failures.map(\.name) == ["Title"])
        #expect(report.failures.first?.reason.contains(file.path) == true, "The report names the file.")
        #expect(report.files == [file], "Show in Finder selects the file.")
        #expect(scratch.texts == ["Typed just before closing"])
        #expect(
            await unsaved.flushAll(reportShown: true).canProceed,
            "The next quit does not ask about text the person was told of.")
        #expect(unsaved.count == 0)
        #expect(document.saves.count == 1, "Nothing is sent after the editor closed.")
    }

    @Test func textThatCannotGoToAFileIsReportedAndTheNextQuitStillAsks() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item())
        document.answer = .refused("Your Marfa won’t take this change.")
        let unsaved = UnsavedText()
        let told = Told()
        let model = try Self.model(document, unsaved, scratch.blocked, told.reporting)
        await model.start()
        model.session.title = "Nowhere to keep it"

        await model.close()

        #expect(told.reports.first?.failures.map(\.name) == ["Title"])
        #expect(told.reports.first?.files.isEmpty == true)
        let quit = await unsaved.flushAll(reportShown: true)
        #expect(!quit.canProceed, "Text in no file is never counted as kept.")
    }

    @Test func aReportNobodyHasReadHoldsTheNextQuitAndSignOutUntilItIsDismissed() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item(title: "Plan"))
        document.answer = .refused("Your Marfa won’t take this change.")
        let unsaved = UnsavedText()
        let told = Told()
        let reports = UnkeptTextReports(unsavedText: unsaved, standalone: { told.reports.append($0) })
        // A window that is minimised, on another Space or hidden still holds the report.
        reports.windows.appeared(UUID(), active: true)
        let model = try Self.model(document, unsaved, scratch.rescue, reports)
        await model.start()
        model.session.title = "Typed just before closing"

        await model.close()

        let report = try #require(reports.current, "The report waits in the window.")
        let file = try #require(scratch.files.first)
        let quit = await unsaved.flushAll(reportShown: true)
        #expect(!quit.canProceed, "A quit or a sign-out asks while the report is unread.")
        #expect(quit.failures.map(\.name) == ["Title in “Typed just before closing”"], "It names the item.")
        #expect(quit.failures.first?.reason.contains(file.path) == true, "It names the file.")
        #expect(
            !(await unsaved.flushAll(reportShown: true).canProceed),
            "It asks until the person has read the report.")

        reports.dismiss(report.id)
        #expect(await unsaved.flushAll(reportShown: true).canProceed, "Once read, the next quit goes ahead.")
        #expect(told.reports.isEmpty)
    }

    @Test func aReportMovedToAnAlertOfItsOwnNoLongerHoldsAQuit() async {
        let unsaved = UnsavedText()
        let told = Told()
        let reports = UnkeptTextReports(unsavedText: unsaved, standalone: { told.reports.append($0) })
        let window = UUID()
        reports.windows.appeared(window, active: true)
        let report = UnkeptTextReport(
            item: "Plan", failures: [FlushReport.Failure(name: "Text", reason: "Not saved.")], files: [])
        reports.tell(report)
        #expect(!(await unsaved.flushAll(reportShown: true).canProceed))

        reports.closeWindow(window)
        await reports.answered()

        #expect(told.reports == [report], "An alert of its own is read before it goes.")
        #expect(await unsaved.flushAll(reportShown: true).canProceed)
    }

    @Test func aReportOutlivesTheWindowThatHeldIt() async {
        let told = Told()
        let reports = told.reporting
        let (first, second) = (UUID(), UUID())
        reports.windows.appeared(first, active: true)
        reports.windows.appeared(second, active: true)
        let report = UnkeptTextReport(
            item: "Plan", failures: [FlushReport.Failure(name: "Text", reason: "Not saved.")], files: [])

        reports.tell(report)
        #expect(reports.holder == second, "The window active last shows the report.")
        #expect(reports.current == report)

        reports.windows.activated(first)
        #expect(reports.holder == second, "The report stays where it appeared while that window is open.")

        reports.closeWindow(second)
        #expect(reports.holder == first, "It moves to the next window when its window closes.")
        #expect(reports.current == report)
        #expect(told.reports.isEmpty)

        reports.closeWindow(first)
        await reports.answered()
        #expect(reports.current == nil)
        #expect(told.reports == [report], "With no window open, it is shown in an alert of its own.")
    }

    @Test func aReportWithNoWindowOpenIsShownInAnAlertOfItsOwn() async {
        let told = Told()
        let report = UnkeptTextReport(item: "Plan", failures: [], files: [])

        told.reporting.tell(report)
        await told.reporting.answered()

        #expect(told.reports == [report])
        #expect(told.reporting.current == nil)
    }

    @Test func reportsWaitTheirTurnAndADismissalClearsOnlyItsOwn() {
        let reports = Told().reporting
        let window = UUID()
        reports.windows.appeared(window, active: true)
        let first = UnkeptTextReport(item: "One", failures: [], files: [])
        let second = UnkeptTextReport(item: "Two", failures: [], files: [])
        reports.tell(first)
        reports.tell(second)

        reports.dismiss(second.id)
        #expect(reports.current == first, "A dismissal meant for another report changes nothing.")
        reports.dismiss(first.id)
        #expect(reports.current == second)
        reports.dismiss(second.id)
        #expect(reports.current == nil)
    }

    @Test func closingKeepsTheTextAsItIsNowAndTheReportNamesThatFile() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item())
        document.answer = .refused("Your Marfa won’t take this change.")
        let unsaved = UnsavedText()
        let told = Told()
        let model = try Self.model(document, unsaved, scratch.rescue, told.reporting)
        await model.start()
        model.session.title = "A"
        await model.session.save()
        let first = try #require(scratch.files.first)

        model.session.title = "AB"
        #expect(model.session.hasTextNotKept)
        await model.close()

        #expect(scratch.texts == ["AB"], "Closing keeps the text as it is now.")
        let report = try #require(told.reports.first)
        #expect(report.files == scratch.files)
        #expect(!report.files.contains(first), "No report names a file that does not hold the text.")
    }

    // MARK: Whether the close asks first

    @Test func noTextIsNotKeptWhileItSavesOrOnceItIsSaved() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item())
        let editor = session(document, rescue: scratch.rescue)
        await editor.start()
        #expect(!editor.hasTextNotKept)

        editor.title = "Typed"
        #expect(!editor.hasTextNotKept, "Text waiting for its pause is not known to be refused.")
        await editor.save()
        #expect(!editor.hasTextNotKept)
    }

    @Test(arguments: [
        FakeDocument.Answer.refused("Your Marfa won’t take this change."),
        .held("The text is held."),
        .failure,
    ])
    func refusedOrHeldTextIsNotKeptUntilItSaves(_ answer: FakeDocument.Answer) async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item())
        document.answer = answer
        let editor = session(document, rescue: scratch.rescue)
        await editor.start()
        editor.title = "Typed"
        await editor.save()
        #expect(editor.hasTextNotKept)

        document.answer = .server
        await editor.tryAgain()
        #expect(!editor.hasTextNotKept)
    }

    @Test func aFailureEndsWhenANewerSaveOfThePartIsAccepted() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item())
        document.answer = .refused("Your Marfa won’t take this change.")
        let editor = session(document, rescue: scratch.rescue)
        await editor.start()
        editor.bodyEdited("A")
        await editor.save()
        #expect(editor.hasTextNotKept)
        #expect(scratch.texts == ["A"])

        document.answer = .server
        let held = Gate()
        document.answerGate = held
        editor.bodyEdited("AB")
        let saving = Task { await editor.save() }
        #expect(await eventually { document.saves.count == 2 })
        // Typed while “AB” saves.
        editor.bodyEdited("ABC")
        held.open()
        await saving.value

        #expect(document.current?.body == "AB")
        #expect(!editor.hasTextNotKept, "“A” was refused, but newer text is saved since: the close does not ask.")
        #expect(!editor.notices.contains { $0.kind == .refused }, "No notice says the text was refused.")
        #expect(scratch.files.isEmpty, "The file of the refused text is let go, as for saved text.")
    }

    @Test func textTypedSinceASaveBecameACopyIsNotKeptUntilTheItemsTextIsShown() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item(body: "Old"))
        let editor = session(document, rescue: scratch.rescue)
        await editor.start()
        editor.attach(FakePage())
        document.change(body: "Theirs", tell: false)
        editor.bodyEdited("Mine")
        let readsBefore = document.reads
        let held = Gate()
        document.readGate = held
        let saving = Task { await editor.save() }
        #expect(await eventually { document.reads > readsBefore })
        editor.bodyEdited("Mine and more")
        held.open()
        await saving.value
        try #require(editor.holdsTextOfACopy)
        #expect(editor.hasTextNotKept)
        #expect(editor.unkeptText.compactMap(\.file).count == 1)

        await editor.showItemText()
        #expect(!editor.hasTextNotKept)
    }

    @Test func textOnlyInAFileIsNotKeptUntilItsNoticeIsDismissed() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let editor = session(FakeDocument(item()), rescue: scratch.rescue)
        await editor.start()

        editor.keepRefusedText("Typed into a folded section")
        #expect(editor.hasTextNotKept)
        #expect(editor.unkeptText.compactMap(\.file) == scratch.files)

        let notice = try #require(editor.notices.first)
        editor.dismiss(notice)
        #expect(!editor.hasTextNotKept, "The person has read where it is.")
    }

    @Test func textTypedIntoADeletedItemIsNotKept() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item())
        let presence = ReportingDocument(document)
        let editor = session(presence, rescue: scratch.rescue)
        await editor.start()
        document.delete()
        presence.report(.gone)
        #expect(await eventually { editor.phase == .gone })
        #expect(!editor.hasTextNotKept, "Nothing was typed since.")

        editor.title = "Typed after it was deleted"
        #expect(editor.hasTextNotKept, "It cannot be saved, before its pause too.")
        await editor.save()
        #expect(editor.hasTextNotKept)
        #expect(editor.unkeptText.compactMap(\.file).count == 1)
    }
}
