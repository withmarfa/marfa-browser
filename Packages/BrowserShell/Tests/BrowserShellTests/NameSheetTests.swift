import BrowserCore
import Foundation
import Testing

@testable import BrowserShell

@MainActor
struct NameSheetTests {
    /// A model with one item selected and an Add Tag sheet open over it.
    private func tagSheet(failing: Set<String> = []) -> (Rig, NameSheetModel) {
        let rig = Rig(world: [.make("a"), .make("b")])
        rig.backend.failing = failing
        rig.model.sync()
        rig.model.click(1, command: false, shift: false)
        rig.model.perform(.addTag)
        let sheet = rig.model.nameSheetModel(for: .addTag(count: 1))!
        sheet.appear()
        return (rig, sheet)
    }

    @Test func aCommandThatAddsATagOpensTheSheetForTheSelectedItems() {
        let rig = Rig(world: [.make("a"), .make("b")])
        rig.model.sync()
        rig.model.selectAll()
        rig.model.perform(.addTag)
        #expect(rig.model.nameSheet == .addTag(count: 2))
    }

    @Test func theMainButtonIsUnavailableUntilTheSheetHasWhatItNeeds() {
        for kind in [NameSheetKind.addTag(count: 1), .saveAsView, .newCollection, .addWebAddress] {
            #expect(!kind.accepts(""))
            #expect(!kind.accepts("  \n "))
        }
        #expect(NameSheetKind.newCollection.accepts("Lisbon, May 2027"))
        #expect(NameSheetKind.renameCollection(current: "Reading").startingText == "Reading")
        #expect(NameSheetKind.newCollection.startingText.isEmpty)
    }

    @Test func aWebAddressMustBeOneBeforeItCanBeSaved() {
        let kind = NameSheetKind.addWebAddress
        #expect(kind.accepts(" https://www.timeout.com/lisbon "))
        #expect(kind.accepts("http://example.com"))
        for text in ["timeout.com", "ftp://example.com", "https://", "not a link"] {
            #expect(!kind.accepts(text), "\(text) was accepted")
            #expect(kind.problem(with: text) == Words.notAWebAddress)
        }
        #expect(kind.problem(with: "") == nil)
        #expect(NameSheetKind.newCollection.problem(with: "anything") == nil)
    }

    @Test func savingAddsTheTrimmedTagToTheSelectedItemOnlyAndClosesTheSheet() async {
        let (rig, sheet) = tagSheet()
        sheet.text = "  later \n"
        #expect(sheet.canSubmit)
        await sheet.submit()
        #expect(rig.backend.applied.last?.0 == .addTag("later"))
        #expect(rig.backend.applied.last?.1 == ["b"])
        #expect(rig.model.nameSheet == nil)
        #expect(rig.model.services.unsavedText.count == 0)
        #expect(rig.model.notice?.text == "Tagged later.")
    }

    @Test func cancellingKeepsNothingAndSavesNothing() async {
        let (rig, sheet) = tagSheet()
        sheet.text = "later"
        sheet.cancel()
        #expect(sheet.text.isEmpty)
        #expect(rig.backend.applied.isEmpty)
        #expect(rig.model.nameSheet == nil)
        #expect(rig.model.services.unsavedText.count == 0)
        let report = await rig.model.services.unsavedText.flushAll()
        #expect(report.canProceed)
        #expect(rig.backend.applied.isEmpty)
    }

    @Test func aFailedSaveKeepsTheTextAndSaysWhy() async {
        let (rig, sheet) = tagSheet(failing: ["b"])
        sheet.text = "later"
        await sheet.submit()
        #expect(sheet.text == "later")
        #expect(sheet.message == "No.")
        #expect(sheet.canSubmit)
        #expect(rig.model.services.unsavedText.count == 1)
        #expect(rig.model.notice?.text == nil)

        rig.backend.failing = []
        await sheet.submit()
        #expect(sheet.message == nil)
        #expect(rig.model.services.unsavedText.count == 0)
    }

    @Test func aSheetWithNothingSelectedSaysSoInsteadOfClosing() async {
        let rig = Rig(world: [.make("a")])
        rig.model.sync()
        let sheet = rig.model.nameSheetModel(for: .addTag(count: 0))!
        sheet.text = "later"
        await sheet.submit()
        #expect(sheet.message == Words.nothingSelected)
        #expect(sheet.text == "later")
    }

    @Test func theSheetIsOnTheListOfUnsavedTextWhileItIsOpen() {
        let (rig, sheet) = tagSheet()
        #expect(rig.model.services.unsavedText.count == 1)
        sheet.appear()
        #expect(rig.model.services.unsavedText.count == 1)
        sheet.disappear()
        #expect(rig.model.services.unsavedText.count == 0)
    }

    @Test func aQuitSavesWhatTheSheetHoldsOrStopsWhenItCannot() async {
        let (rig, sheet) = tagSheet()
        #expect(await rig.model.services.unsavedText.flushAll().canProceed)
        #expect(rig.backend.applied.isEmpty)

        sheet.text = "later"
        #expect(await rig.model.services.unsavedText.flushAll().canProceed)
        #expect(rig.backend.applied.last?.0 == .addTag("later"))
        #expect(rig.model.nameSheet == nil)

        let (failing, other) = tagSheet(failing: ["b"])
        other.text = "later"
        let report = await failing.model.services.unsavedText.flushAll()
        #expect(!report.canProceed)
        #expect(other.text == "later")
    }

    @Test func aWebAddressThatIsNotOneStopsAQuit() async {
        let unsaved = UnsavedText()
        let sheet = NameSheetModel(.addWebAddress, unsaved: unsaved, save: { _ in nil }, close: {})
        sheet.appear()
        sheet.text = "timeout.com"
        let report = await unsaved.flushAll()
        #expect(report.failures.map(\.reason) == [Words.notAWebAddress])
        #expect(sheet.text == "timeout.com")
    }

    @Test func aSheetWhoseActionDoesNotExistYetIsNotMade() {
        let rig = Rig()
        for kind in [NameSheetKind.saveAsView, .newCollection, .renameCollection(current: "x"), .addWebAddress] {
            #expect(rig.model.nameSheetModel(for: kind) == nil)
        }
    }
}
