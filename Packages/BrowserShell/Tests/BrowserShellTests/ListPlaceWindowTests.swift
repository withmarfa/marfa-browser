import AppKit
import BrowserCore
import BrowserDesign
import Marfa
import SwiftUI
import TestSupport
import Testing

@testable import BrowserShell

/// Counts how often a stand-in for a page's part appears and goes, to tell a page kept from a page made again.
@MainActor
final class EditorCount {
    private(set) var appeared = 0
    private(set) var disappeared = 0

    var panes: PaneProviders {
        PaneProviders(editor: { [self] _, _ in AnyView(EditorStandIn(count: self)) })
    }

    /// A stand-in for Home's attention, which Home draws only while it is made.
    var homeAttention: @MainActor () -> AnyView { { [self] in AnyView(EditorStandIn(count: self)) } }

    fileprivate func appear() { appeared += 1 }
    fileprivate func disappear() { disappeared += 1 }
}

private struct EditorStandIn: View {
    let count: EditorCount

    var body: some View {
        Color.clear.onAppear { count.appear() }.onDisappear { count.disappear() }
    }
}

extension RealWindowTests {
    /// A long list in a real window that is made but never shown: where it stands as an item opens, fills the page,
    /// goes, and as Open Items changes.
    @MainActor @Suite(.serialized) struct ListPlaceWindowTests {
        private let rowCount = 2_001

        private func makeRig(opening: ItemOpening, count: EditorCount = EditorCount()) throws -> Rig {
            let rows = (0..<rowCount).map { ItemRow.make("r\($0)", title: "Row \($0)") }
            let rig = try Rig(world: rows, place: .allItems, panes: count.panes)
            rig.preferences.itemOpening = opening
            return rig
        }

        /// Opens a window on the list, with the last row selected and in view.
        private func openAtTheEnd(_ rig: Rig) async throws -> ListWindow {
            let window = ListWindow(rig)
            try await window.settle()
            rig.model.sync()
            try await window.settle { rig.model.page.listing != nil }
            window.press(ListWindow.Key.end)
            try await window.settle { rig.model.page.viewport.visible.contains(rowCount - 1) }
            return window
        }

        /// The list estimates the height of rows it has not drawn, so a place far down moves a little as the rows round it
        /// are drawn again; it stays within a few in a hundred of where it was, which is a long way from the top.
        private func stayedNear(_ before: CGFloat, _ window: ListWindow) -> Bool {
            guard let offset = window.scrollOffset else { return false }
            return abs(offset - before) < before * 0.03
        }

        private func isInView(_ index: Int, _ rig: Rig) -> Bool { rig.model.page.viewport.visible.contains(index) }

        @Test func goingBackFromAFullPaneItemReturnsTheListToWhereItWas() async throws {
            let rig = try makeRig(opening: .fullPane)
            let window = try await openAtTheEnd(rig)
            defer { window.close() }
            let before = try #require(window.scrollOffset)
            #expect(before > 10_000, "The list is far down.")

            window.press(ListWindow.Key.return)
            try await window.settle { rig.model.navigation.openItemID == "r\(rowCount - 1)" }
            #expect(rig.model.placeIsHidden)

            rig.model.back()
            try await window.settle { !rig.model.placeIsHidden }
            try await window.settle { isInView(rowCount - 1, rig) }
            #expect(isInView(rowCount - 1, rig), "The opened row is in view.")
            #expect(stayedNear(before, window), "\(String(describing: window.scrollOffset)) \(before)")
        }

