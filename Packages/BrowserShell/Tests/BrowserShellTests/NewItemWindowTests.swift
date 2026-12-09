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
            await rig.marfa.catalog.read()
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

        /// Lets the window run for a moment, then waits until `reached` holds.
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
            #expect(rig.model.sheets.newItem?.title == "Fern")
        }

        @Test func commandReturnWithAFieldMissingMovesTheKeyboardToIt() async throws {
            let rig = await makeRig()
            let window = makeWindow(rig)
            defer { window.close() }
            try await settle(window)
            rig.model.newItem(type: "app.plant")
            type("Monstera", in: window)
            let page = try #require(rig.model.sheets.newItem)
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
            #expect(rig.model.sheets.newItem == nil)

            rig.model.newItem(type: "core.note")
            type("Fern", in: window)
            press("\u{1B}", code: 53, in: window)
            #expect(rig.model.sheets.newItem?.title == "Fern")
            #expect(rig.model.sheets.newItemLeave != nil)
            rig.model.sheets.keepEditingNewItem()
        }

        @Test func returnInTheTitleGoesToTheTextWhichHoldsItsBytes() async throws {
            let rig = await makeRig()
            let window = makeWindow(rig)
            defer { window.close() }
            try await settle(window)
            rig.model.newItem(type: "core.note")
            let page = try #require(rig.model.sheets.newItem)
            page.text = NewItemTests.untidyText
            type("Fern", in: window)
            try await reach { page.form != nil }
            try await settle(window) { textArea(in: window.contentView) != nil }
            let area = try #require(textArea(in: window.contentView))
            #expect(area.string.utf8.elementsEqual(NewItemTests.untidyText.utf8))

            press("\r", code: 36, in: window)
            type("!", in: window)

            #expect(window.firstResponder === area)
            #expect(page.title == "Fern")
            #expect(page.text.utf8.elementsEqual((NewItemTests.untidyText + "!").utf8))
        }

        @Test func keysPressedDuringAnAddOrTheRowWaitAreNotTakenByTheText() async throws {
            let rig = await makeRig()
            let window = makeWindow(rig)
            defer { window.close() }
            try await settle(window)
            rig.model.newItem(type: "core.note")
            let page = try #require(rig.model.sheets.newItem)
            type("Fern", in: window)
            try await reach { page.form != nil }
            try await settle(window) { textArea(in: window.contentView) != nil }
            press("\r", code: 36, in: window)
            type("Water", in: window)
            let area = try #require(textArea(in: window.contentView))
            #expect(page.text == "Water")

            let (gate, open) = AsyncStream.makeStream(of: Void.self)
            rig.backend.holdNextMake = gate
            press("\r", .command, code: 36, in: window)
            try await reach { page.isAdding }
            try await settle(window)
            type(" weekly", in: window)
            #expect(area.string == "Water", "The text takes no key while Add runs.")
            #expect(page.text == "Water")

            open.yield()
            open.finish()
            // The made item's row is not in the copy, so the page waits for it.
            try await reach { page.made != nil }
            try await settle(window)
            #expect(rig.model.sheets.newItem === page)
            type(" daily", in: window)
            #expect(area.string == "Water", "The text takes no key while the page waits for the item's row.")
            #expect(page.text == "Water")

            let made = try #require(rig.backend.made.first)
            #expect(made.title == "Fern")
            #expect(made.body == "Water")
        }

        @Test func afterAFailedAddTheTextTakesKeysAgain() async throws {
            let rig = await makeRig()
            let window = makeWindow(rig)
            defer { window.close() }
            try await settle(window)
            rig.model.newItem(type: "core.note")
            let page = try #require(rig.model.sheets.newItem)
            type("Fern", in: window)
            try await reach { page.form != nil }
            try await settle(window) { textArea(in: window.contentView) != nil }
            press("\r", code: 36, in: window)
            type("Water", in: window)

            rig.backend.makeError = FakeRefusal(reason: "The Marfa refused it.")
            press("\r", .command, code: 36, in: window)
            try await reach { page.failure != nil }
            try await settle(window)
            type(" weekly", in: window)

            let area = try #require(textArea(in: window.contentView))
            #expect(area.string == "Water weekly")
            #expect(page.text == "Water weekly")
        }

        @Test func keysPressedInTheTitleDuringAnAddOrTheRowWaitAreNotTaken() async throws {
            let rig = await makeRig()
            let window = makeWindow(rig)
            defer { window.close() }
            try await settle(window)
            rig.model.newItem(type: "core.note")
            let page = try #require(rig.model.sheets.newItem)
            type("Fern", in: window)
            try await reach { page.form != nil }
            try await settle(window)

            let (gate, open) = AsyncStream.makeStream(of: Void.self)
            rig.backend.holdNextMake = gate
            press("\r", .command, code: 36, in: window)
            try await reach { page.isAdding }
            try await settle(window)
            type("s", in: window)
            #expect(page.title == "Fern")
            #expect(fieldText(in: window) ?? "Fern" == "Fern", "The title takes no key while Add runs.")

            open.yield()
            open.finish()
            try await reach { page.made != nil }
            try await settle(window)
            #expect(rig.model.sheets.newItem === page)
            type("s", in: window)
            #expect(page.title == "Fern")
            #expect(fieldText(in: window) ?? "Fern" == "Fern", "The title takes no key while the page waits.")
            #expect(rig.backend.made.first?.title == "Fern")
        }

        @Test func aSmartPasteIntoTheTextAddsNoSpaces() async throws {
            let rig = await makeRig()
            let window = makeWindow(rig)
            defer { window.close() }
            try await settle(window)
            rig.model.newItem(type: "core.note")
            let page = try #require(rig.model.sheets.newItem)
            page.text = "Fern"
            try await reach { page.form != nil }
            try await settle(window) { textArea(in: window.contentView) != nil }
            let area = try #require(textArea(in: window.contentView))
            area.setSelectedRange(NSRange(location: 4, length: 0))

            let pasteboard = NSPasteboard(name: NSPasteboard.Name("PlainTextAreaSmartPaste-\(UUID().uuidString)"))
            defer { pasteboard.releaseGlobally() }
            let smartPaste = NSPasteboard.PasteboardType("NeXT smart paste pasteboard type")
            pasteboard.declareTypes([.string, smartPaste], owner: nil)
            pasteboard.setString("leaf", forType: .string)
            pasteboard.setData(Data(), forType: smartPaste)
            #expect(area.readSelection(from: pasteboard))

            #expect(area.string == "Fernleaf")
            #expect(page.text == "Fernleaf")
        }

        /// The text in the text field that has the keyboard, or `nil` when no text field has it.
        private func fieldText(in window: NSWindow) -> String? {
            let responder = window.firstResponder
            if let editor = responder as? NSTextView, editor.delegate is NSTextField { return editor.string }
            return (responder as? NSTextField)?.stringValue
        }
    }
}

/// A window that counts as key without being shown, as the window a person types in is.
private final class KeyWindow: NSWindow {
    override var isKeyWindow: Bool { true }
    override var canBecomeKey: Bool { true }
}
