import AppKit
import BrowserCore
import Foundation
import Testing

@testable import BrowserShell

@MainActor
struct RowSpokenTests {
    private func rig(showing columns: [ListColumn]) -> Rig {
        let rig = Rig(world: [.make("a", title: "Lisbon in May", type: "core.file")])
        rig.model.setLayout(ListLayout(columns: columns, showsColumnLabels: false, groupsByDay: true))
        rig.model.sync()
        return rig
    }

    private func row() -> ItemRow {
        var row = ItemRow.make("a", title: "Lisbon in May", type: "core.file")
        row.sourceName = "Readwise"
        return row
    }

    @Test func aRowNamesItsTypeWhenTheTypeColumnIsHidden() {
        let rig = rig(showing: [.source])
        let spoken = RowColumns(model: rig.model).spoken(row(), names: rig.model.typeNames)
        #expect(spoken.hasPrefix("Lisbon in May, File, Readwise"), "\(spoken)")
    }

    @Test func aRowNamesItsTypeOnceWhenTheTypeColumnShowsIt() {
        let rig = rig(showing: [.type, .source])
        let spoken = RowColumns(model: rig.model).spoken(row(), names: rig.model.typeNames)
        #expect(spoken.hasPrefix("Lisbon in May, File, Readwise"), "\(spoken)")
        #expect(spoken.components(separatedBy: "File").count == 2, "The type is said once: \(spoken)")
    }

    @Test func theWordsVoiceOverSaysForOpenAndSelectAreTheCatalogs() {
        #expect(Words.rowIsOpen == "Open")
        #expect(Words.openRow == "Open")
        #expect(Words.selectRow == "Select")
        #expect(Words.rowIsSelected == "Selected")
    }

    @Test func aRowSaysItIsOpenAndSelectedAsItsValueNotWithTheSelectedTrait() {
        #expect(ItemElement.value(isOpen: false, isSelected: false).isEmpty)
        #expect(ItemElement.value(isOpen: true, isSelected: false) == "Open")
        #expect(ItemElement.value(isOpen: false, isSelected: true) == "Selected")
        #expect(ItemElement.value(isOpen: true, isSelected: true) == "Open, Selected")
    }
}

struct RowClickTests {
    @Test func aSingleClickSelectsAtOnceWithItsOwnModifierKeys() {
        #expect(RowClick(clickCount: 1, modifiers: []) == .select(command: false, shift: false))
        #expect(RowClick(clickCount: 1, modifiers: .command) == .select(command: true, shift: false))
        #expect(RowClick(clickCount: 1, modifiers: .shift) == .select(command: false, shift: true))
        #expect(RowClick(clickCount: 1, modifiers: [.command, .shift]) == .select(command: true, shift: true))
    }

    @Test func aDoubleClickOpens() {
        #expect(RowClick(clickCount: 2, modifiers: []) == .open)
        #expect(RowClick(clickCount: 3, modifiers: .command) == .open)
    }
}
