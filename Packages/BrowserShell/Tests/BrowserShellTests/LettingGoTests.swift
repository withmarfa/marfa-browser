import BrowserCore
import BrowserDesign
import Foundation
import Marfa
import Testing

@testable import BrowserShell

/// What the reports of text not kept were told.
@MainActor
final class ToldReports {
    var reports: [UnkeptTextReport] = []

    init(_ unsaved: UnsavedText) {
        unsaved.tellNotKept = { [weak self] in self?.reports.append($0) }
    }
}

/// Waits until `reached` holds, for up to ten seconds of its own turns, and fails when it does not.
///
/// The limit counts only the time the wait had its turns on the main actor. The tests run side by side there, and one
/// that holds the main actor up holds up the work `reached` waits for as much as the wait itself: counting the stall
/// would end the wait with that work a few turns from done.
@MainActor
func reach(_ reached: () -> Bool) async throws {
    let poll = Duration.milliseconds(10)
    var left = Duration.seconds(10)
    while left > .zero, !reached() {
        let asleep = ContinuousClock.now
        try await Task.sleep(for: poll)
        left -= min(ContinuousClock.now - asleep, poll * 5)
    }
    try #require(reached())
}

/// A save that answers only when the test lets it.
@MainActor
final class Gate {
    private var waiting: [CheckedContinuation<Void, Never>] = []
    private(set) var opened = false

    func wait() async {
        if opened { return }
        await withCheckedContinuation { waiting.append($0) }
    }

    func open() {
        opened = true
        for continuation in waiting { continuation.resume() }
        waiting = []
    }
}

/// A name sheet whose view goes, other than by Cancel or its main button, saves what it holds; what it cannot keep
/// stays registered and is reported at once with the text.
@MainActor
struct NameSheetLettingGoTests {
    private func sheet(
        _ unsaved: UnsavedText, refusal: String? = nil, gate: Gate? = nil, saved: SavedNames = SavedNames()
    ) -> NameSheetModel {
        let sheet = NameSheetModel(
            .newCollection, unsaved: unsaved,
            save: { text, _ in
                await gate?.wait()
                if refusal == nil { saved.names.append(text) }
                return refusal
            }, close: {})
        sheet.appear()
        return sheet
    }

    @MainActor final class SavedNames {
        var names: [String] = []
    }

    @Test func aSheetThatGoesWithTextSavesIt() async {
        let unsaved = UnsavedText()
        let told = ToldReports(unsaved)
        let saved = SavedNames()
        let sheet = sheet(unsaved, saved: saved)
        sheet.text = "Reading"

        await sheet.disappear()?.value

        #expect(saved.names == ["Reading"])
        #expect(unsaved.count == 0)
        #expect(told.reports.isEmpty)
    }

    @Test func aSheetThatGoesAndCannotSaveStaysAndIsReportedWithItsText() async throws {
        let unsaved = UnsavedText()
        let told = ToldReports(unsaved)
        let sheet = sheet(unsaved, refusal: "No.")
        sheet.text = "Reading"

        await sheet.disappear()?.value

        let report = try #require(told.reports.first)
        #expect(report.text == "Reading")
        #expect(report.failures == [.init(name: Words.newCollection, reason: "No.")])
        #expect(unsaved.count == 1)
        #expect(
            await unsaved.flushAll(reportShown: true).failures.map(\.name) == [Words.newCollection],
            "A quit still lists it.")
    }

    @Test func aSheetWhoseSaveNeverAnswersIsReportedAfterTheTimeLimit() async throws {
        let unsaved = UnsavedText(timeout: .milliseconds(50))
        let told = ToldReports(unsaved)
        let gate = Gate()
        let saved = SavedNames()
        let sheet = sheet(unsaved, gate: gate, saved: saved)
        sheet.text = "Reading"

        await sheet.disappear()?.value

        #expect(told.reports.first?.failures.map(\.reason) == ["It did not finish saving in time."])
        #expect(told.reports.first?.text == "Reading")
        #expect(unsaved.count == 1)
        gate.open()
        try await reach { unsaved.count == 0 }
        #expect(saved.names == ["Reading"])
        #expect(unsaved.count == 0, "The save landed, so a quit has nothing to ask about.")
    }

    @Test func aCancelledSheetKeepsAndReportsNothing() async {
        let unsaved = UnsavedText()
        let told = ToldReports(unsaved)
        let saved = SavedNames()
        let sheet = sheet(unsaved, saved: saved)
        sheet.text = "Reading"

        sheet.cancel()
        await sheet.disappear()?.value

        #expect(saved.names.isEmpty)
        #expect(unsaved.count == 0)
        #expect(told.reports.isEmpty)
    }

    @Test func aSaveAfterTheSheetWentDoesNotCloseAnotherSheet() async {
        let unsaved = UnsavedText()
        _ = ToldReports(unsaved)
        var closes = 0
        let answers = Refusals(["No.", nil])
        let sheet = NameSheetModel(
            .newCollection, unsaved: unsaved, save: { _, _ in answers.next() }, close: { closes += 1 })
        sheet.appear()
        sheet.text = "Reading"
        await sheet.disappear()?.value

        #expect(await unsaved.flushAll(reportShown: true).canProceed, "The quit's flush saved it.")
        #expect(closes == 0, "The sheet had gone: closing now would close whatever sheet shows.")
        #expect(unsaved.count == 0)
    }
}

