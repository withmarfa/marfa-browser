import BrowserCore
import BrowserDesign
import Foundation
import SwiftUI
import TestSupport
import Testing

@testable import BrowserShell

@MainActor
struct ListKeyActionTests {
    private func action(
        _ key: KeyEquivalent, _ modifiers: EventModifiers = [], characters: String = "", repeats: Bool = false,
        grid: ListGrid = .list, typing: Bool = false
    ) -> ListKeyAction? {
        ListKeys.action(
            for: key, characters: characters, modifiers: modifiers, isRepeat: repeats, grid: grid, isTyping: typing)
    }

    @Test func aListMovesByARowAndAGalleryByALineOrATile() {
        #expect(action(.downArrow) == .move(.by(1), extending: false))
        #expect(action(.upArrow, .shift) == .move(.by(-1), extending: true))
        #expect(action(.downArrow, grid: ListGrid(columns: 5)) == .move(.rows(1), extending: false))
        #expect(action(.upArrow, grid: ListGrid(columns: 5)) == .move(.rows(-1), extending: false))
        #expect(action(.rightArrow, grid: ListGrid(columns: 5)) == .move(.by(1), extending: false))
        #expect(action(.leftArrow, .shift, grid: ListGrid(columns: 5)) == .move(.by(-1), extending: true))
    }

    @Test func leftAndRightMeanNothingInAList() {
        #expect(action(.leftArrow) == nil)
        #expect(action(.rightArrow) == nil)
    }

    @Test func homeEndAndThePageKeysMoveToTheEdgesAndByPages() {
        #expect(action(.home) == .move(.first, extending: false))
        #expect(action(.end, .shift) == .move(.last, extending: true))
        #expect(action(.pageUp) == .move(.page(-1), extending: false))
        #expect(action(.pageDown, grid: ListGrid(columns: 5)) == .move(.page(1), extending: false))
    }

    @Test func optionKeepsTheArrowsAsTheyAreAndCommandAndControlLeaveTheKeysToTheMenus() {
        #expect(action(.upArrow, .option) == .move(.by(-1), extending: false))
        #expect(action(.downArrow, .option) == .move(.by(1), extending: false))
        #expect(action(.downArrow, [.control, .option]) == nil, "VoiceOver's Control-Option-Down is not the list's.")
        #expect(action(.upArrow, .command) == nil)
        #expect(action(.home, .command) == nil)
        #expect(action(.pageDown, .control) == nil)
        #expect(action("b", .command, characters: "b") == nil)
    }

    @Test func aLetterIsTypedAndSpaceJoinsLettersTypedJustBefore() {
        #expect(action("b", characters: "b") == .type("b"))
        #expect(action("é", .option, characters: "é") == .type("é"))
        #expect(action(.space) == .quickLook)
        #expect(action(.space, typing: true) == .type(" "))
        #expect(action(.escape) == .clearSelection)
        #expect(action(.tab) == nil)
    }

    @Test func aHeldPageKeyKeepsMovingAndAHeldReturnOpensOnce() {
        #expect(action(.pageDown, repeats: true) == .move(.page(1), extending: false))
        #expect(action(.return, repeats: true) == .nothing)
        #expect(action("b", characters: "b", repeats: true) == .type("b"))
    }

    @Test func theFunctionRowAndControlCharactersAreNotLetters() {
        #expect(!ListKeys.isTypable("\u{F704}"))
        #expect(!ListKeys.isTypable("\t"))
        #expect(!ListKeys.isTypable(""))
        #expect(ListKeys.isTypable("é"))
    }
}

struct ListMoveTests {
    private let grid = ListGrid(columns: 5)

    private func target(_ move: ListMove, from current: Int?, count: Int = 23, grid: ListGrid? = nil) -> Int {
        move.target(from: current, count: count, grid: grid ?? self.grid, page: 10)
    }

    @Test func aStepStaysInsideTheListAndKeepsThePlaceAtTheEnds() {
        #expect(target(.by(1), from: 3) == 4)
        #expect(target(.by(-1), from: 0) == 0)
        #expect(target(.by(1), from: 22) == 22)
        #expect(target(.by(5), from: 21) == 21, "Down from the last line stays.")
        #expect(target(.by(-5), from: 3) == 3, "Up from the first line stays.")
    }

