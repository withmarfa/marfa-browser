import AppKit
import BrowserCore
import Foundation
import Testing

@testable import BrowserShell

@MainActor
struct RowSpokenTests {
    private func rig(showing columns: [ListColumn]) throws -> Rig {
        let rig = try Rig(world: [.make("a", title: "Lisbon in May", type: "core.file")])
        rig.model.page.setLayout(ListLayout(columns: columns, showsColumnLabels: false, groupsByDay: true))
        rig.model.sync()
        return rig
    }

    private func row() -> ItemRow {
        var row = ItemRow.make("a", title: "Lisbon in May", type: "core.file")
        row.sourceName = "Readwise"
        return row
    }

    @Test func aRowNamesItsTypeWhenTheTypeColumnIsHidden() throws {
        let rig = try rig(showing: [.source])
        let spoken = RowColumns(model: rig.model).spoken(row(), names: rig.marfa.catalog.typeNames)
        #expect(spoken.hasPrefix("Lisbon in May, File, Readwise"), "\(spoken)")
    }

    @Test func aRowNamesItsTypeOnceWhenTheTypeColumnShowsIt() throws {
        let rig = try rig(showing: [.type, .source])
        let spoken = RowColumns(model: rig.model).spoken(row(), names: rig.marfa.catalog.typeNames)
        #expect(spoken.hasPrefix("Lisbon in May, File, Readwise"), "\(spoken)")
        #expect(spoken.components(separatedBy: "File").count == 2, "The type is said once: \(spoken)")
    }

    @Test func theWordsVoiceOverSaysForOpenAndSelectAreTheCatalogs() {
        #expect(ShellWords.rowIsOpen.string == "Open")
        #expect(ShellWords.selectRow.string == "Select")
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
