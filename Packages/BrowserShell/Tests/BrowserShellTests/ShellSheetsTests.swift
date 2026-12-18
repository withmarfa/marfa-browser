import BrowserCore
import Foundation
import SwiftUI
import Testing

@testable import BrowserShell

/// The window's sheets and prompts, run with no `ShellModel`: what a sheet needs of its window is a few closures.
@MainActor
struct ShellSheetsTests {
    /// Where the sheets sent the window.
    @MainActor
    final class Went {
        var places: [Place] = []
    }

    /// What a test keeps of a Marfa whose window model is gone.
    private struct Marfa {
        let model: MarfaModel
        let backend: FakeBackend
        let unsaved: UnsavedText
        weak var shell: ShellModel?
    }

    private func marfa() throws -> Marfa {
        let rig = try Rig(world: [.make("a")])
        return Marfa(model: rig.marfa, backend: rig.backend, unsaved: rig.marfa.services.unsavedText, shell: rig.model)
    }

    private func makeSheets(_ marfa: Marfa, went: Went = Went()) -> ShellSheets {
        ShellSheets(
            marfa: marfa.model, page: PageModel(marfa: marfa.model),
            window: ShellSheets.Window(go: { went.places.append($0) }))
    }

    /// A New Collection sheet whose view has appeared, holding `text`.
    private func collectionSheet(_ sheets: ShellSheets, text: String) -> NameSheetModel {
        sheets.nameSheet = .newCollection
        let sheet = sheets.nameSheetModel(for: .newCollection)
        sheets.shownSheet.appeared(sheet)
        sheet.text = text
        return sheet
    }

    @Test func escapeThroughDismissingCancelsTheShownSheetAndKeepsNothing() async throws {
        let marfa = try marfa()
        try #require(marfa.shell == nil, "No window model is alive.")
        let sheets = makeSheets(marfa)
        let sheet = collectionSheet(sheets, text: "Project X")
        #expect(marfa.unsaved.count == 1)

        sheets.dismissing(\.nameSheet).wrappedValue = nil
        await sheets.shownSheet.went(sheet)?.value

        #expect(sheets.nameSheet == nil)
        #expect(marfa.unsaved.count == 0)
        #expect(marfa.backend.collectionsMade.isEmpty)
        #expect(await marfa.unsaved.flushAll(reportShown: true).canProceed)
        #expect(marfa.backend.collectionsMade.isEmpty)
    }

    @Test func theAppTakingASheetAwaySavesWhatItHolds() async throws {
        let marfa = try marfa()
        let sheets = makeSheets(marfa)
        let sheet = collectionSheet(sheets, text: "Project X")

        // The app closes a sheet by setting the property, never through the binding.
        sheets.nameSheet = nil
        await sheets.shownSheet.went(sheet)?.value

        #expect(marfa.backend.collectionsMade == ["Project X"])
        #expect(marfa.unsaved.count == 0)
    }

    @Test func aSavePutsTheWindowWhereTheSheetMadeItWhileTheSheetsLive() async throws {
        let marfa = try marfa()
        let went = Went()
        let sheets = makeSheets(marfa, went: went)

        let failure = await sheets.nameSheetSave(for: .newCollection)(NameSheetEntry(text: "Porto", query: nil), "key")

        #expect(failure == nil)
        #expect(marfa.backend.collectionsMade == ["Porto"])
        #expect(went.places.count == 1)
    }

    @Test func aSaveThatAnswersAfterItsWindowWentHoldsTheBackendOnly() async throws {
        let marfa = try marfa()
        let went = Went()
        var sheets: ShellSheets? = makeSheets(marfa, went: went)
        weak let gone = sheets
        let save = try #require(sheets).nameSheetSave(for: .newCollection)
        sheets = nil
        try #require(gone == nil, "The save holds none of the window's sheets.")

        let failure = await save(NameSheetEntry(text: "Porto", query: nil), "key")

        #expect(failure == nil)
        #expect(marfa.backend.collectionsMade == ["Porto"])
        #expect(went.places.isEmpty, "Nothing is left to go to a place.")
    }

    @Test func aRefusedSaveGivesItsReasonAndKeepsTheSheetsText() async throws {
        let marfa = try marfa()
        marfa.backend.organiseRefusal = "No."
        let sheets = makeSheets(marfa)
        let sheet = collectionSheet(sheets, text: "Project X")

        await sheet.submit()

        #expect(sheet.message == "No.")
        #expect(sheets.nameSheet == .newCollection)
        #expect(sheet.text == "Project X")
        #expect(marfa.unsaved.count == 1)
    }
}
