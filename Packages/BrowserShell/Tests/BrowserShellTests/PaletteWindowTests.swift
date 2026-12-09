import AppKit
import BrowserCore
import BrowserDesign
import SwiftUI
import Testing

@testable import BrowserShell

extension RealWindowTests {
    /// The palette in a real window that is made but never shown: where it sits, and where the keyboard goes as it and its
    /// Actions open.
    ///
    /// Keys are sent to the window as AppKit sends them, each after one display pass, which is what AppKit runs before it
    /// takes the next event. So a key that a test sends straight after a change is a key pressed straight after it.
    @MainActor @Suite(.serialized) struct PaletteWindowTests {
        private let paletteField = String(localized: DesignWords.searchItemsPrompt.text)
        private let actionsField = String(localized: DesignWords.searchActionsPrompt.text)

        private func makeWindow(_ rig: Rig, bar: WindowBar = .standard) -> NSWindow {
            let window = KeyWindow(
                contentRect: NSRect(x: 0, y: 0, width: 1440, height: 900),
                styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(
                rootView: ShellWindow(model: rig.model, homeAttention: { AnyView(EmptyView()) })
                    .environment(\.windowBar, bar))
            NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: window)
            return window
        }

        private func makeRig(place: Place) -> Rig {
            let rig = Rig(world: [.make("a", title: "Lisbon in May"), .make("b", title: "Book club")], place: place)
            rig.backend.searchHits["book"] = [FoundItem(row: .make("b", title: "Book club"), excerpt: nil)]
            return rig
        }

        /// Lets the window's tasks, the searches and AppKit's layout run, then waits until `reached` holds.
        private func settle(_ window: NSWindow, until reached: () -> Bool = { true }) async throws {
            for _ in 0..<5 {
                pass(window)
                try await Task.sleep(for: .milliseconds(20))
            }
            pass(window)
            try await reach {
                if reached() { return true }
                pass(window)
                return false
            }
        }

        /// What AppKit does between two events: the update, layout and drawing of what changed.
        private func pass(_ window: NSWindow) {
            window.layoutIfNeeded()
            window.displayIfNeeded()
        }

        /// The placeholder of the text field that has the keyboard, or `nil` when no text field has it.
        private func fieldWithKeyboard(in window: NSWindow) -> String? {
            let responder = window.firstResponder
            let field = (responder as? NSTextField) ?? ((responder as? NSTextView)?.delegate as? NSTextField)
            return field.map { $0.placeholderAttributedString?.string ?? $0.placeholderString ?? "" }
        }

        private func press(
            _ characters: String, _ flags: NSEvent.ModifierFlags = [], code: UInt16 = 0, in window: NSWindow
        ) {
            pass(window)
            for type in [NSEvent.EventType.keyDown, .keyUp] {
                guard
                    let event = NSEvent.keyEvent(
                        with: type, location: .zero, modifierFlags: flags,
                        timestamp: ProcessInfo.processInfo.systemUptime,
                        windowNumber: window.windowNumber, context: nil, characters: characters,
                        charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)
                else { continue }
                if type == .keyDown, flags.contains(.command), window.performKeyEquivalent(with: event) { continue }
                window.sendEvent(event)
            }
        }

        private func type(_ text: String, in window: NSWindow) {
            for character in text { press(String(character), in: window) }
        }

        /// K09 draws the palette's top 108 points below the top of a window 900 high.
        @Test(arguments: [WindowBar.standard, .native])
        func thePaletteSitsTwelvePercentDownFromTheWindowsTop(bar: WindowBar) async throws {
            let rig = makeRig(place: .allItems)
            let window = makeWindow(rig, bar: bar)
            defer { window.close() }
            try await settle(window)
            rig.model.openPalette(.items)
            try await settle(window) { textField(paletteField, in: window.contentView) != nil }

            let field = try #require(textField(paletteField, in: window.contentView))
            let content = try #require(window.contentView)
            let frame = field.convert(field.bounds, to: content)
            let middle = content.isFlipped ? frame.midY : content.bounds.height - frame.midY
            let top = middle - PartSize.paletteField / 2
            #expect(abs(top - 108) <= 1, "\(top)")
        }

        @Test(arguments: [Place.home, .allItems])
        func typingStraightAfterOpeningReachesTheField(place: Place) async throws {
            let rig = makeRig(place: place)
            let window = makeWindow(rig)
            defer { window.close() }
            try await settle(window)
            rig.model.sync()
            try await settle(window)

            rig.model.openPalette(.items)
            type("book", in: window)

            #expect(fieldWithKeyboard(in: window) == paletteField)
            #expect(rig.model.paletteHost.palette.text == "book")
        }

        @Test func typingStraightAfterCommandJReachesActionsAndEscGivesItBack() async throws {
            let rig = makeRig(place: .home)
            let window = makeWindow(rig)
            defer { window.close() }
            try await settle(window)
            rig.model.openPalette(.items)
            type("book", in: window)
            try await settle(window) { rig.model.paletteHost.actionsItem?.id == "b" }

            press("j", .command, code: 38, in: window)
            type("co", in: window)

            #expect(rig.model.paletteHost.palette.actionsShown)
            #expect(fieldWithKeyboard(in: window) == actionsField)
            #expect(rig.model.paletteHost.palette.actionsText == "co")
            #expect(rig.model.paletteHost.palette.text == "book")

            press("\u{1B}", code: 53, in: window)
            type("s", in: window)

            #expect(!rig.model.paletteHost.palette.actionsShown)
            #expect(fieldWithKeyboard(in: window) == paletteField)
            #expect(rig.model.paletteHost.palette.text == "books", "\(rig.model.paletteHost.palette.text)")
        }

        /// The Tab key moves to the next view that can take the keyboard, so hidden Actions must not be one.
        @Test func hiddenActionsCannotTakeTheKeyboard() async throws {
            let rig = makeRig(place: .home)
            let window = makeWindow(rig)
            defer { window.close() }
            try await settle(window)
            rig.model.openPalette(.items)
            type("book", in: window)
            try await settle(window) {
                rig.model.paletteHost.actionsItem?.id == "b" && textField(actionsField, in: window.contentView) != nil
            }

            let field = try #require(textField(actionsField, in: window.contentView))
            #expect(!field.acceptsFirstResponder)
            #expect(!field.canBecomeKeyView)

            press("j", .command, code: 38, in: window)
            pass(window)
            #expect(field.acceptsFirstResponder)
        }

        private func textField(_ placeholder: String, in view: NSView?) -> NSTextField? {
            guard let view else { return nil }
            if let field = view as? NSTextField, field.placeholderAttributedString?.string == placeholder {
                return field
            }
            return view.subviews.lazy.compactMap { textField(placeholder, in: $0) }.first
        }
    }
}

/// A window that counts as key without being shown, as the window a person types in is.
private final class KeyWindow: NSWindow {
    override var isKeyWindow: Bool { true }
    override var canBecomeKey: Bool { true }
}