    @Test func aStepDownFromAFullLineReachesTheLastTileOfAShortLastLine() {
        #expect(target(.by(5), from: 18) == 22)
        #expect(target(.by(5), from: 7) == 12)
    }

    @Test func theEdgesAndPagesClampToTheList() {
        #expect(target(.first, from: 9) == 0)
        #expect(target(.last, from: 9) == 22)
        #expect(target(.page(1), from: 5) == 15)
        #expect(target(.page(1), from: 20) == 22)
        #expect(target(.page(-1), from: 4) == 0)
    }

    @Test func withNothingSelectedForwardGoesToTheFirstAndBackToTheLast() {
        #expect(target(.by(1), from: nil) == 0)
        #expect(target(.by(-5), from: nil) == 22)
        #expect(target(.page(1), from: nil) == 0)
        #expect(target(.page(-1), from: nil) == 22)
        #expect(target(.last, from: nil) == 22)
    }
}

struct ListLinesTests {
    /// Five cards to a line, over days of 3, 2, 7, 1 and 6 cards.
    private static let lines = ListLines(count: 19, columns: 5, starts: [3, 5, 12, 13])

    @Test func eachDayStartsALineFilledFromTheLeft() {
        let lines = (0...Self.lines.lineCount).map(Self.lines.items(ofLine:))
        #expect(lines == [0..<3, 3..<5, 5..<10, 10..<12, 12..<13, 13..<18, 18..<19, 19..<19])
        #expect([0, 4, 9, 11, 12, 18].map(Self.lines.line(of:)) == [0, 1, 2, 3, 4, 6])
    }

    @Test func withNoDaysFoundTheLinesAreEven() {
        let lines = ListLines(count: 12, columns: 5, starts: [0, 12, 40])
        #expect(lines.lineCount == 3)
        #expect(lines.items(ofLine: 2) == 10..<12)
        #expect(ListLines(count: 0, columns: 5).lineCount == 0)
    }

    private func down(_ index: Int, by rows: Int = 1) -> Int {
        Self.lines.item(rows, linesFrom: index)
    }

    @Test func downGoesToTheSamePlaceInTheLineBelowAcrossDays() {
        #expect(down(1) == 4, "From a day of three cards to the second card of the day under it.")
        #expect(down(2) == 4, "A shorter line below takes its last card.")
        #expect(down(3) == 5, "From the first card of a day to the first of the next.")
        #expect(down(7) == 11)
        #expect(down(11) == 12, "A one-card line below takes its only card.")
        #expect(down(12) == 13, "From a single card, the next line's first card: no line is skipped.")
    }

    @Test func upIsTheWayBackFromDown() {
        #expect(down(13, by: -1) == 12)
        #expect(down(12, by: -1) == 10)
        #expect(down(5, by: -1) == 3)
        #expect(down(3, by: -1) == 0)
    }

    @Test func theEndsStayWhereTheyAre() {
        #expect(down(0, by: -1) == 0)
        #expect(down(18) == 18)
    }
}

@MainActor
struct ListKeyModelTests {
    private func rig(_ titles: [String]) throws -> Rig {
        let rig = try Rig(world: titles.enumerated().map { .make("r\($0.offset)", title: $0.element) })
        rig.model.sync()
        return rig
    }

    private func show(_ count: Int, in rig: Rig) {
        rig.model.page.rowsOnScreen(Set(0..<count))
    }

    @Test func aPageIsTheRowsOnScreenLessOneAndAGalleryPageIsWholeLines() {
        var viewport = ListViewport()
        for index in 10..<30 { viewport.appeared(index) }
        #expect(viewport.pageItems(columns: 1) == 19)
        #expect(viewport.pageItems(columns: 5) == 15, "Five lines on screen, so four lines.")
        #expect(ListViewport().pageItems(columns: 1) == 1)
    }

