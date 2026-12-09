import AppKit
import BrowserCore
import SwiftUI
import Testing

@testable import BrowserShell

extension RealWindowTests {
    /// The keyboard and the list, in a real window that is made but never shown: the palette and Quick Add give it back
    /// as they close.
    @MainActor @Suite(.serialized) struct ListKeyboardWindowTests {
        private func makeRig() -> Rig {
            let rig = Rig(world: (0..<30).map { .make("r\($0)") }, place: .allItems)
            return rig
        }

        private func openList(_ rig: Rig) async throws -> ListWindow {
            let window = ListWindow(rig)
            try await window.settle()
            rig.model.sync()
            try await window.settle { rig.model.listing != nil }
            rig.model.click(0, command: false, shift: false)
            return window
        }

        @Test func theListHoldsTheKeyboardAfterThePaletteClosesOnEscape() async throws {
            let rig = makeRig()
            let window = try await openList(rig)
            defer { window.close() }

            rig.model.openPalette(.items)
            try await window.settle { rig.model.palette.isShown }
            window.press(ListWindow.Key.escape)
            try await window.settle { !rig.model.palette.isShown }
            try await window.settle()

            window.press(ListWindow.Key.down)
            try await window.settle()
            #expect(rig.model.selection.ids == ["r1"], "Down moves the selection: \(rig.model.selection.ids)")
        }

        @Test func theListHoldsTheKeyboardAfterAnItemBesideItClosesWithItsCloseButton() async throws {
            let rig = makeRig()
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
            #expect(rig.model.selection.ids == ["r1"], "Down moves the selection: \(rig.model.selection.ids)")
        }

        @Test func theListHoldsTheKeyboardAfterQuickAddClosesOnEscape() async throws {
            let rig = makeRig()
            let window = try await openList(rig)
            defer { window.close() }

            rig.model.showQuickAdd()
            try await window.settle { rig.model.quickAdd != nil }
            window.press(ListWindow.Key.escape)
            try await window.settle { rig.model.quickAdd == nil }
            try await window.settle()

            window.press(ListWindow.Key.down)
            try await window.settle()
            #expect(rig.model.selection.ids == ["r1"], "Down moves the selection: \(rig.model.selection.ids)")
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

    @Test func aFieldThatHeldTheKeyboardBeforeGetsItBackAndTheListDoesNotTakeIt() {
        let rig = Rig(world: [.make("a")])
        rig.model.sync()
        let (window, text) = window(holding: true)
        rig.model.keyboard.window = { window }

        rig.model.noteKeyboardBeforeOverlay()
        window.makeFirstResponder(nil)
        rig.model.overlayClosed()

        #expect(window.firstResponder === text || (window.firstResponder as? NSTextView)?.delegate === text)
        #expect(rig.model.listKeyboardReturns == 0)
    }

    @Test func aListThatHeldTheKeyboardBeforeIsGivenItBack() {
        let rig = Rig(world: [.make("a")])
        rig.model.sync()
        let (window, _) = window(holding: false)
        rig.model.keyboard.window = { window }

        rig.model.noteKeyboardBeforeOverlay()
        rig.model.overlayClosed()

        #expect(rig.model.listKeyboardReturns == 1)
    }

    @Test func aCloseThatMovedToAnotherPlaceGivesNothingBack() {
        let rig = Rig(world: [.make("a")])
        rig.model.sync()
        let (window, _) = window(holding: false)
        rig.model.keyboard.window = { window }

        rig.model.noteKeyboardBeforeOverlay()
        rig.model.go(to: .library)
        rig.model.overlayClosed()

        #expect(rig.model.listKeyboardReturns == 0)
    }

    @Test func aCloseWithASheetOpenGivesNothingBack() {
        let rig = Rig(world: [.make("a")])
        rig.model.sync()
        let (window, _) = window(holding: false)
        rig.model.keyboard.window = { window }

        rig.model.noteKeyboardBeforeOverlay()
        rig.model.nameSheet = .newCollection
        rig.model.overlayClosed()

        #expect(rig.model.listKeyboardReturns == 0)
    }
}
