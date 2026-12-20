import BrowserCore
import Foundation
import Testing

@testable import BrowserShell

@MainActor
struct NameSheetTests {
    /// A model with a New Collection sheet open, whose saves fail where `failing` says.
    private func collectionSheet(failing: Bool = false) throws -> (Rig, NameSheetModel) {
        let rig = try Rig(world: [.make("a")])
        rig.backend.organiseRefusal = failing ? "No." : nil
        rig.model.sync()
        rig.model.perform(.newCollection)
        let sheet = rig.model.sheets.nameSheetModel(for: .newCollection)
        sheet.appear()
        return (rig, sheet)
    }

    @Test func theMainButtonIsUnavailableUntilTheSheetHasWhatItNeeds() {
        for kind in [NameSheetKind.saveAsView, .newCollection, .addWebAddress] {
            #expect(!kind.accepts(""))
            #expect(!kind.accepts("  \n "))
        }
        #expect(NameSheetKind.newCollection.accepts("Lisbon, May 2027"))
        let rename = NameSheetKind.renameCollection(id: "c1", current: "Reading", version: 2)
        #expect(rename.startingText == "Reading")
        #expect(!rename.accepts(" Reading "))
        #expect(rename.accepts("Reading list"))
        #expect(NameSheetKind.newCollection.startingText.isEmpty)
    }

    /// New View's Create waits for each condition's value: a condition that still reads Choose selects nothing.
    @Test func newViewCreatesOnlyOnceEveryConditionHasItsValue() {
        let sheet = NameSheetModel(.newView, unsaved: UnsavedText(), save: { _, _ in nil }, close: {})
        sheet.text = "Reading"
        #expect(sheet.canSubmit)
        sheet.conditions?.add(.tag)
        #expect(!sheet.canSubmit)
        let id = sheet.conditions?.conditions.first?.id
        sheet.conditions?.conditions[0].value = "books"
        #expect(sheet.canSubmit)
        sheet.conditions?.add(.tier)
        #expect(!sheet.canSubmit)
        if let id { sheet.conditions?.remove(id) }
        #expect(!sheet.canSubmit)
    }

    @Test func aWebAddressMustBeOneBeforeItCanBeSaved() {
        let kind = NameSheetKind.addWebAddress
        #expect(kind.accepts(" https://www.timeout.com/lisbon "))
        #expect(kind.accepts("http://example.com"))
        #expect(kind.accepts("timeout.com"))
        for text in ["timeout", "ftp://example.com", "https://", "not a link", "mailto:a@b.example"] {
            #expect(!kind.accepts(text), "\(text) was accepted")
            #expect(kind.problem(with: text) == ShellWords.notAWebAddress.string)
        }
        #expect(kind.problem(with: "") == nil)
        #expect(NameSheetKind.newCollection.problem(with: "anything") == nil)
    }

    @Test func theSheetShowsTheAddressItSavesWhereItDiffersFromWhatWasTyped() {
        let kind = NameSheetKind.addWebAddress
        #expect(kind.note(for: " Example.com/Lisbon ") == ShellWords.savesAs("https://example.com/Lisbon"))
        #expect(kind.note(for: "https://example.com/lisbon") == nil)
        #expect(kind.note(for: "timeout") == nil)
        #expect(NameSheetKind.newCollection.note(for: "example.com") == nil)
    }

    @Test func cancellingKeepsNothingAndSavesNothing() async throws {
        let (rig, sheet) = try collectionSheet()
        sheet.text = "Reading"
        sheet.cancel()
        #expect(sheet.text.isEmpty)
        #expect(rig.backend.collectionsMade.isEmpty)
        #expect(rig.model.sheets.nameSheet == nil)
        #expect(rig.model.services.unsavedText.count == 0)
        let report = await rig.model.services.unsavedText.flushAll(reportShown: true)
        #expect(report.canProceed)
        #expect(rig.backend.collectionsMade.isEmpty)
    }

    @Test func aFailedSaveKeepsTheTextAndSaysWhy() async throws {
        let (rig, sheet) = try collectionSheet(failing: true)
        sheet.text = "Reading"
        await sheet.submit()
        #expect(sheet.text == "Reading")
        #expect(sheet.message == "No.")
        #expect(sheet.canSubmit)
        #expect(rig.model.services.unsavedText.count == 1)

        rig.backend.organiseRefusal = nil
        await sheet.submit()
        #expect(sheet.message == nil)
        #expect(rig.model.services.unsavedText.count == 0)
    }

    @Test func theSheetIsOnTheListOfUnsavedTextWhileItIsOpen() async throws {
        let (rig, sheet) = try collectionSheet()
        #expect(rig.model.services.unsavedText.count == 1)
        sheet.appear()
        #expect(rig.model.services.unsavedText.count == 1)
        await sheet.disappear()?.value
        #expect(rig.model.services.unsavedText.count == 0)
    }

    @Test func aQuitSavesWhatTheSheetHoldsOrStopsWhenItCannot() async throws {
        let (rig, sheet) = try collectionSheet()
        #expect(await rig.model.services.unsavedText.flushAll(reportShown: true).canProceed)
        #expect(rig.backend.collectionsMade.isEmpty)

        sheet.text = "Reading"
        #expect(await rig.model.services.unsavedText.flushAll(reportShown: true).canProceed)
        #expect(rig.backend.collectionsMade == ["Reading"])
        #expect(rig.model.sheets.nameSheet == nil)

        let (failing, other) = try collectionSheet(failing: true)
        other.text = "Reading"
        let report = await failing.model.services.unsavedText.flushAll(reportShown: true)
        #expect(!report.canProceed)
        #expect(other.text == "Reading")
    }

    @Test func aWebAddressThatIsNotOneStopsAQuit() async {
        let unsaved = UnsavedText()
        let sheet = NameSheetModel(.addWebAddress, unsaved: unsaved, save: { _, _ in nil }, close: {})
        sheet.appear()
        sheet.text = "timeout"
        let report = await unsaved.flushAll(reportShown: true)
        #expect(report.failures.map(\.reason) == [ShellWords.notAWebAddress.string])
        #expect(sheet.text == "timeout")
    }
}