    @Test func pageDownAndPageUpMoveByTheRowsOnScreen() throws {
        let rig = try rig((0..<100).map { "Item \($0)" })
        show(20, in: rig)
        rig.model.page.click(0, command: false, shift: false)
        #expect(rig.model.page.moveSelection(.page(1), extending: false) == 19)
        #expect(rig.model.page.moveSelection(.page(-1), extending: false) == 0)
        #expect(rig.model.page.moveSelection(.last, extending: false) == 99)
        #expect(rig.model.page.moveSelection(.first, extending: false) == 0)
    }

    @Test func shiftWithAnEdgeKeyExtendsTheSelectionFromTheRowClicked() throws {
        let rig = try rig((0..<50).map { "Item \($0)" })
        rig.model.page.click(10, command: false, shift: false)
        rig.model.page.moveSelection(.last, extending: true)
        #expect(rig.model.page.selection.count == 40)
        rig.model.page.moveSelection(.first, extending: true)
        #expect(rig.model.page.selection.count == 11)
    }

    @Test func theGalleryMovesByATileAcrossAndByALineDown() throws {
        let rig = try rig((0..<40).map { "Item \($0)" })
        let grid = ListGrid(columns: 5)
        rig.model.page.click(7, command: false, shift: false)
        #expect(rig.model.page.moveSelection(.by(1), extending: false, grid: grid) == 8)
        #expect(rig.model.page.moveSelection(.by(-1), extending: false, grid: grid) == 7)
        #expect(rig.model.page.moveSelection(.by(grid.columns), extending: false, grid: grid) == 7 + grid.columns)
        #expect(rig.model.page.moveSelection(.by(-grid.columns), extending: false, grid: grid) == 7)
    }

    @Test func typingSelectsTheFirstRowThatStartsWithTheLettersAmongTheRowsRead() throws {
        let rig = try rig(["Apple", "Banana", "Blueberry", "Cherry", "Bread"])
        show(5, in: rig)
        #expect(rig.model.page.typeToSelect("b") == 1)
        #expect(rig.model.page.selection.ids == ["r1"])
        #expect(rig.model.page.typeToSelect("l") == 2, "bl is Blueberry.")
        #expect(rig.model.page.typeToSelect("x") == nil)
        #expect(rig.model.page.selection.ids == ["r2"], "No match leaves the selection.")
    }

    @Test func theLettersAreForgottenAfterAboutASecond() throws {
        let rig = try rig(["Apple", "Banana", "Blueberry", "Cherry"])
        show(4, in: rig)
        var clock = Date(timeIntervalSince1970: 1_000)
        rig.model.page.now = { clock }
        rig.model.page.typeToSelect("b")
        clock.addTimeInterval(0.5)
        #expect(rig.model.page.isTypingToSelect)
        rig.model.page.typeToSelect("l")
        #expect(rig.model.page.selection.ids == ["r2"])
        clock.addTimeInterval(1.5)
        #expect(!rig.model.page.isTypingToSelect)
        #expect(rig.model.page.typeToSelect("c") == 3, "A new word starts afresh: c, not blc.")
    }

    @Test func aPressOnOneOfSeveralSelectedRowsKeepsThemUntilTheMouseComesUpWithoutADrag() throws {
        let rig = try rig((0..<10).map { "Row \($0)" })
        show(10, in: rig)
        rig.model.page.click(1, command: false, shift: false)
        rig.model.page.click(6, command: false, shift: true)
        #expect(rig.model.page.selection.count == 6)

        rig.model.page.click(3, command: false, shift: false)
        #expect(rig.model.page.selection.count == 6, "The press waits to see whether the rows are dragged.")
        rig.model.page.releaseClick(3)
        #expect(rig.model.page.selection.ids == ["r3"], "No drag: the row alone is selected, as in Finder.")
    }

    @Test func aDragOfSeveralSelectedRowsLeavesThemSelected() throws {
        let rig = try rig((0..<10).map { "Row \($0)" })
        show(10, in: rig)
        rig.model.page.click(1, command: false, shift: false)
        rig.model.page.click(6, command: false, shift: true)
        rig.model.page.click(3, command: false, shift: false)
        // A drag ends with no release at the row, and the next press starts afresh.
        rig.model.page.click(8, command: false, shift: false)
        rig.model.page.releaseClick(3)
        #expect(rig.model.page.selection.ids == ["r8"], "A release belongs to its own press.")
    }