/// Answers each save with the refusals in turn, then with the last.
@MainActor
final class Refusals {
    private var answers: [String?]

    init(_ answers: [String?]) {
        self.answers = answers
    }

    func next() -> String? {
        answers.count > 1 ? answers.removeFirst() : answers[0]
    }
}

/// The Change Type sheet as it goes: it changes the type with what was typed, or reports it.
@MainActor
struct ChangeTypeLettingGoTests {
    private let plant = TypeEntry(id: "app.plant", label: "Plant", plural: "Plants")

    private func sheet(_ unsaved: UnsavedText, refusal: String? = nil, gate: Gate? = nil, changed: Changes = Changes())
        async throws -> ChangeTypeModel
    {
        let model = ChangeTypeModel(
            types: [plant], unsaved: unsaved, current: { "core.note" },
            read: { _ in [RequiredField(name: "species", label: "Species")] },
            save: { type, values in
                await gate?.wait()
                if refusal == nil { changed.types.append(type) }
                return refusal
            }, close: {})
        model.appear()
        for _ in 0..<200 where model.current == nil { try await Task.sleep(for: .milliseconds(5)) }
        model.selected = "app.plant"
        for _ in 0..<200 where model.isReading || model.fields.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        model.values["species"] = "Pteridium"
        return model
    }

    @MainActor final class Changes {
        var types: [String] = []
    }

    @Test func aSheetThatGoesWithValuesChangesTheType() async throws {
        let unsaved = UnsavedText()
        let told = ToldReports(unsaved)
        let changed = Changes()
        let sheet = try await sheet(unsaved, changed: changed)

        await sheet.disappear()?.value

        #expect(changed.types == ["app.plant"])
        #expect(unsaved.count == 0)
        #expect(told.reports.isEmpty)
    }

    @Test func aSheetThatGoesAndIsRefusedStaysAndIsReportedWithWhatWasTyped() async throws {
        let unsaved = UnsavedText()
        let told = ToldReports(unsaved)
        let sheet = try await sheet(unsaved, refusal: "No.")

        await sheet.disappear()?.value

        let report = try #require(told.reports.first)
        #expect(report.failures == [.init(name: Words.changeType, reason: "No.")])
        #expect(report.text?.contains("Pteridium") == true)
        #expect(unsaved.count == 1)
    }

    @Test func aSheetWhoseChangeNeverAnswersIsReportedAfterTheTimeLimit() async throws {
        let unsaved = UnsavedText(timeout: .milliseconds(50))
        let told = ToldReports(unsaved)
        let gate = Gate()
        let sheet = try await sheet(unsaved, gate: gate)

        await sheet.disappear()?.value

        #expect(told.reports.first?.failures.map(\.reason) == ["It did not finish saving in time."])
        #expect(unsaved.count == 1)
        gate.open()
        try await reach { unsaved.count == 0 }
    }

    @Test func aCancelledSheetKeepsAndReportsNothing() async throws {
        let unsaved = UnsavedText()
        let told = ToldReports(unsaved)
        let changed = Changes()
        let sheet = try await sheet(unsaved, changed: changed)

        sheet.cancel()
        await sheet.disappear()?.value

        #expect(changed.types.isEmpty)
        #expect(unsaved.count == 0)
        #expect(told.reports.isEmpty)
    }
}

