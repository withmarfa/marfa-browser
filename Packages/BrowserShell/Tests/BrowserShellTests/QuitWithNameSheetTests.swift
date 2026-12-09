import BrowserCore
import Foundation
import SwiftUI
import Testing

@testable import BrowserShell

/// A quit with text in a name sheet sends the sheet's write once, under one key, however the quit and the sheet's view
/// going meet, and a quit that the save stops says why.
@MainActor
struct QuitWithNameSheetTests {
    @MainActor final class Asked {
        var reports: [FlushReport] = []
        var quits = false
    }

    private func rig() -> Rig {
        let rig = Rig(world: [.make("a")])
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

    private func quit(_ rig: Rig, asked: Asked = Asked()) -> QuitDecision {
        let unsaved = rig.model.services.unsavedText
        return QuitDecision(
            text: unsaved, flush: { await unsaved.flushAll(reportShown: true) }, signOutIsRunning: { false },
            work: QuitDecision.Work(isUnderWay: { false }, askToStop: { true }, stop: {}),
            askQuitAnyway: { report in
                asked.reports.append(report)
                return asked.quits
            })
    }

    /// The quit ends the sheet as SwiftUI does: through its binding, then its view goes.
    private func quitEndsTheSheet(_ rig: Rig, _ sheet: NameSheetModel) -> Task<Void, Never>? {
        rig.model.sheets.dismissing(\.nameSheet).wrappedValue = nil
        return rig.model.sheets.shownSheet.went(sheet)
    }

    @Test func aQuitWhileANewCollectionSaveIsUnderWaySendsOneCreate() async throws {
        let rig = rig()
        let (gate, open) = AsyncStream<Void>.makeStream()
        rig.backend.writeGate = gate
        let sheet = collectionSheet(rig, text: "352 Lisbon")
        let submitting = Task { await sheet.submit() }
        try await reach { rig.backend.writesStarted == 1 }

        let quit = quit(rig)
        #expect(quit.start())
        let deciding = Task { await quit.decide() }
        #expect(!quit.start())
        let going = quitEndsTheSheet(rig, sheet)
        open.yield()
        open.finish()

        #expect(await deciding.value)
        await submitting.value
        await going?.value
        #expect(rig.backend.writesStarted == 1)
        #expect(rig.backend.collectionsMade == ["352 Lisbon"])
        #expect(rig.model.services.unsavedText.count == 0)
    }

    @Test func theQuitsSaveAndTheViewGoingTogetherSendOneCreateUnderOneKey() async throws {
        let rig = rig()
        let (gate, open) = AsyncStream<Void>.makeStream()
        rig.backend.writeGate = gate
        let sheet = collectionSheet(rig, text: "352 Porto")

        let quit = quit(rig)
        quit.start()
        let deciding = Task { await quit.decide() }
        try await reach { rig.backend.writesStarted == 1 }
        let going = quitEndsTheSheet(rig, sheet)
        open.yield()
        open.finish()

        #expect(await deciding.value)
        await going?.value
        #expect(rig.backend.collectionIDs.count == 1)
        #expect(rig.backend.collectionsMade == ["352 Porto"])
        #expect(rig.model.services.unsavedText.count == 0)
    }

    @Test func aSheetTheQuitEndsBeforeItsSaveSavesItAndKeepsNothingBack() async {
        let rig = rig()
        let sheet = collectionSheet(rig, text: "352 Faro")
        let quit = quit(rig)
        quit.start()

        await quitEndsTheSheet(rig, sheet)?.value
        #expect(await quit.decide())
        #expect(rig.backend.collectionsMade == ["352 Faro"])
        #expect(rig.model.services.unsavedText.count == 0)
    }

    @Test func aFailedSaveStopsTheQuitWithItsReasonAndTheNextQuitSendsTheSameCreate() async {
        let rig = rig()
        rig.backend.organiseRefusal = "Marfa can’t be reached."
        let sheet = collectionSheet(rig, text: "352 Évora")
        let asked = Asked()
        let quit = quit(rig, asked: asked)

        quit.start()
        #expect(!(await quit.decide()))
        #expect(asked.reports.flatMap(\.failures).map(\.reason) == ["Marfa can’t be reached."])
        #expect(sheet.text == "352 Évora")
        #expect(sheet.message == "Marfa can’t be reached.")
        #expect(rig.model.services.unsavedText.count == 1)
        #expect(!rig.model.services.unsavedText.quitting)

        rig.backend.organiseRefusal = nil
        quit.start()
        #expect(await quit.decide())
        #expect(rig.backend.collectionIDs.count == 2)
        #expect(Set(rig.backend.collectionIDs).count == 1)
        #expect(rig.backend.collectionsMade == ["352 Évora"])
    }
}
