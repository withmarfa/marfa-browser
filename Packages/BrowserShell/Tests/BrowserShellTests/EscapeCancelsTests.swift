import BrowserCore
import Foundation
import SwiftUI
import TestSupport
import Testing

@testable import BrowserShell

/// Escape on a name or Change Type sheet keeps nothing, as Cancel does, while a sheet the app takes away saves.
///
/// SwiftUI dismisses a sheet on Escape by setting its binding to `nil`, so these tests set the binding the window
/// presents the sheet with, then let the sheet's view go, in the order SwiftUI does.
@MainActor
struct EscapeCancelsTests {
    private func rig() throws -> Rig {
        let rig = try Rig(world: [.make("a")])
        rig.model.sync()
        return rig
    }

    /// A New Collection sheet whose view has appeared, holding `text`.
    private func collectionSheet(_ rig: Rig, text: String) -> NameSheetModel {
        rig.model.perform(.newCollection)
        let sheet = rig.model.sheets.nameSheetModel(for: .newCollection)
        rig.model.sheets.shownSheet.appeared(sheet)
        sheet.text = text
        return sheet
    }

    @Test func escapeOnANameSheetKeepsNothingAndTakesItOffTheList() async throws {
        let rig = try rig()
        let unsaved = rig.model.services.unsavedText
        let sheet = collectionSheet(rig, text: "Project X")
        #expect(unsaved.count == 1)

        rig.model.sheets.dismissing(\.nameSheet).wrappedValue = nil
        await rig.model.sheets.shownSheet.went(sheet)?.value

        #expect(rig.model.sheets.nameSheet == nil)
        #expect(unsaved.count == 0)
        #expect(rig.backend.collectionsMade.isEmpty)
        #expect(await unsaved.flushAll(reportShown: true).canProceed)
        #expect(rig.backend.collectionsMade.isEmpty)
    }

    @Test(arguments: [
        NameSheetKind.saveAsView, .renameCollection(id: "c1", current: "Reading", version: 2), .addWebAddress,
    ])
    func escapeKeepsNothingOnEveryNameSheet(_ kind: NameSheetKind) async throws {
        let rig = try rig()
        rig.model.sheets.nameSheet = kind
        let sheet = rig.model.sheets.nameSheetModel(for: kind)
        rig.model.sheets.shownSheet.appeared(sheet)
        sheet.text = kind == .addWebAddress ? "https://example.com/escape" : "Escape"

        rig.model.sheets.dismissing(\.nameSheet).wrappedValue = nil
        await rig.model.sheets.shownSheet.went(sheet)?.value

        #expect(rig.model.services.unsavedText.count == 0)
        #expect(rig.backend.savedViews.isEmpty)
        #expect(rig.backend.renamedCollections.isEmpty)
        #expect(rig.backend.addresses.isEmpty)
    }

    @Test func aNameSheetTheAppTakesAwaySavesWhatItHolds() async throws {
        let rig = try rig()
        let sheet = collectionSheet(rig, text: "Project X")

        // The app closes a sheet by setting the property, never through the window's binding.
        rig.model.sheets.nameSheet = nil
        await rig.model.sheets.shownSheet.went(sheet)?.value

        #expect(rig.backend.collectionsMade == ["Project X"])
        #expect(rig.model.services.unsavedText.count == 0)
    }

    @Test func aDismissalAfterTheSheetWentReachesNoSheet() async throws {
        let rig = try rig()
        let unsaved = rig.model.services.unsavedText
        rig.backend.organiseRefusal = "No."
        let told = ToldReports(unsaved)
        let sheet = collectionSheet(rig, text: "Project X")
        rig.model.sheets.nameSheet = nil
        await rig.model.sheets.shownSheet.went(sheet)?.value
        #expect(unsaved.count == 1)
        #expect(told.reports.count == 1)

        // A later sheet dismissed with Escape must not take the earlier sheet's report off the list.
        rig.model.perform(.newCollection)
        rig.model.sheets.dismissing(\.nameSheet).wrappedValue = nil

        #expect(unsaved.count == 1)
    }

    @Test func escapeWhileASaveIsUnderWayLetsTheSaveFinish() async throws {
        let rig = try rig()
        let (gate, open) = AsyncStream<Void>.makeStream()
        rig.backend.writeGate = gate
        let sheet = collectionSheet(rig, text: "Project X")
        let submitting = Task { await sheet.submit() }
        try await reach { rig.backend.writesStarted == 1 }

        rig.model.sheets.dismissing(\.nameSheet).wrappedValue = nil
        let going = rig.model.sheets.shownSheet.went(sheet)
        #expect(rig.model.services.unsavedText.count == 1)
        open.yield()
        open.finish()
        await submitting.value
        await going?.value

        #expect(rig.backend.collectionsMade == ["Project X"])
        #expect(rig.model.services.unsavedText.count == 0)
    }

    @Test func theBindingSetsAndShowsTheSheetAsTheProperty() throws {
        let rig = try rig()
        let binding = rig.model.sheets.dismissing(\.nameSheet)
        binding.wrappedValue = .newCollection
        #expect(rig.model.sheets.nameSheet == .newCollection)
        #expect(binding.wrappedValue == .newCollection)
    }

    // MARK: Change Type

    private let plant = TypeEntry(id: "app.plant", label: "Plant", plural: "Plants")
    private let note = TypeEntry(id: "core.note", label: "Note", plural: "Notes")

    /// A Change Type sheet whose view has appeared, with Plant chosen and its species typed.
    private func changeTypeSheet(_ rig: Rig) async throws -> ChangeTypeModel {
        rig.backend.typeList = [plant, note]
        rig.backend.fieldsByType["app.plant"] = [RequiredField(name: "species", label: "Species")]
        rig.backend.bases["a"] = ItemBasis(type: "core.note", title: "Fern", version: 3)
        await rig.marfa.catalog.read()
        rig.model.page.click(0, command: false, shift: false)
        rig.model.perform(.changeType)
        let target = try #require(rig.model.sheets.changeTypeTarget)
        let sheet = rig.model.sheets.changeTypeModel(for: target)
        rig.model.sheets.shownSheet.appeared(sheet)
        try await reach { sheet.current != nil && !sheet.isReading }
        sheet.selected = "app.plant"
        try await reach { !sheet.isReading && !sheet.fields.isEmpty }
        sheet.values["species"] = "Pteridium"
        return sheet
    }

    @Test func escapeOnChangeTypeKeepsTheItemsType() async throws {
        let rig = try rig()
        let sheet = try await changeTypeSheet(rig)

        rig.model.sheets.dismissing(\.changeTypeTarget).wrappedValue = nil
        await rig.model.sheets.shownSheet.went(sheet)?.value

        #expect(rig.model.sheets.changeTypeTarget == nil)
        #expect(rig.backend.changedTypes.isEmpty)
        #expect(rig.model.services.unsavedText.count == 0)
    }

    @Test func aChangeTypeSheetTheAppTakesAwayChangesTheType() async throws {
        let rig = try rig()
        let sheet = try await changeTypeSheet(rig)

        rig.model.sheets.changeTypeTarget = nil
        await rig.model.sheets.shownSheet.went(sheet)?.value

        #expect(rig.backend.changedTypes.map(\.type) == ["app.plant"])
        #expect(rig.backend.changedTypes.first?.fields == ["species": "Pteridium"])
        #expect(rig.model.services.unsavedText.count == 0)
    }
}