    @Test func aPressWithAModifierOrOnAnUnselectedRowActsAtOnce() throws {
        let rig = try rig((0..<10).map { "Row \($0)" })
        show(10, in: rig)
        rig.model.page.click(1, command: false, shift: false)
        rig.model.page.click(4, command: false, shift: true)
        rig.model.page.click(8, command: false, shift: false)
        #expect(rig.model.page.selection.ids == ["r8"])
        rig.model.page.click(2, command: true, shift: false)
        rig.model.page.click(3, command: true, shift: false)
        rig.model.page.click(2, command: true, shift: false)
        #expect(rig.model.page.selection.ids == ["r3", "r8"])
        rig.model.page.select(only: 3)
        #expect(rig.model.page.selection.ids == ["r3"], "An action that opens a row selects it alone at once.")
    }

    @Test func typingMatchesIgnoringCaseAndAccents() throws {
        let rig = try rig(["Éclair", "Zebra"])
        show(2, in: rig)
        #expect(rig.model.page.typeToSelect("e") == 0)
    }

    @Test func typingReadsOnlyTheRowsTheListAskedFor() throws {
        let rig = try Rig()
        rig.source.longList = 50_000
        rig.model.sync()
        let listing = try #require(rig.source.made.last { $0.fixedCount == 50_000 })
        rig.model.page.rowsOnScreen(Set(40_000..<40_030))
        #expect(rig.model.page.typeToSelect("x") == nil)
        let window = (40_000 - ListViewport.margin)..<(40_030 + ListViewport.margin)
        #expect(listing.rowReads.isSubset(of: Set(window)))
    }

    /// A list of 50,000 items that lists only its first 45 so far, with its first row selected.
    private func opening(_ rig: Rig? = nil) throws -> (page: PageModel, listing: FakeListing) {
        let rig = try rig ?? Rig()
        rig.model.sync()
        let listing = try #require(rig.model.page.listing as? FakeListing)
        listing.listFirst(45)
        rig.model.page.click(0, command: false, shift: false)
        return (rig.model.page, listing)
    }

    @Test(arguments: [ListMove.last, .page(1_000)])
    func aKeyThatGoesPastTheRowsListedSoFarWaitsForTheWholeList(move: ListMove) async throws {
        let (page, listing) = try opening()
        page.rowsOnScreen(Set(0..<51))
        #expect(page.moveSelection(move, extending: false) == nil)
        #expect(!(await eventually(timeout: .milliseconds(100)) { page.selection.ids != ["id-0"] }))

        listing.listAll(50_000)
        #expect(await eventually { page.selection.ids == ["id-49999"] })
        #expect(page.rowToReveal?.index == 49_999)
    }

    @Test func aMoveWithinTheRowsListedSoFarGoesAtOnce() throws {
        let (page, _) = try opening()
        #expect(page.moveSelection(.by(1), extending: false) == 1)
        #expect(page.moveSelection(.first, extending: false) == 0)
    }

    @Test func selectAllWaitsForTheWholeList() async throws {
        let (page, listing) = try opening()
        page.selectAll()
        #expect(!(await eventually(timeout: .milliseconds(100)) { page.selection.count > 1 }))
        listing.listAll(50_000)
        #expect(await eventually { page.selection.count == 50_000 })
    }

    /// The first rows are still listed after the read of the rest fails, and stand for no more than themselves.
    @Test(arguments: [true, false])
    func whatNeedsTheWholeListSaysSoAndSelectsNothingWhenTheRestCannotBeRead(failsAsItWaits: Bool) async throws {
        let acts: [(PageModel) -> Void] = [
            { $0.selectAll() }, { $0.moveSelection(.last, extending: true) },
            {
                $0.selection.clear()
                $0.moveSelection(.by(-1), extending: false)
            },
        ]
        for act in acts {
            let rig = try Rig()
            let (page, listing) = try opening(rig)
            if failsAsItWaits { act(page) }
            listing.error = CocoaError(.fileReadUnknown)
            listing.isLoading = false
            if !failsAsItWaits { act(page) }
            #expect(await eventually { rig.model.notice?.text == ShellWords.couldNotReadList.string })
            #expect(page.selection.count <= 1 && !page.selection.ids.contains("id-44"))
        }
    }