/// The tag picker as it goes: what was typed is a search and goes with it; a write the person chose is waited for,
/// sent once, and reported if it fails.
@MainActor
struct TagPickerLettingGoTests {
    private let use = [TagUse(name: "travel", count: 61)]
    private let newRow = TagPickerRow(id: TagPickerModel.newID, kind: .new(name: "lisbon-2027"))

    private func picker(_ unsaved: UnsavedText, refusal: String? = nil, gate: Gate? = nil, made: Made = Made())
        -> TagPickerModel
    {
        TagPickerModel(
            itemID: "a", have: [], use: use, unsaved: unsaved,
            setTag: { tag, on in
                made.sent.append("\(on ? "+" : "-")\(tag)")
                await gate?.wait()
                if refusal == nil { made.calls.append("\(on ? "+" : "-")\(tag)") }
                return refusal
            })
    }

    @MainActor final class Made {
        /// Every write sent, refused ones included.
        var sent: [String] = []
        /// The writes kept.
        var calls: [String] = []
    }

    @Test(arguments: ["trav", "lisbon-2027"])
    func whatWasTypedIsASearchAndGoesWithThePicker(_ typed: String) async {
        let unsaved = UnsavedText()
        let told = ToldReports(unsaved)
        let made = Made()
        let picker = picker(unsaved, made: made)
        picker.query = typed
        #expect(unsaved.count == 0, "Typing is a search, not data.")
        #expect(await unsaved.flushAll(reportShown: true).canProceed)

        await picker.disappear()?.value

        #expect(made.sent.isEmpty, "No tag “\(typed)” is made as the picker goes.")
        #expect(unsaved.count == 0)
        #expect(told.reports.isEmpty)
    }

    @Test func aChosenWriteIsRegisteredOnlyWhileItIsUnderWay() async throws {
        let unsaved = UnsavedText()
        let gate = Gate()
        let made = Made()
        let picker = picker(unsaved, gate: gate, made: made)
        picker.query = "lisbon-2027"

        let choosing = Task { await picker.choose(newRow) }
        try await reach { made.sent.count == 1 }
        #expect(unsaved.count == 1)
        gate.open()
        await choosing.value

        #expect(made.calls == ["+lisbon-2027"])
        #expect(unsaved.count == 0)
        #expect(picker.query.isEmpty)
    }

    @Test func aQuitWaitsForAChosenWriteAndNeverSendsItAgain() async throws {
        let unsaved = UnsavedText()
        let gate = Gate()
        let made = Made()
        let picker = picker(unsaved, gate: gate, made: made)
        picker.query = "lisbon-2027"

        let choosing = Task { await picker.choose(newRow) }
        try await reach { made.sent.count == 1 }
        let quit = Task { await unsaved.flushAll(reportShown: true) }
        let second = Task { await unsaved.flushAll(reportShown: true) }
        try await Task.sleep(for: .milliseconds(20))
        gate.open()

        #expect(await quit.value.canProceed)
        #expect(await second.value.canProceed)
        await choosing.value
        #expect(made.sent == ["+lisbon-2027"], "Every flush waited for the one write.")
        #expect(unsaved.count == 0)
    }

    @Test func aPickerThatGoesWhileAWriteIsUnderWayLetsItFinish() async throws {
        let unsaved = UnsavedText()
        let told = ToldReports(unsaved)
        let gate = Gate()
        let made = Made()
        let picker = picker(unsaved, gate: gate, made: made)
        picker.query = "lisbon-2027"

        let choosing = Task { await picker.choose(newRow) }
        try await reach { made.sent.count == 1 }
        let going = picker.disappear()
        gate.open()
        await going?.value
        await choosing.value

        #expect(made.sent == ["+lisbon-2027"])
        #expect(made.calls == ["+lisbon-2027"])
        #expect(unsaved.count == 0)
        #expect(told.reports.isEmpty)
    }

    @Test func aPickerThatGoesAndIsRefusedStaysAndIsReportedWithTheName() async throws {
        let unsaved = UnsavedText()
        let told = ToldReports(unsaved)
        let gate = Gate()
        let made = Made()
        let picker = picker(unsaved, refusal: "No.", gate: gate, made: made)
        picker.query = "lisbon-2027"

        let choosing = Task { await picker.choose(newRow) }
        try await reach { made.sent.count == 1 }
        let going = picker.disappear()
        gate.open()
        await going?.value
        await choosing.value

        let report = try #require(told.reports.first)
        #expect(report.text == "lisbon-2027")
        #expect(report.failures == [.init(name: Words.addingTag("lisbon-2027"), reason: "No.")])
        #expect(unsaved.count == 1)
        #expect(await unsaved.flushAll(reportShown: true).failures.map(\.reason) == ["No."], "A quit still lists it.")
        #expect(made.sent.count == 1, "The quit did not send it again.")
    }

