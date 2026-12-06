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
        text: KeptText? = nil, title: String? = "Lisbon"
    ) -> HeldChange {
        HeldChange(
            id: id, itemID: itemID, itemTitle: title, itemType: "core.note", what: "Text", standing: standing,
            reason: standing == .refused ? "Not accepted" : nil, canSendAgain: canSendAgain, text: text)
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
        #expect(StatusRows.waiting(held, names: names).first?.name == Words.untitled)
    }

    @Test func aRefusedChangeOffersOnlyWhatItCanDo() {
        let kept = KeptText(title: "T", body: "B")
        let all = change("1", standing: .refused, canSendAgain: true, text: kept)
        #expect(
            StatusRows.actions(for: all).map(\.id) == [
                StatusRows.Choice.open, StatusRows.Choice.copy, StatusRows.Choice.again,
            ])
        let bare = change("2", standing: .refused, itemID: nil)
        #expect(StatusRows.actions(for: bare).isEmpty)
        let noRetry = change("3", standing: .refused, text: kept)
        #expect(StatusRows.actions(for: noRetry).map(\.id) == [StatusRows.Choice.open, StatusRows.Choice.copy])
    }

    @Test func theBarNamesWhatNeedsThePersonFirst() {
        #expect(StatusRows.barShowsWarning(status: nil, counts: ChangeCounts(waiting: 2, refused: 1)))
        #expect(!StatusRows.barShowsWarning(status: nil, counts: ChangeCounts(waiting: 2)))
        #expect(!StatusRows.barShowsWarning(status: .catchingUp, counts: ChangeCounts(refused: 1)))
        #expect(StatusRows.barShowsWarning(status: .offline, counts: .none))
    }

    @Test func theCatchUpBarNeedsACountToMeasureAgainst() {
        #expect(StatusRows.progress(CatchUp(have: 10, expected: nil)) == nil)
        #expect(StatusRows.progress(CatchUp(have: 10, expected: 40))?.share == 0.25)
        #expect(StatusRows.progress(nil) == nil)
    }
}