        @Test func openingAnItemBesideTheListLeavesTheListWhereItWas() async throws {
            let rig = try makeRig(opening: .besideList)
            let window = try await openAtTheEnd(rig)
            defer { window.close() }
            let before = try #require(window.scrollOffset)

            window.press(ListWindow.Key.return)
            try await window.settle { rig.model.isItemBesideList }
            try await window.settle { isInView(rowCount - 1, rig) }
            #expect(isInView(rowCount - 1, rig), "The selected row is in view.")
            #expect(stayedNear(before, window), "\(String(describing: window.scrollOffset)) \(before)")

            rig.model.closeItem()
            try await window.settle { !rig.model.isItemBesideList }
            try await window.settle { isInView(rowCount - 1, rig) }
            #expect(isInView(rowCount - 1, rig))
            #expect(stayedNear(before, window), "\(String(describing: window.scrollOffset)) \(before)")
        }

        /// How far the selected row sits below the top of the list's scroll view.
        private func selectedRowOffset(_ rig: Rig) -> CGFloat? {
            rig.model.page.selectedRowPlace.map { $0.place.frame.minY - $0.place.area.minY }
        }

        /// The default window, text at its largest, and a window too narrow for the page beside the list.
        @Test(arguments: zip([1440.0, 1440, 700], [13.0, 24, 13]))
        func openingTheFirstRowBesideTheListKeepsItInViewUnderTheHeader(width: CGFloat, textSize: CGFloat)
            async throws
        {
            let rig = try makeRig(opening: .besideList)
            let window = ListWindow(rig, size: NSSize(width: width, height: 900), textSize: textSize)
            defer { window.close() }
            try await window.settle()
            rig.model.sync()
            try await window.settle { rig.model.page.listing != nil && isInView(0, rig) }
            let scrollView = try #require(window.scrollViews.first)
            let top = -scrollView.contentInsets.top
            #expect(abs((window.scrollOffset ?? 0) - top) < 1, "A place entered first shows its header.")

            window.press(ListWindow.Key.down)
            window.press(ListWindow.Key.return)
            try await window.settle { rig.model.isItemBesideList }
            try await window.settle { rig.model.page.selectedRowPlace?.isClear == true }
            #expect(rig.model.page.selectedRowPlace?.isClear == true, "The first row is in view.")
            #expect(abs((window.scrollOffset ?? 0) - top) < 1, "The list stays at its top.")
        }

        /// The gallery's columns change as it folds beside the item and opens out again, and the selected row keeps its
        /// place on screen through both, from the top of what shows to its foot.
        @Test(arguments: [ListDisplay.list, .gallery], [13.0, 24])
        func aRowOpenedBesideTheListStaysWhereItWasOnScreen(display: ListDisplay, textSize: CGFloat) async throws {
            let rig = try makeRig(opening: .besideList)
            rig.model.page.display = display
            let window = ListWindow(rig, size: NSSize(width: 1182, height: 760), textSize: textSize)
            defer { window.close() }
            try await window.settle()
            rig.model.sync()
            try await window.settle { rig.model.page.listing != nil }
            // A row cut at the top or too tall for the room above the selection bar sits just clear of either.
            func isAt(_ offset: CGFloat) -> Bool {
                guard let selected = rig.model.page.selectedRowPlace, selected.isShown else { return false }
                let room = selected.place.area.height - selected.place.frame.height
                return abs(selected.place.frame.minY - selected.place.area.minY - min(max(offset, 0), room)) <= 1
            }

            for pick in [0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.9] {
                try scroll(window, toward: 0.2 + pick / 10)
                try await window.settle()
                let visible = rig.model.page.viewport.visible.sorted()
                rig.model.page.select(only: visible[Int(Double(visible.count - 1) * pick)])
                try await window.settle { selectedRowOffset(rig) != nil }
                let selected = try #require(selectedRowOffset(rig))

                window.press(ListWindow.Key.return)
                try await window.settle { rig.model.isItemBesideList }
                try await window.settle { isAt(selected) }
                let beside = try #require(selectedRowOffset(rig))

                rig.model.closeItem()
                try await window.settle { !rig.model.isItemBesideList }
                try await window.settle { isAt(beside) }
            }
        }