    @Test func aPickerWhoseWriteNeverAnswersIsReportedAfterTheTimeLimit() async throws {
        let unsaved = UnsavedText(timeout: .milliseconds(50))
        let told = ToldReports(unsaved)
        let gate = Gate()
        let made = Made()
        let picker = picker(unsaved, gate: gate, made: made)
        picker.query = "lisbon-2027"

        let choosing = Task { await picker.choose(newRow) }
        try await reach { made.sent.count == 1 }
        await picker.disappear()?.value

        #expect(told.reports.first?.failures.map(\.reason) == ["It did not finish saving in time."])
        #expect(unsaved.count == 1)
        gate.open()
        await choosing.value
        try await reach { unsaved.count == 0 }
        #expect(made.calls == ["+lisbon-2027"])
    }

    @Test func aWriteThatFailedWhileThePickerShowedIsNotReportedAgain() async {
        let unsaved = UnsavedText()
        let told = ToldReports(unsaved)
        let picker = picker(unsaved, refusal: "No.")

        await picker.choose(TagPickerRow(id: "travel", kind: .tag(name: "travel", count: 61, mark: .off)))
        #expect(picker.problem?.contains("No.") == true, "The picker said why.")
        await picker.disappear()?.value

        #expect(unsaved.count == 0)
        #expect(told.reports.isEmpty)
    }
}

/// A property's control whose page went keeps its value or sets it aside, and gives up waiting after the time limit.
@MainActor
struct PropertyLeavingTests {
    @Test func aSaveThatNeverAnswersIsSetAsideAfterTheTimeLimitAndSettlesWhenItLands() async throws {
        let backend = FakeBackend()
        let unsaved = UnsavedText(timeout: .milliseconds(50))
        let setAside = SetAsideChanges(editing: backend, unsaved: unsaved)
        let model = PropertyEditModel(editing: backend, unsaved: unsaved, setAside: setAside)
        var saved = 0
        let (gate, open) = AsyncStream<Void>.makeStream()
        backend.holdNextProperty = gate
        await model.begin(
            itemID: "a", itemType: "core.note", itemName: "Trip", name: "place", label: "Place",
            field: PropertyField(name: "place", kind: .text), value: .string("Lisbon"), version: 3,
            words: { $0?.string }, saved: { saved += 1 })
        model.set(.text("Porto"))

        await model.leave()

        #expect(model.draft == nil, "The page has gone; the control does not wait.")
        #expect(setAside.items.count == 1)
        #expect(setAside.items.first?.problem == Words.didNotFinishInTime)
        #expect(unsaved.count == 1, "Only the change set aside is listed.")

        open.yield()
        open.finish()
        try await reach { setAside.items.isEmpty && saved == 1 }
        #expect(setAside.items.isEmpty, "The write landed, so nothing is set aside.")
        #expect(unsaved.count == 0)
        #expect(backend.propertiesSet.count == 1, "Nothing was written twice.")
        #expect(saved == 1)
    }

    @Test func tryAgainOnAChangeStillSavingWaitsForThatSave() async throws {
        let backend = FakeBackend()
        let unsaved = UnsavedText(timeout: .milliseconds(50))
        let setAside = SetAsideChanges(editing: backend, unsaved: unsaved)
        let model = PropertyEditModel(editing: backend, unsaved: unsaved, setAside: setAside)
        let (gate, open) = AsyncStream<Void>.makeStream()
        backend.holdNextProperty = gate
        await model.begin(
            itemID: "a", itemType: "core.note", itemName: "Trip", name: "place", label: "Place",
            field: PropertyField(name: "place", kind: .text), value: .string("Lisbon"), version: 3,
            words: { $0?.string }, saved: {})
        model.set(.text("Porto"))
        await model.leave()
        let id = try #require(setAside.items.first?.id)

        let retry = Task { await setAside.retry(id) }
        open.yield()
        open.finish()

        #expect(await retry.value == .kept)
        #expect(backend.propertiesSet.count == 1)
    }
}