    @Test func aMoveAmongTheRowsListedStillGoesOnceTheRestCannotBeRead() throws {
        let (page, listing) = try opening()
        listing.error = CocoaError(.fileReadUnknown)
        listing.isLoading = false
        page.click(43, command: false, shift: false)
        #expect(page.moveSelection(.by(1), extending: false) == 44)
    }

    @Test func aKeyThatWaitsForTheWholeListGivesWayToALaterChoice() async throws {
        let (page, listing) = try opening()
        page.selectAll()
        page.moveSelection(.last, extending: false)
        page.moveSelection(.by(1), extending: false)
        listing.listAll(50_000)
        #expect(!(await eventually(timeout: .milliseconds(100)) { page.selection.ids != ["id-1"] }))
    }
}

extension RealWindowTests {
    /// Each key of a list in a real window that is made but never shown, for a list and for the gallery: where the
    /// selection goes and that its row comes into view.
    @MainActor @Suite(.serialized) struct ListKeysWindowTests {
        private let rowCount = 1_001

        private func open(_ display: ListDisplay) async throws -> (Rig, ListWindow) {
            let rows = (0..<rowCount).map { ItemRow.make("r\($0)", title: "Row \($0)") }
            let rig = try Rig(world: rows, place: .allItems)
            rig.model.page.display = display
            let window = ListWindow(rig)
            try await window.settle()
            rig.model.sync()
            try await window.settle { rig.model.page.listing != nil && !rig.model.page.viewport.visible.isEmpty }
            rig.model.page.click(0, command: false, shift: false)
            return (rig, window)
        }

        private func selected(_ rig: Rig) -> Int? {
            guard let listing = rig.model.page.listing else { return nil }
            return rig.model.page.selection.cursorIndex(count: listing.count, idAt: listing.id(at:))
        }

        private func isInView(_ index: Int, _ rig: Rig) -> Bool { rig.model.page.viewport.visible.contains(index) }

        @Test(arguments: [ListDisplay.list, .gallery])
        func homeAndEndSelectTheFirstAndLastAndScrollThemIntoViewWithHomeAtTheVeryTop(display: ListDisplay) async throws
        {
            let (rig, window) = try await open(display)
            defer { window.close() }

            window.press(ListWindow.Key.end)
            try await window.settle { isInView(rowCount - 1, rig) }
            #expect(selected(rig) == rowCount - 1)
            #expect(isInView(rowCount - 1, rig))

            window.press(ListWindow.Key.home)
            try await window.settle { window.scrollOffset.map { $0 <= 0.5 } ?? false }
            #expect(selected(rig) == 0)
            #expect(isInView(0, rig))
            // Above the first row, so the page's title and filter row show again.
            #expect((window.scrollOffset ?? .infinity) <= 0.5, "\(String(describing: window.scrollOffset))")
        }

        @Test(arguments: [ListDisplay.list, .gallery])
        func pageDownAndPageUpMoveByTheRowsOnScreen(display: ListDisplay) async throws {
            let (rig, window) = try await open(display)
            defer { window.close() }
            let columns = rig.model.page.grid.columns
            // The selection bar shows once a row is selected, which leaves the list fewer rows on screen.
            try await window.settle()
            let page = rig.model.page.viewport.pageItems(columns: columns)
            #expect(page >= 5, "A page is several rows: \(page).")

            window.press(ListWindow.Key.pageDown)
            try await window.settle { isInView(page, rig) }
            #expect(selected(rig) == page)
            #expect(isInView(page, rig))

            // A row more or less may be in view as the page lands, so a page back is within a line of where it began.
            window.press(ListWindow.Key.pageUp)
            try await window.settle { (selected(rig) ?? rowCount) < columns * 2 }
            let back = try #require(selected(rig))
            #expect(back < columns * 2)
            #expect(isInView(back, rig))
        }

