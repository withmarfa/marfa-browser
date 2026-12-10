import BrowserCore
import Foundation
import SwiftUI
import TestSupport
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
        let rig = try rig()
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
        let rig = try rig()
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

    @Test func aSheetTheQuitEndsBeforeItsSaveSavesItAndKeepsNothingBack() async throws {
        let rig = try rig()
        let sheet = collectionSheet(rig, text: "352 Faro")
        let quit = quit(rig)
        quit.start()

        await quitEndsTheSheet(rig, sheet)?.value
        #expect(await quit.decide())
        #expect(rig.backend.collectionsMade == ["352 Faro"])
        #expect(rig.model.services.unsavedText.count == 0)
    }

    // MARK: Add Web Address

    private func addressSheet(_ rig: Rig, text: String) -> NameSheetModel {
        rig.model.perform(.addWebAddress)
        let sheet = rig.model.sheets.nameSheetModel(for: .addWebAddress)
        rig.model.sheets.shownSheet.appeared(sheet)
        sheet.text = text
        return sheet
    }

    @Test func aQuitWhileAPageTitleIsBeingReadMakesOneBookmark() async throws {
        let rig = try rig()
        let (gate, open) = AsyncStream<Void>.makeStream()
        defer { open.finish() }
        rig.backend.titleGate = gate
        rig.model.sheets.titlePatience = .milliseconds(200)
        let sheet = addressSheet(rig, text: "352.example/quit")
        let submitting = Task { await sheet.submit() }
        try await reach { rig.backend.titlesAsked.count == 1 }

        let quit = quit(rig)
        #expect(quit.start())
        let deciding = Task { await quit.decide() }
        let going = quitEndsTheSheet(rig, sheet)

        #expect(await deciding.value)
        await submitting.value
        await going?.value
        #expect(Set(rig.backend.addressIDs).count == 1)
        #expect(rig.backend.addresses.map(\.absoluteString) == ["https://352.example/quit"])
        #expect(rig.backend.addressTitles == ["352.example"])
        #expect(rig.model.services.unsavedText.count == 0)
    }

    @Test func aQuitSavesAnAddressWithoutWaitingForItsPage() async throws {
        let rig = try rig()
        let (gate, open) = AsyncStream<Void>.makeStream()
        defer { open.finish() }
        rig.backend.titleGate = gate
        let sheet = addressSheet(rig, text: "352.example/at-once")
        let quit = quit(rig)
        quit.start()

        await quitEndsTheSheet(rig, sheet)?.value
        #expect(await quit.decide())
        #expect(rig.backend.titlesAsked.isEmpty)
        #expect(rig.backend.addressTitles == ["352.example"])
    }

    @Test func aQuitMakesNoSecondBookmarkForAnAddressAlreadyHeld() async throws {
        let rig = try rig()
        rig.backend.bookmarksByAddress["https://352.example/"] = NamedItem(id: "b1", title: "Held")
        let sheet = addressSheet(rig, text: "352.example")
        await sheet.submit()
        #expect(sheet.duplicate?.id == "b1")
        let quit = quit(rig)
        quit.start()

        await quitEndsTheSheet(rig, sheet)?.value
        #expect(await quit.decide())
        #expect(rig.backend.addressIDs.isEmpty)
        #expect(rig.model.services.unsavedText.count == 0)
    }

    @Test func aFailedSaveStopsTheQuitWithItsReasonAndTheNextQuitSendsTheSameCreate() async throws {
        let rig = try rig()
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