        @Test func escapeAtTheEndOfTheListClearsTheSelectionAndLeavesTheListStill() async throws {
            let rig = try makeRig(opening: .fullPane)
            let window = try await openAtTheEnd(rig)
            defer { window.close() }
            try await window.settle()
            let before = try #require(window.scrollOffset)

            window.press(ListWindow.Key.escape)
            try await window.settle { rig.model.page.selection.isEmpty }
            try await window.settle()
            #expect(rig.model.page.selection.isEmpty)
            let after = window.scrollOffset ?? 0
            #expect(abs(after - before) < 1, "\(after) \(before)")

            window.press(ListWindow.Key.up)
            try await window.settle { rig.model.page.selection.ids == ["r\(rowCount - 2)"] }
            #expect(rig.model.page.selection.ids == ["r\(rowCount - 2)"], "The first arrow moves on from the last row.")
        }

        @Test func eachPlaceKeepsItsOwnPlaceInTheList() async throws {
            let rig = try makeRig(opening: .fullPane)
            let window = try await openAtTheEnd(rig)
            defer { window.close() }

            rig.model.go(to: .library)
            try await window.settle { isInView(0, rig) }
            #expect(isInView(0, rig), "A place not left before starts at its top.")
            #expect(!isInView(rowCount - 1, rig))

            rig.model.go(to: .allItems)
            try await window.settle { isInView(rowCount - 1, rig) }
            #expect(isInView(rowCount - 1, rig), "All Items is where it was left.")
        }

        /// Scrolls the list down to `fraction` of its length in small steps, as a person's scroll does, so the rows the
        /// list has drawn behind the screen are left in place.
        private func scroll(_ window: ListWindow, toward fraction: CGFloat) throws {
            let scrollView = try #require(window.scrollViews.first)
            let length = try #require(scrollView.documentView).frame.height
            let steps = 60
            for step in 1...steps {
                scrollView.contentView.scroll(to: NSPoint(x: 0, y: length * fraction * CGFloat(step) / CGFloat(steps)))
                scrollView.reflectScrolledClipView(scrollView.contentView)
                window.pass()
            }
        }

