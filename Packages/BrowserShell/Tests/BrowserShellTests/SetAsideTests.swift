import BrowserCore
import BrowserDesign
import Foundation
import Marfa
import Testing

@testable import BrowserShell

/// A value set aside when its window or panel went is held by the Marfa's windows together, and the main window shows
/// it until it is kept or discarded.
@MainActor
struct SetAsideTests {
    /// A Marfa whose list of unsaved text waits as long as a slow run can need, so a save that is refused is refused for
    /// the reason the test gives, never for the time limit.
    private func makeRig() throws -> Rig {
        try Rig(world: [.make("a")], unsavedText: UnsavedText(timeout: .seconds(120)))
    }

    /// An item window's own model, sharing the Marfa's set-aside changes, that sets one aside and then goes.
    private func setAsideInAWindowThatCloses(_ rig: Rig) async {
        let window = PropertyEditModel(
            editing: rig.backend, unsaved: rig.model.services.unsavedText, setAside: rig.marfa.setAside)
        await window.begin(
            itemID: "a", itemType: "core.note", itemName: "Trip", name: "place", label: "Place",
            field: PropertyField(name: "place", kind: .text), value: .string("Lisbon"), version: 3,
            words: { $0?.string }, saved: {})
        window.set(.text("Porto"))
        await window.leave()
    }

    @Test func aValueSetAsideInAClosedWindowIsListedInTheMainWindow() async throws {
        let rig = try makeRig()
        rig.backend.propertyAnswer = .refused(reason: "No.")
        await setAsideInAWindowThatCloses(rig)

        #expect(rig.marfa.setAside.items.count == 1)
        #expect(rig.model.services.unsavedText.count == 1)
        let row = try #require(StatusRows.setAside(rig.marfa.setAside, names: rig.marfa.catalog.typeNames).first)
        #expect(row.name == Words.propertyOfItem("Place", "Trip"))
        #expect(row.reason.contains("No."))
        #expect(
            row.actions.map(\.id) == [
                StatusRows.Choice.tryAgain, StatusRows.Choice.copyValue, StatusRows.Choice.discard,
                StatusRows.Choice.open,
            ])
        #expect(StatusRows.showsButton(status: nil, held: [], now: .now, setAside: 1))
        #expect(StatusRows.barShowsWarning(status: nil, held: [], setAside: 1))
        #expect(StatusRows.Tally([], setAside: 1).refused == 1)
    }

    @Test func tryAgainFromTheMainWindowKeepsIt() async throws {
        let rig = try makeRig()
        rig.backend.propertyAnswer = .refused(reason: "No.")
        await setAsideInAWindowThatCloses(rig)
        rig.backend.propertyAnswer = .saved
        let id = try #require(StatusRows.setAside(rig.marfa.setAside, names: rig.marfa.catalog.typeNames).first?.id)
        await rig.model.act(on: id, choice: StatusRows.Choice.tryAgain)
        #expect(rig.backend.propertiesSet.last?.value == .string("Porto"))
        #expect(rig.marfa.setAside.items.isEmpty)
        #expect(rig.model.services.unsavedText.count == 0)
    }

    @Test func discardFromTheMainWindowLetsItGo() async throws {
        let rig = try makeRig()
        rig.backend.propertyAnswer = .refused(reason: "No.")
        await setAsideInAWindowThatCloses(rig)
        let id = try #require(StatusRows.setAside(rig.marfa.setAside, names: rig.marfa.catalog.typeNames).first?.id)
        await rig.model.act(on: id, choice: StatusRows.Choice.discard)
        #expect(rig.marfa.setAside.items.isEmpty)
        #expect(rig.model.services.unsavedText.count == 0)
        #expect(rig.backend.propertiesSet.count == 1)
    }

    /// Until it is kept or discarded, a quit or sign-out still tries it, and stops while it cannot be kept.
    @Test func aValueSetAsideHoldsAQuitBack() async throws {
        let rig = try makeRig()
        rig.backend.propertyAnswer = .refused(reason: "No.")
        await setAsideInAWindowThatCloses(rig)
        let report = await rig.model.services.unsavedText.flushAll(reportShown: true)
        #expect(!report.canProceed)
        #expect(report.failures.first?.name == Words.propertyOfItem("Place", "Trip"))
        #expect(rig.marfa.setAside.items.count == 1)
    }

    /// The main window's own panel sets aside into the same list.
    @Test func theMainWindowsPanelSharesTheList() async throws {
        let rig = try makeRig()
        rig.backend.propertyAnswer = .refused(reason: "No.")
        await rig.model.propertyEdits.begin(
            itemID: "a", itemType: "core.note", itemName: "Trip", name: "place", label: "Place",
            field: PropertyField(name: "place", kind: .text), value: .string("Lisbon"), version: 3,
            words: { $0?.string }, saved: {})
        rig.model.propertyEdits.set(.text("Porto"))
        await rig.model.propertyEdits.leave()
        #expect(rig.marfa.setAside.items.count == 1)
        #expect(rig.model.propertyEdits.setAside === rig.marfa.setAside)
    }
}
