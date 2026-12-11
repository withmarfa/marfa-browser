import BrowserCore
import BrowserDesign
import Foundation
import Testing

@testable import BrowserShell

@MainActor
struct StatusRowsTests {
    private let names = TypeNames([TypeEntry(id: "core.note", label: "Note", plural: "Notes", icon: "lucide:file")])

    private func change(
        _ id: String, standing: HeldChange.Standing, itemID: String? = "a", canSendAgain: Bool = false,
        canOpen: Bool = true, text: KeptText? = nil, title: String? = "Lisbon", queuedAt: Date? = nil
    ) -> HeldChange {
        HeldChange(
            id: id, itemID: itemID, itemTitle: title, itemType: "core.note", what: "Text", standing: standing,
            reason: standing == .refused ? "Not accepted" : nil, canSendAgain: canSendAgain, canOpen: canOpen,
            text: text, queuedAt: queuedAt)
    }

    @Test func changesSortIntoWaitingAndRefusedRows() {
        let held = [change("1", standing: .waiting), change("2", standing: .refused)]
        #expect(StatusRows.waiting(held, names: names).map(\.id) == ["1"])
        #expect(StatusRows.refused(held, names: names).map(\.id) == ["2"])
        #expect(StatusRows.refused(held, names: names).first?.reason == "Not accepted")
        #expect(StatusRows.waiting(held, names: names).first?.icon == "lucide:file")
    }

    @Test func anItemWithNoTitleIsNamedUntitled() {
        let held = [change("1", standing: .waiting, title: " ")]
        #expect(StatusRows.waiting(held, names: names).first?.name == ShellWords.untitled.string)
    }

    @Test func aRefusedChangeOffersOnlyWhatItCanDo() {
        let kept = KeptText(title: "T", body: "B")
        let all = change("1", standing: .refused, canSendAgain: true, text: kept)
        #expect(
            StatusRows.actions(for: all).map(\.id) == [
                StatusRows.Choice.open, StatusRows.Choice.copy, StatusRows.Choice.again,
            ])
        let bare = change("2", standing: .refused, itemID: nil, canOpen: false)
        #expect(StatusRows.actions(for: bare).isEmpty)
        let gone = change("4", standing: .refused, canOpen: false, text: kept)
        #expect(StatusRows.actions(for: gone).map(\.id) == [StatusRows.Choice.copy])
        let noRetry = change("3", standing: .refused, text: kept)
        #expect(StatusRows.actions(for: noRetry).map(\.id) == [StatusRows.Choice.open, StatusRows.Choice.copy])
    }

    @Test func theBarNamesWhatNeedsThePersonFirst() {
        let refused = [change("1", standing: .waiting), change("2", standing: .refused)]
        let waiting = [change("1", standing: .waiting)]
        #expect(StatusRows.barShowsWarning(status: nil, held: refused))
        #expect(!StatusRows.barShowsWarning(status: nil, held: waiting))
        #expect(StatusRows.barShowsWarning(status: .offline, held: []))
    }

    /// The first catch-up runs with the link up, and a refused change still needs the person.
    @Test func aRefusedChangeShowsTheWarningDuringTheFirstCatchUp() {
        let held = [change("1", standing: .refused)]
        #expect(StatusRows.barShowsWarning(status: .catchingUp, held: held))
        #expect(!StatusRows.barShowsWarning(status: .catchingUp, held: []))
        #expect(!StatusRows.barShowsWarning(status: .catchingUp, held: [change("1", standing: .waiting)]))
    }

    /// A dead create and an edit that depends on it stand as two changes that will not go, whatever the keeper's counts
    /// say.
    @Test func theTallyCountsTheHeldChangesNotTheKeepersCounts() {
        let held = [change("a", standing: .refused), change("b", standing: .refused)]
        #expect(StatusRows.Tally(held) == StatusRows.Tally(refused: 2, waiting: 0))
        let signIn = [change("w", standing: .waiting)]
        #expect(StatusRows.Tally(signIn) == StatusRows.Tally(refused: 0, waiting: 1))
        #expect(StatusRows.Tally([]).isNone)
    }

    @Test func aWaitingChangeShowsTheButtonOnlyAfterItHasWaitedFiveSeconds() {
        let now = Date(timeIntervalSince1970: 1_000)
        let fresh = [change("1", standing: .waiting, queuedAt: now.addingTimeInterval(-4))]
        let old = [change("1", standing: .waiting, queuedAt: now.addingTimeInterval(-5))]
        #expect(!StatusRows.showsButton(status: nil, held: fresh, now: now))
        #expect(StatusRows.showsButton(status: nil, held: old, now: now))
        #expect(StatusRows.nextReveal(held: fresh, now: now) == now.addingTimeInterval(1))
        #expect(StatusRows.nextReveal(held: old, now: now) == nil)
    }

    @Test func theButtonAlwaysShowsForARefusedChangeAndForALinkThatIsDown() {
        let now = Date(timeIntervalSince1970: 1_000)
        let refused = [change("1", standing: .refused, queuedAt: now)]
        #expect(StatusRows.showsButton(status: nil, held: refused, now: now))
        #expect(StatusRows.showsButton(status: .offline, held: [], now: now))
        #expect(!StatusRows.showsButton(status: nil, held: [], now: now))
    }

    @Test func aChangeWithNoKnownAgeCountsAsHavingWaited() {
        let held = [change("1", standing: .waiting)]
        #expect(StatusRows.showsButton(status: nil, held: held, now: .now))
    }

    @Test func theCatchUpBarNeedsACountToMeasureAgainst() {
        #expect(StatusRows.progress(CatchUp(have: 10, expected: nil)) == nil)
        #expect(StatusRows.progress(CatchUp(have: 10, expected: 40))?.share == 0.25)
        #expect(StatusRows.progress(nil) == nil)
    }
}