        @Test func roundTripsBetweenPlacesLeaveEachAtTheSameFirstRow() async throws {
            let rig = try makeRig(opening: .fullPane)
            let libraryRows = (0..<1_300).map { ItemRow.make("l\($0)", title: "Library \($0)") }
            rig.source.answer = { $0.filters.tier == .library ? libraryRows : nil }
            rig.source.rereadsOnChange = true
            let window = ListWindow(rig)
            defer { window.close() }
            try await window.settle()
            rig.model.sync()
            try await window.settle { rig.model.page.listing != nil }

            try scroll(window, toward: 0.2)
            try await window.settle()
            rig.model.go(to: .library)
            try await window.settle { rig.model.place == .library }
            try await window.settle()
            try scroll(window, toward: 0.05)
            try await window.settle()
            let library = try #require(rig.model.page.listSpots[.library]?.index)
            rig.model.go(to: .allItems)
            try await window.settle()
            let allItems = try #require(rig.model.page.listSpots[.allItems]?.index)
            #expect(allItems > 300, "All Items is far down.")

            for round in 1...3 {
                rig.model.go(to: .library)
                try await window.settle()
                #expect(
                    rig.model.page.viewport.top.map { abs($0 - library) < 5 } == true,
                    "Library, round \(round): \(String(describing: rig.model.page.viewport.top)) not \(library)")
                rig.model.go(to: .allItems)
                try await window.settle()
                #expect(
                    rig.model.page.viewport.top.map { abs($0 - allItems) < 5 } == true,
                    "All Items, round \(round): \(String(describing: rig.model.page.viewport.top)) not \(allItems)")
            }
        }

        @Test(arguments: [ListDisplay.gallery, .list])
        func showingTheListAsAnotherKeepsItsPlace(display: ListDisplay) async throws {
            let rig = try makeRig(opening: .fullPane)
            rig.model.page.display = display == .list ? .gallery : .list
            let window = ListWindow(rig)
            defer { window.close() }
            try await window.settle()
            rig.model.sync()
            try await window.settle { rig.model.page.listing != nil }
            try scroll(window, toward: 0.2)
            try await window.settle()
            let top = try #require(rig.model.page.viewport.top)
            #expect(top > 100, "The list is far down.")

            rig.model.page.display = display
            try await window.settle()
            try await window.settle {
                rig.model.page.viewport.top.map { abs($0 - top) < rig.model.page.galleryColumns } == true
            }
            #expect(
                rig.model.page.viewport.top.map { abs($0 - top) < rig.model.page.galleryColumns } == true,
                "\(String(describing: rig.model.page.viewport.top)) was \(top)")
        }

        /// The filter button is out of sight while the list is far down, so an accessibility press on it also makes the
        /// scroll view jump to it, which the test does as the press does: in the same update that shows the filter row.
        @Test func theFilterRowShowingWhileScrolledFarDownKeepsTheListWhereItIsWithRowsDrawn() async throws {
            let rig = try makeRig(opening: .fullPane)
            let window = ListWindow(rig)
            defer { window.close() }
            try await window.settle()
            rig.model.sync()
            try await window.settle { rig.model.page.listing != nil }
            try scroll(window, toward: 0.48)
            try await window.settle()
            let top = try #require(rig.model.page.viewport.top)
            #expect(top > 500, "The list is far down.")

            rig.model.page.filtersShown = true
            let scrollView = try #require(window.scrollViews.first)
            scrollView.contentView.scroll(to: .zero)
            scrollView.reflectScrolledClipView(scrollView.contentView)
            try await window.settle { rig.model.page.viewport.top.map { abs($0 - top) < 5 } == true }
            #expect(!rig.model.page.viewport.visible.isEmpty, "Rows are on screen.")
            #expect(
                rig.model.page.viewport.top.map { abs($0 - top) < 5 } == true,
                "\(String(describing: rig.model.page.viewport.top)) was \(top)")
            #expect((window.scrollOffset ?? 0) > 10_000, "The scroll view is where the rows are.")

            rig.model.page.filtersShown = false
            try await window.settle { rig.model.page.viewport.top.map { abs($0 - top) < 5 } == true }
            #expect(
                rig.model.page.viewport.top.map { abs($0 - top) < 5 } == true,
                "\(String(describing: rig.model.page.viewport.top)) was \(top)")
        }

        @Test func changingOpenItemsToBesideTheListKeepsTheListsPlace() async throws {
            let rig = try makeRig(opening: .fullPane)
            let window = ListWindow(rig)
            defer { window.close() }
            try await window.settle()
            rig.model.sync()
            try await window.settle { rig.model.page.listing != nil }
            try scroll(window, toward: 0.2)
            try await window.settle()
            let top = try #require(rig.model.page.viewport.top)
            rig.model.open("r\(top + 3)")
            try await window.settle { rig.model.placeIsHidden }
            try await window.settle()

            rig.preferences.itemOpening = .besideList
            try await window.settle { rig.model.isItemBesideList }
            try await window.settle { rig.model.page.viewport.top.map { abs($0 - top) < 5 } == true }
            #expect(
                rig.model.page.viewport.top.map { abs($0 - top) < 5 } == true,
                "\(String(describing: rig.model.page.viewport.top)) was \(top)")
        }

        @Test func theSelectionBarLeavesTheListRoomToScrollClearOfIt() async throws {
            let rig = try makeRig(opening: .fullPane)
            let window = ListWindow(rig)
            defer { window.close() }
            try await window.settle()
            rig.model.sync()
            try await window.settle { rig.model.page.listing != nil }
            func foot() -> CGFloat { window.scrollViews.first?.contentInsets.bottom ?? 0 }
            #expect(foot() == 0, "Nothing is selected, so the rows run to the foot.")

            rig.model.page.click(3, command: false, shift: false)
            try await window.settle { foot() > 0 }
            #expect(foot() >= 40, "The bar's height is kept clear at the foot: \(foot()).")

            rig.model.page.selection.clear()
            try await window.settle { foot() == 0 }
            #expect(foot() == 0)
        }

        @Test(arguments: [ListDisplay.list, .gallery])
        func aSelectedRowUnderTheSelectionBarIsScrolledClearOfItWhenTheListComesBack(
            display: ListDisplay
        ) async throws {
            let rig = try makeRig(opening: .fullPane)
            rig.model.page.display = display
            let window = ListWindow(rig)
            defer { window.close() }
            try await window.settle()
            rig.model.sync()
            try await window.settle { rig.model.page.listing != nil }
            try scroll(window, toward: 0.2)
            try await window.settle()
            let top = try #require(rig.model.page.viewport.top)

            // Selects down the page until a row sits partly under the selection bar, as a row selected low does.
            var covered: Int?
            for index in stride(from: top, to: top + 60, by: rig.model.page.grid.columns) {
                rig.model.page.click(index, command: false, shift: false)
                try await window.settle {
                    rig.model.page.selectedRowPlace?.index == index && rig.model.page.viewport.foot > 0
                }
                if rig.model.page.selectedRowPlace.map({ $0.isShown && !$0.isClear }) == true {
                    covered = index
                    break
                }
            }
            let index = try #require(covered, "A row sits partly under the selection bar.")

            rig.model.open("r\(index)")
            try await window.settle { rig.model.placeIsHidden }
            try await window.settle()
            rig.model.back()
            try await window.settle { !rig.model.placeIsHidden }
            try await window.settle { rig.model.page.selectedRowPlace?.isClear == true }
            #expect(
                rig.model.page.selectedRowPlace?.isClear == true,
                "\(String(describing: rig.model.page.selectedRowPlace)) foot \(rig.model.page.viewport.foot)")
        }

        @Test(arguments: [ListDisplay.gallery, .list])
        func showingTheListAsAnotherBringsTheSelectedRowIntoViewClearOfTheSelectionBar(
            display: ListDisplay
        ) async throws {
            let rig = try makeRig(opening: .fullPane)
            rig.model.page.display = display == .list ? .gallery : .list
            let window = ListWindow(rig)
            defer { window.close() }
            try await window.settle()
            rig.model.sync()
            try await window.settle { rig.model.page.listing != nil }
            try scroll(window, toward: 0.2)
            try await window.settle()
            let last = try #require(rig.model.page.viewport.visible.max())
            #expect(last > 100, "The list is far down.")

            // The selection bar comes up over the row just selected, the last in view, which moves clear of it.
            rig.model.page.click(last, command: true, shift: false)
            try await window.settle { rig.model.page.selection.count == 1 }
            try await window.settle { rig.model.page.selectedRowPlace?.isClear == true }
            rig.model.page.display = display
            try await window.settle { rig.model.page.selectedRowPlace?.isClear == true }
            #expect(isInView(last, rig), "The selected row is in view.")
            #expect(
                rig.model.page.selectedRowPlace?.isClear == true,
                "\(String(describing: rig.model.page.selectedRowPlace)) foot \(rig.model.page.viewport.foot)")
        }

        /// A selected row cut by the selection bar, or by the top of the list, moves just clear of it as the bar comes up,
        /// not to the middle of the list.
        @Test(arguments: [ListDisplay.list, .gallery], [false, true])
        func aCutRowMovesJustClearAsTheSelectionBarComesUp(display: ListDisplay, atTop: Bool) async throws {
            let rig = try makeRig(opening: .fullPane)
            rig.model.page.display = display
            let window = ListWindow(rig)
            defer { window.close() }
            try await window.settle()
            rig.model.sync()
            try await window.settle { rig.model.page.listing != nil }
            try scroll(window, toward: 0.2)
            try await window.settle()
            let visible = rig.model.page.viewport.visible
            let index = try #require(atTop ? visible.min().map { $0 + rig.model.page.grid.columns } : visible.max())

            // Finds where the row sits, then moves the list so the bar or the top cuts 20 points off it.
            rig.model.page.click(index, command: true, shift: false)
            try await window.settle { rig.model.page.viewport.foot > 0 && rig.model.page.selectedRowPlace != nil }
            let found = try #require(rig.model.page.selectedRowPlace?.place)
            rig.model.page.selection.clear()
            try await window.settle { rig.model.page.viewport.foot == 0 }
            let shift = atTop ? found.frame.minY - found.area.minY + 20 : found.frame.maxY - found.area.maxY - 20
            let scrollView = try #require(window.scrollViews.first)
            let offset = scrollView.contentView.bounds.origin.y
            scrollView.contentView.scroll(to: NSPoint(x: 0, y: offset + shift))
            scrollView.reflectScrolledClipView(scrollView.contentView)
            try await window.settle()

            rig.model.page.click(index, command: true, shift: false)
            try await window.settle { rig.model.page.viewport.foot > 0 && rig.model.page.selectedRowPlace != nil }
            try await window.settle { rig.model.page.selectedRowPlace?.isClear == true }
            let place = try #require(rig.model.page.selectedRowPlace?.place)
            // A gallery's line keeps the gutter above its cards, so a card brought to the top sits that far down.
            let gap = atTop ? place.frame.minY - place.area.minY : place.area.maxY - place.frame.maxY
            #expect(gap >= -1 && gap <= 4 + (atTop ? Spacing.gutter : 0), "The row is \(gap) clear: \(place)")
        }

        @Test func theOpenItemLeavesTheSelectionOnceTheMarfaNoLongerHoldsIt() async throws {
            let rig = try makeRig(opening: .besideList)
            let window = ListWindow(rig)
            defer { window.close() }
            try await window.settle()
            rig.model.sync()
            try await window.settle { rig.model.page.listing != nil }
            rig.model.page.click(3, command: false, shift: false)
            rig.model.page.click(5, command: true, shift: false)
            rig.model.open("r3")
            try await window.settle { rig.model.page.watcher?.row != nil }
            #expect(rig.model.page.selection.ids == ["r3", "r5"])

            rig.source.itemListing("r3")?.rows = []
            try await window.settle { !rig.model.page.selection.contains("r3") }
            #expect(rig.model.page.selection.ids == ["r5"], "Only the item that is gone leaves the selection.")
        }

        @Test func changingWhereItemsOpenKeepsTheOpenItemsPage() async throws {
            let count = EditorCount()
            let rig = try makeRig(opening: .fullPane, count: count)
            let window = ListWindow(rig)
            defer { window.close() }
            try await window.settle()
            rig.model.sync()
            try await window.settle { rig.model.page.listing != nil }
            rig.model.open("r3")
            try await window.settle { count.appeared == 1 }
            #expect(count.appeared == 1, "The editor shows once the item is open.")

            rig.preferences.itemOpening = .besideList
            try await window.settle { rig.model.isItemBesideList }
            rig.preferences.itemOpening = .fullPane
            try await window.settle { !rig.model.isItemBesideList }

            #expect(count.appeared == 1, "The page was not made again.")
            #expect(count.disappeared == 0, "The page did not go.")
        }

        @Test func homeIsNotMadeWhileAnItemFillsThePage() async throws {
            let home = EditorCount()
            let rows = (0..<20).map { ItemRow.make("r\($0)", title: "Row \($0)") }
            let rig = try Rig(world: rows, place: .home)
            rig.preferences.itemOpening = .fullPane
            let window = ListWindow(rig, homeAttention: home.homeAttention)
            defer { window.close() }
            try await window.settle()
            rig.model.sync()
            try await window.settle { home.appeared == 1 }
            #expect(home.appeared == 1, "Home is made once it shows.")

            rig.model.open("r3")
            try await window.settle { home.disappeared == 1 }
            #expect(home.disappeared == 1, "Home goes while the item fills the page.")

            rig.model.back()
            try await window.settle { home.appeared == 2 }
            #expect(home.appeared == 2, "Home is made again when the item closes.")
        }

        @Test func theCollectionsCardsAreNotMadeWhileAnItemFillsThePage() async throws {
            let collections = (0..<5).map {
                ItemRow.make("c\($0)", title: "Collection \($0)", type: BarPlace.collectionType)
            }
            // A collection opens as its own page, so the item that fills this one is a note.
            let note = ItemRow.make("n1", title: "Note", type: "core.note")
            let rig = try Rig(world: collections + [note], place: .type(BarPlace.collectionType))
            rig.preferences.itemOpening = .fullPane
            rig.marfa.recent.record("c1")
            let window = ListWindow(rig)
            defer { window.close() }
            func recentReads() -> Int {
                rig.source.made.filter { $0.query.filters.filter?.hasPrefix("id in") == true }.count
            }
            try await window.settle()
            rig.model.sync()
            try await window.settle { recentReads() == 1 }
            #expect(recentReads() == 1, "The recent collections are read once the page shows.")

            rig.model.open("n1")
            try await window.settle { rig.model.placeIsHidden }
            try await window.settle()
            #expect(recentReads() == 1, "Nothing is read while the item fills the page.")

            rig.model.back()
            try await window.settle { !rig.model.placeIsHidden }
            try await window.settle { recentReads() == 2 }
            #expect(recentReads() == 2, "The cards went with the page and are made again.")
            #expect(rig.model.place == .type(BarPlace.collectionType), "The list is still at its place.")
        }

        @Test(.timeLimit(.minutes(3)))
        func theOpenedRowStaysThePlaceAndIsInViewWhenTheListComesBack() async throws {
            let rig = try Rig(place: .allItems)
            rig.source.longList = 50_000
            rig.preferences.itemOpening = .fullPane
            let window = ListWindow(rig)
            defer { window.close() }
            try await window.settle()
            rig.model.sync()
            try await window.draw { rig.model.page.listing != nil }
            window.press(ListWindow.Key.end)
            try await window.draw { rig.model.page.viewport.visible.contains(49_999) }

            window.press(ListWindow.Key.return)
            try await window.draw { rig.model.placeIsHidden }
            try await window.settle()
            #expect(rig.model.page.listSpots[.allItems]?.itemID == "id-49999", "Hiding the list keeps the opened row.")

            rig.model.back()
            try await window.draw { !rig.model.placeIsHidden }
            try await window.draw { isInView(49_999, rig) }
            #expect(rig.model.page.listSpots[.allItems]?.itemID == "id-49999", "The opened row is still the place.")
            #expect(rig.model.page.listSpots[.allItems]?.isOpened == true)
            #expect(isInView(49_999, rig), "The opened row is in view.")
        }

        @Test func aHiddenListCannotTakeTheKeyboardAndCostsNoRowRead() async throws {
            let rig = try makeRig(opening: .fullPane)
            let window = try await openAtTheEnd(rig)
            defer { window.close() }
            let listing = try #require(rig.model.page.listing as? FakeListing)

            rig.model.open("r5")
            try await window.settle { rig.model.placeIsHidden }
            let reads = listing.rowReads.count
            window.press(ListWindow.Key.down)
            try await window.settle()
            #expect(rig.model.page.selection.ids == ["r\(rowCount - 1)"], "A key does not reach the hidden list.")
            #expect(listing.rowReads.count == reads, "The hidden list reads no more rows.")
        }
    }
}
