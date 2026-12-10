import AppKit
import BrowserCore
import Marfa
import SwiftUI
import TestSupport
import Testing

@testable import BrowserShell

extension RealWindowTests {
    /// The keyboard and the list, in a real window that is made but never shown: the palette and Quick Add give it back
    /// as they close.
    @MainActor @Suite(.serialized) struct ListKeyboardWindowTests {
        private func makeRig() throws -> Rig {
            let rig = try Rig(world: (0..<30).map { .make("r\($0)") }, place: .allItems)
            return rig
        }

        private func openList(_ rig: Rig) async throws -> ListWindow {
            let window = ListWindow(rig)
            try await window.settle()
            rig.model.sync()
            try await window.settle { rig.model.page.listing != nil }
            rig.model.page.click(0, command: false, shift: false)
            return window
        }

        @Test func theListHoldsTheKeyboardAfterThePaletteClosesOnEscape() async throws {
            let rig = try makeRig()
            let window = try await openList(rig)
            defer { window.close() }

            rig.model.openPalette(.items)
            try await window.settle { rig.model.paletteHost.palette.isShown }
            window.press(ListWindow.Key.escape)
            try await window.settle { !rig.model.paletteHost.palette.isShown }
            try await window.settle()

            window.press(ListWindow.Key.down)
            try await window.settle()
            #expect(rig.model.page.selection.ids == ["r1"], "Down moves the selection: \(rig.model.page.selection.ids)")
        }

        @Test func theListHoldsTheKeyboardAfterAnItemBesideItClosesWithItsCloseButton() async throws {
            let rig = try makeRig()
            rig.preferences.itemOpening = .besideList
            let window = try await openList(rig)
            defer { window.close() }

            rig.model.open("r0")
            try await window.settle { rig.model.isItemBesideList }
            // An accessibility press on Close takes the keyboard from nothing, so the window holds it.
            window.window.makeFirstResponder(window.window)
            rig.model.closeItem()
            try await window.settle { !rig.model.isItemBesideList }
            try await window.settle()

            window.press(ListWindow.Key.down)
            try await window.settle()
            #expect(rig.model.page.selection.ids == ["r1"], "Down moves the selection: \(rig.model.page.selection.ids)")
        }

        @Test func theListHoldsTheKeyboardAfterQuickAddClosesOnEscape() async throws {
            let rig = try makeRig()
            let window = try await openList(rig)
            defer { window.close() }

            rig.model.showQuickAdd()
            try await window.settle { rig.model.quickAddHost.quickAdd != nil }
            window.press(ListWindow.Key.escape)
            try await window.settle { rig.model.quickAddHost.quickAdd == nil }
            try await window.settle()

            window.press(ListWindow.Key.down)
            try await window.settle()
            #expect(rig.model.page.selection.ids == ["r1"], "Down moves the selection: \(rig.model.page.selection.ids)")
        }

        /// What the Mac's Delete key sends: U+007F with key code 51, which is neither `KeyEquivalent.delete` (U+0008)
        /// nor `.deleteForward` (U+F728).
        @Test(arguments: [NSEvent.ModifierFlags(), .command])
        func theMacsDeleteKeyMovesTheSelectionToTheBinOnceInTheList(flags: NSEvent.ModifierFlags) async throws {
            let rig = try makeRig()
            let window = try await openList(rig)
            defer { window.close() }
            try await window.settle()

            window.press("\u{7F}", flags, code: 51)
            try await window.settle { !rig.backend.deleted.isEmpty }
            #expect(rig.backend.deleted.map(\.named) == [["r0"]])
        }

        @Test func optionCommandDeleteRestoresInTheBinAndDoesNotDelete() async throws {
            let rig = try Rig(world: [.make("r0", state: .trashed), .make("r1", state: .trashed)], place: .bin)
            let window = ListWindow(rig)
            defer { window.close() }
            try await window.settle()
            rig.model.sync()
            try await window.settle { rig.model.page.listing != nil }
            rig.model.page.click(0, command: false, shift: false)
            try await window.settle()

            window.press("\u{7F}", [.command, .option], code: 51)
            try await window.settle { !rig.backend.applied.isEmpty }
            #expect(rig.backend.applied.map(\.0) == [.restore])
            #expect(rig.backend.applied.map(\.1) == [["r0"]])
            #expect(rig.model.deletes.confirmation == nil)
        }

        /// The menu bar reads `shellListHasFocus` from the focused list, so Move to Bin has its shortcut only if the
        /// list publishes it while it holds the keyboard.
        @Test func theListPublishesThatItHoldsTheKeyboardForTheMenuBar() async throws {
            let rig = try makeRig()
            let seen = FocusedListSeen()
            let window = ListWindow(rig, alongside: AnyView(FocusedListProbe(seen: seen)))
            defer { window.close() }
            try await window.settle()
            rig.model.sync()
            try await window.settle { rig.model.page.listing != nil }
            rig.model.page.click(0, command: false, shift: false)
            try await window.settle { seen.value == true }
            #expect(seen.value == true)
        }
    }
}

@MainActor
struct KeyboardReturnTests {
    private func window(holding field: Bool) -> (NSWindow, NSTextField) {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 200, height: 100), styleMask: [.titled], backing: .buffered,
            defer: true)
        let content = NSView()
        let text = NSTextField()
        text.isEditable = true
        content.addSubview(text)
        window.contentView = content
        if field { window.makeFirstResponder(text) }
        return (window, text)
    }

    @Test func aFieldThatHeldTheKeyboardBeforeGetsItBackAndTheListDoesNotTakeIt() throws {
        let rig = try Rig(world: [.make("a")])
        rig.model.sync()
        let (window, text) = window(holding: true)
        rig.model.keyboard.window = { window }

        rig.model.noteKeyboardBeforeOverlay()
        window.makeFirstResponder(nil)
        rig.model.overlayClosed()

        #expect(window.firstResponder === text || (window.firstResponder as? NSTextView)?.delegate === text)
        #expect(rig.model.listKeyboardReturns == 0)
    }

    @Test func aListThatHeldTheKeyboardBeforeIsGivenItBack() throws {
        let rig = try Rig(world: [.make("a")])
        rig.model.sync()
        let (window, _) = window(holding: false)
        rig.model.keyboard.window = { window }

        rig.model.noteKeyboardBeforeOverlay()
        rig.model.overlayClosed()

        #expect(rig.model.listKeyboardReturns == 1)
    }

    @Test func aCloseThatMovedToAnotherPlaceGivesNothingBack() throws {
        let rig = try Rig(world: [.make("a")])
        rig.model.sync()
        let (window, _) = window(holding: false)
        rig.model.keyboard.window = { window }

        rig.model.noteKeyboardBeforeOverlay()
        rig.model.go(to: .library)
        rig.model.overlayClosed()

        #expect(rig.model.listKeyboardReturns == 0)
    }

    @Test func aCloseWithASheetOpenGivesNothingBack() throws {
        let rig = try Rig(world: [.make("a")])
        rig.model.sync()
        let (window, _) = window(holding: false)
        rig.model.keyboard.window = { window }

        rig.model.noteKeyboardBeforeOverlay()
        rig.model.sheets.nameSheet = .newCollection
        rig.model.overlayClosed()

        #expect(rig.model.listKeyboardReturns == 0)
    }
}

@MainActor
final class FocusedListSeen {
    var value: Bool?
}

private struct FocusedListProbe: View {
    let seen: FocusedListSeen
    @FocusedValue(\.shellListHasFocus) private var hasFocus

    var body: some View {
        Color.clear.onChange(of: hasFocus, initial: true) { seen.value = hasFocus }
    }
}