        @Test(arguments: [ListDisplay.list, .gallery])
        func shiftWithEndExtendsTheSelectionToTheLastRow(display: ListDisplay) async throws {
            let (rig, window) = try await open(display)
            defer { window.close() }

            window.press(ListWindow.Key.end, .shift)
            try await window.settle { isInView(rowCount - 1, rig) }
            #expect(rig.model.page.selection.count == rowCount)
        }

        @Test func inTheGalleryLeftAndRightMoveByATileAndUpAndDownByALine() async throws {
            let (rig, window) = try await open(.gallery)
            defer { window.close() }
            let columns = rig.model.page.galleryColumns

            window.press(ListWindow.Key.right)
            try await window.settle()
            #expect(selected(rig) == 1)
            window.press(ListWindow.Key.down)
            try await window.settle()
            #expect(selected(rig) == 1 + columns)
            window.press(ListWindow.Key.left)
            try await window.settle()
            #expect(selected(rig) == columns)
            window.press(ListWindow.Key.up)
            try await window.settle()
            #expect(selected(rig) == 0)
        }

        @Test func inAListLeftAndRightDoNothingAndDownMovesByARow() async throws {
            let (rig, window) = try await open(.list)
            defer { window.close() }

            window.window.leavingUntaken(2) {
                window.press(ListWindow.Key.right)
                window.press(ListWindow.Key.left)
            }
            try await window.settle()
            #expect(selected(rig) == 0)
            window.press(ListWindow.Key.down)
            try await window.settle()
            #expect(selected(rig) == 1)
        }

        @Test(arguments: [ListDisplay.list, .gallery])
        func typingLettersSelectsTheRowThatStartsWithThem(display: ListDisplay) async throws {
            let (rig, window) = try await open(display)
            defer { window.close() }

            for character in "Row 7" { window.press(String(character)) }
            try await window.settle()
            #expect(selected(rig) == 7, "\(String(describing: selected(rig)))")
        }
    }
}

@MainActor
struct ListEscapeTests {
    @Test func afterEscapeTheFirstArrowMovesOnFromTheRowThatWasSelected() throws {
        let rig = try Rig(world: (0..<10).map { ItemRow.make("r\($0)") })
        rig.model.sync()
        rig.model.page.select(only: 5)

        ListKeys.act(.clearSelection, model: rig.model, grid: .list)
        #expect(rig.model.page.selection.isEmpty)
        ListKeys.act(.move(.by(1), extending: true), model: rig.model, grid: .list)
        #expect(rig.model.page.selection.ids == ["r6"])

        ListKeys.act(.clearSelection, model: rig.model, grid: .list)
        ListKeys.act(.move(.by(-1), extending: false), model: rig.model, grid: .list)
        #expect(rig.model.page.selection.ids == ["r5"])
    }
}

/// Only a selection the mouse made waits out a double-click before the list moves its row clear of the selection bar.
@MainActor
struct SelectedByMouseTests {
    @Test func onlyAClickSelectsByMouse() throws {
        let rig = try Rig(world: (0..<10).map { ItemRow.make("r\($0)") })
        rig.model.sync()

        rig.model.page.click(2, command: false, shift: false)
        #expect(rig.model.page.selectedByMouse)
        ListKeys.act(.move(.by(1), extending: false), model: rig.model, grid: .list)
        #expect(!rig.model.page.selectedByMouse, "A key moved the selection.")

        rig.model.page.click(5, command: true, shift: false)
        #expect(rig.model.page.selectedByMouse)
        ListKeys.act(.clearSelection, model: rig.model, grid: .list)
        ListKeys.act(.move(.by(1), extending: false), model: rig.model, grid: .list)
        #expect(!rig.model.page.selectedByMouse, "A key selected again after Escape.")

        rig.model.page.select(only: 7)
        #expect(!rig.model.page.selectedByMouse, "VoiceOver's Select is no click.")
        rig.model.page.click(1, command: false, shift: true)
        rig.model.page.selectAll()
        #expect(!rig.model.page.selectedByMouse)
    }
}
