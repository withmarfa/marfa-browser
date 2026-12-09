import AppKit
import BrowserCore
import BrowserDesign
import Marfa
import SwiftUI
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

        private func makeRig(opening: ItemOpening, count: EditorCount = EditorCount()) -> Rig {
            let rows = (0..<rowCount).map { ItemRow.make("r\($0)", title: "Row \($0)") }
            let rig = Rig(world: rows, place: .allItems, panes: count.panes)
            rig.preferences.itemOpening = opening
            return rig
        }

        /// Opens a window on the list, with the last row selected and in view.
        private func openAtTheEnd(_ rig: Rig) async throws -> ListWindow {
            let window = ListWindow(rig)
            try await window.settle()
            rig.model.sync()
            try await window.settle { rig.model.listing != nil }
            window.press(ListWindow.Key.end)
            try await window.settle { rig.model.viewport.visible.contains(rowCount - 1) }
            return window
        }

        /// The list estimates the height of rows it has not drawn, so a place far down moves a little as the rows round it
        /// are drawn again; it stays within a few in a hundred of where it was, which is a long way from the top.
        private func stayedNear(_ before: CGFloat, _ window: ListWindow) -> Bool {
            guard let offset = window.scrollOffset else { return false }
            return abs(offset - before) < before * 0.03
        }

        private func isInView(_ index: Int, _ rig: Rig) -> Bool { rig.model.viewport.visible.contains(index) }

        @Test func goingBackFromAFullPaneItemReturnsTheListToWhereItWas() async throws {
            let rig = makeRig(opening: .fullPane)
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
            let rig = makeRig(opening: .besideList)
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

        @Test func eachPlaceKeepsItsOwnPlaceInTheList() async throws {
            let rig = makeRig(opening: .fullPane)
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

        @Test func changingWhereItemsOpenKeepsTheOpenItemsPage() async throws {
            let count = EditorCount()
            let rig = makeRig(opening: .fullPane, count: count)
            let window = ListWindow(rig)
            defer { window.close() }
            try await window.settle()
            rig.model.sync()
            try await window.settle { rig.model.listing != nil }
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
            let rig = Rig(world: rows, place: .home)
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
            let rig = Rig(world: collections, place: .type(BarPlace.collectionType))
            rig.preferences.itemOpening = .fullPane
            rig.model.recentlyOpened.record("c1")
            let window = ListWindow(rig)
            defer { window.close() }
            func recentReads() -> Int {
                rig.source.made.filter { $0.query.filters.filter?.hasPrefix("id in") == true }.count
            }
            try await window.settle()
            rig.model.sync()
            try await window.settle { recentReads() == 1 }
            #expect(recentReads() == 1, "The recent collections are read once the page shows.")

            rig.model.open("c3")
            try await window.settle { rig.model.placeIsHidden }
            try await window.settle()
            #expect(recentReads() == 1, "Nothing is read while the item fills the page.")

            rig.model.back()
            try await window.settle { !rig.model.placeIsHidden }
            try await window.settle { recentReads() == 2 }
            #expect(recentReads() == 2, "The cards went with the page and are made again.")
            #expect(rig.model.place == .type(BarPlace.collectionType), "The list is still at its place.")
        }

        @Test func theOpenedRowStaysThePlaceAndIsInViewWhenTheListComesBack() async throws {
            let rig = Rig(place: .allItems)
            rig.source.longList = 50_000
            rig.preferences.itemOpening = .fullPane
            let window = ListWindow(rig)
            defer { window.close() }
            try await window.settle()
            rig.model.sync()
            try await window.settle { rig.model.listing != nil }
            window.press(ListWindow.Key.end)
            try await window.settle { rig.model.viewport.visible.contains(49_999) }

            window.press(ListWindow.Key.return)
            try await window.settle { rig.model.placeIsHidden }
            try await window.settle()
            #expect(rig.model.listSpots[.allItems]?.itemID == "id-49999", "Hiding the list keeps the opened row.")

            rig.model.back()
            try await window.settle { !rig.model.placeIsHidden }
            try await window.settle { isInView(49_999, rig) }
            #expect(rig.model.listSpots[.allItems]?.itemID == "id-49999", "The opened row is still the place.")
            #expect(rig.model.listSpots[.allItems]?.isOpened == true)
            #expect(isInView(49_999, rig), "The opened row is in view.")
        }

        @Test func aHiddenListCannotTakeTheKeyboardAndCostsNoRowRead() async throws {
            let rig = makeRig(opening: .fullPane)
            let window = try await openAtTheEnd(rig)
            defer { window.close() }
            let listing = try #require(rig.model.listing as? FakeListing)

            rig.model.open("r5")
            try await window.settle { rig.model.placeIsHidden }
            let reads = listing.rowReads.count
            window.press(ListWindow.Key.down)
            try await window.settle()
            #expect(rig.model.selection.ids == ["r\(rowCount - 1)"], "A key does not reach the hidden list.")
            #expect(listing.rowReads.count == reads, "The hidden list reads no more rows.")
        }
    }
}
