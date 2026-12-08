import AppKit
import BrowserCore
import BrowserDesign
import SwiftUI
import Testing

@testable import BrowserShell

extension RealWindowTests {
    /// A new item's page in a real window that is made but never shown: where the keyboard goes as it opens and as ⌘↩
    /// asks for what is missing, Esc, and the text held byte for byte by its field.
    ///
    /// Keys are sent to the window as AppKit sends them, each after one display pass, which is what AppKit runs before it
    /// takes the next event. So a key that a test sends straight after a change is a key pressed straight after it.
    @MainActor @Suite(.serialized) struct NewItemWindowTests {
        private let titleField = "Title"
        private let required = String(localized: DesignWords.required.text)

        private func makeRig() async -> Rig {
            let rig = Rig(world: [.make("a", title: "Lisbon in May")], place: .allItems)
            rig.backend.typeList = NewItemTests.types
            rig.backend.forms = ["app.plant": NewItemTests.plantForm]
            await rig.model.loadCatalog()
            return rig
        }

        private func makeWindow(_ rig: Rig) -> NSWindow {
            let window = KeyWindow(
                contentRect: NSRect(x: 0, y: 0, width: 1440, height: 900),
                styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(
                rootView: ShellWindow(model: rig.model, homeAttention: { AnyView(EmptyView()) }))
            NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: window)
            return window
        }

        private func settle(_ window: NSWindow) async throws {
            for _ in 0..<5 {
                pass(window)
                try await Task.sleep(for: .milliseconds(20))
            }
            pass(window)
        }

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

        /// The text view of the page's text, which holds the keyboard when the text has it.
        private func textArea(in view: NSView?) -> NSTextView? {
            guard let view else { return nil }
            if let area = view as? PlainTextArea.Host { return area.documentView as? NSTextView }
            return view.subviews.lazy.compactMap { textArea(in: $0) }.first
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
                // NSApplication offers every key down to the key window as a key equivalent first, as with Esc for Cancel.
                if type == .keyDown, window.performKeyEquivalent(with: event) { continue }
                window.sendEvent(event)
            }
        }

        private func type(_ text: String, in window: NSWindow) {
            for character in text { press(String(character), in: window) }
        }

        @Test func typingStraightAfterNewItemReachesTheTitle() async throws {
            let rig = await makeRig()
            let window = makeWindow(rig)
            defer { window.close() }
            try await settle(window)

            rig.model.newItem(type: "core.note")
            type("Fern", in: window)

            #expect(fieldWithKeyboard(in: window) == titleField)
            #expect(rig.model.newItem?.title == "Fern")
        }

        @Test func commandReturnWithAFieldMissingMovesTheKeyboardToIt() async throws {
            let rig = await makeRig()
            let window = makeWindow(rig)
            defer { window.close() }
            try await settle(window)
            rig.model.newItem(type: "app.plant")
            type("Monstera", in: window)
            let page = try #require(rig.model.newItem)
            try await reach { page.form != nil }
            try await settle(window)

            press("\r", .command, code: 36, in: window)
            type("Mon", in: window)

            #expect(fieldWithKeyboard(in: window) == required)
            #expect(page.properties["species"] == .text("Mon"))
            #expect(page.title == "Monstera")
            #expect(rig.backend.made.isEmpty)

            press("\r", .command, code: 36, in: window)
            try await reach { rig.backend.made.count == 1 }
            #expect(rig.backend.made.first?.properties["species"] == .text("Mon"))
        }

        @Test func escapeWithNothingTypedClosesAndWithWordsAsks() async throws {
            let rig = await makeRig()
            let window = makeWindow(rig)
            defer { window.close() }
            try await settle(window)
            rig.model.newItem(type: "core.note")
            try await settle(window)

            press("\u{1B}", code: 53, in: window)
            #expect(rig.model.newItem == nil)

            rig.model.newItem(type: "core.note")
            type("Fern", in: window)
            press("\u{1B}", code: 53, in: window)
            #expect(rig.model.newItem?.title == "Fern")
            #expect(rig.model.newItemLeave != nil)
            rig.model.keepEditingNewItem()
        }

        @Test func returnInTheTitleGoesToTheTextWhichHoldsItsBytes() async throws {
            let rig = await makeRig()
            let window = makeWindow(rig)
            defer { window.close() }
            try await settle(window)
            rig.model.newItem(type: "core.note")
            let page = try #require(rig.model.newItem)
            page.text = NewItemTests.untidyText
            type("Fern", in: window)
            try await reach { page.form != nil }
            try await settle(window)
            let area = try #require(textArea(in: window.contentView))
            #expect(area.string.utf8.elementsEqual(NewItemTests.untidyText.utf8))

            press("\r", code: 36, in: window)
            type("!", in: window)

            #expect(window.firstResponder === area)
            #expect(page.title == "Fern")
            #expect(page.text.utf8.elementsEqual((NewItemTests.untidyText + "!").utf8))
        }
    }
}

/// A window that counts as key without being shown, as the window a person types in is.
private final class KeyWindow: NSWindow {
    override var isKeyWindow: Bool { true }
    override var canBecomeKey: Bool { true }
}
