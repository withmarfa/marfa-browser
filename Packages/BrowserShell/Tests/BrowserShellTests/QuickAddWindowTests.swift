import AppKit
import BrowserCore
import BrowserDesign
import SwiftUI
import Testing

@testable import BrowserShell

extension RealWindowTests {
    /// Quick Add in a real window that is made but never shown: where the keyboard goes as it opens, and what a key typed
    /// with Option or through a dead key writes.
    ///
    /// Keys are sent to the window as AppKit sends them, each after one display pass, which is what AppKit runs before it
    /// takes the next event. So a key that a test sends straight after a change is a key pressed straight after it.
    @MainActor @Suite(.serialized) struct QuickAddWindowTests {
        private func makeRig(place: Place = .home) async -> Rig {
            let rig = Rig(world: [.make("a", title: "Lisbon in May")], place: place)
            rig.backend.typeList = [
                TypeEntry(id: "core.note", label: "Note", plural: "Notes"),
                TypeEntry(id: "core.task", label: "Task", plural: "Tasks"),
            ]
            rig.backend.tagList = [TagUse(name: "home", count: 3)]
            rig.backend.searchHits["Lis"] = [FoundItem(row: .make("a", title: "Lisbon in May"), excerpt: nil)]
            await rig.marfa.catalog.read()
            return rig
        }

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

        /// Opens a window with Quick Add showing, its form read, and the title holding the keyboard.
        private func openQuickAdd(_ rig: Rig) async throws -> (NSWindow, QuickAddModel) {
            let window = makeWindow(rig)
            try await settle(window)
            rig.model.showQuickAdd()
            try await settle(window)
            let quick = try #require(rig.model.quickAddHost.quickAdd)
            try await reach { quick.form != nil }
            try await settle(window) { placeholder(of: fieldWithKeyboard(in: window)) == titlePlaceholder }
            return (window, quick)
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

        /// The text field that has the keyboard, or `nil` when no text field has it.
        private func fieldWithKeyboard(in window: NSWindow) -> NSTextField? {
            let responder = window.firstResponder
            return (responder as? NSTextField) ?? ((responder as? NSTextView)?.delegate as? NSTextField)
        }

        private var titlePlaceholder: String { Words.quickAddPlaceholder("Note") }

        private func allFields(_ view: NSView) -> [NSTextField] {
            if let field = view as? NSTextField { return [field] }
            return view.subviews.flatMap(allFields)
        }

        private func placeholder(of field: NSTextField?) -> String? {
            field.map { $0.placeholderAttributedString?.string ?? $0.placeholderString ?? "" }
        }

        /// Sends one key as the keyboard does: `characters` is what the layout made of it, and `plain` what the key makes
        /// without its modifiers.
        private func press(
            _ characters: String, plain: String? = nil, _ flags: NSEvent.ModifierFlags = [], code: UInt16 = 0,
            in window: NSWindow
        ) {
            pass(window)
            for type in [NSEvent.EventType.keyDown, .keyUp] {
                guard
                    let event = NSEvent.keyEvent(
                        with: type, location: .zero, modifierFlags: flags,
                        timestamp: ProcessInfo.processInfo.systemUptime,
                        windowNumber: window.windowNumber, context: nil, characters: characters,
                        charactersIgnoringModifiers: plain ?? characters, isARepeat: false, keyCode: code)
                else { continue }
                if type == .keyDown, flags.contains(.command), window.performKeyEquivalent(with: event) { continue }
                window.sendEvent(event)
            }
        }

        private func type(_ text: String, in window: NSWindow) {
            for character in text { press(String(character), in: window) }
        }

        private func returnKey(in window: NSWindow) {
            press("\r", code: 36, in: window)
        }

        // MARK: Where it sits

        /// Quick Add's top is 12% down the window from the window's own top, in either bar, as the palette's is.
        @Test(arguments: [WindowBar.standard, .native])
        func quickAddSitsTwelvePercentDownFromTheWindowsTop(bar: WindowBar) async throws {
            let rig = await makeRig()
            let window = makeWindow(rig, bar: bar)
            defer { window.close() }
            try await settle(window)
            rig.model.showQuickAdd()
            let content = try #require(window.contentView)
            try await settle(window) { allFields(content).contains { placeholder(of: $0) == titlePlaceholder } }

            let field = try #require(allFields(content).first { placeholder(of: $0) == titlePlaceholder })
            let frame = field.convert(field.bounds, to: content)
            let middle = content.isFlipped ? frame.midY : content.bounds.height - frame.midY
            // The title's line is centred in a control's height, 16 below the card's top.
            let top = middle - PartSize.control / 2 - Spacing.step16
            #expect(abs(top - 108) <= 1, "\(top)")
        }

        // MARK: The keyboard as it opens

        @Test(arguments: [Place.home, .allItems])
        func typingStraightAfterOpeningReachesTheTitle(place: Place) async throws {
            let rig = await makeRig(place: place)
            let window = makeWindow(rig)
            defer { window.close() }
            try await settle(window)
            rig.model.sync()
            try await settle(window)

            rig.model.showQuickAdd()
            type("Tiles", in: window)

            #expect(placeholder(of: fieldWithKeyboard(in: window)) == titlePlaceholder)
            #expect(rig.model.quickAddHost.quickAdd?.title == "Tiles")
        }

        /// The title shows one caret, where typing goes: after the words typed.
        @Test func theCaretFollowsWhatIsTyped() async throws {
            let rig = await makeRig()
            let (window, quick) = try await openQuickAdd(rig)
            defer { window.close() }

            type("Tiles", in: window)
            pass(window)

            let editor = try #require(fieldWithKeyboard(in: window)?.currentEditor())
            #expect(quick.title == "Tiles")
            #expect(editor.string == "Tiles")
            #expect(editor.selectedRange == NSRange(location: 5, length: 0))
        }

        // MARK: Characters typed with Option

        /// On a British layout ⌥3 types #.
        @Test func optionThreeTypingAHashStartsATag() async throws {
            let rig = await makeRig()
            let (window, quick) = try await openQuickAdd(rig)
            defer { window.close() }

            type("Tiles ", in: window)
            press("#", plain: "3", .option, code: 20, in: window)
            try await settle(window) { quick.token?.prefix == .tag }

            #expect(quick.title == "Tiles ")

            type("home", in: window)
            try await settle(window) { !quick.matches.isEmpty }
            returnKey(in: window)
            try await settle(window) { quick.draft.tags == ["home"] }

            #expect(quick.title == "Tiles")
        }

        /// On a German layout ⌥L types @.
        @Test func optionLTypingAnAtStartsTheParent() async throws {
            let rig = await makeRig()
            let (window, quick) = try await openQuickAdd(rig)
            defer { window.close() }

            type("Tiles ", in: window)
            press("@", plain: "l", .option, code: 37, in: window)
            try await settle(window) { quick.token?.prefix == .link }

            #expect(quick.title == "Tiles ")
        }

        /// ⌥- types an en dash, which the title holds byte for byte.
        @Test func anEnDashTypedWithOptionStaysAnEnDash() async throws {
            let rig = await makeRig()
            let (window, quick) = try await openQuickAdd(rig)
            defer { window.close() }

            type("May ", in: window)
            press("\u{2013}", plain: "-", .option, code: 27, in: window)
            type(" June", in: window)
            try await settle(window)

            #expect(Array(quick.title.utf8) == Array("May \u{2013} June".utf8))
        }

        /// The title wraps, but a Return Quick Add does not answer, such as ⌥↩, never puts a line break in it.
        @Test func optionReturnPutsNoLineBreakInTheTitle() async throws {
            let rig = await makeRig()
            let (window, quick) = try await openQuickAdd(rig)
            defer { window.close() }

            type("One", in: window)
            press("\r", .option, code: 36, in: window)
            press("\r", .control, code: 36, in: window)
            type(" two", in: window)
            try await settle(window)

            #expect(quick.title == "One two")
        }

        /// ⌥E is a dead key: it types nothing itself, and the Mac's text input composes é from it and the next key.
        ///
        /// A window that is never shown gets no composing from the Mac, even in a plain text field, so the test sends the
        /// dead key as the keyboard does and then plays the input method: the accent as marked text, then é in its place.
        @Test func aDeadKeyComposesInTheTitle() async throws {
            let rig = await makeRig()
            let (window, quick) = try await openQuickAdd(rig)
            defer { window.close() }

            type("caf", in: window)
            press("", plain: "e", .option, code: 14, in: window)
            pass(window)
            #expect(quick.title == "caf")

            try compose("\u{B4}", into: "\u{E9}", in: window)
            try await settle(window) { quick.title.utf8.elementsEqual("caf\u{E9}".utf8) }

            #expect(Array(quick.title.utf8) == Array("caf\u{E9}".utf8), "\(quick.title)")
            #expect(placeholder(of: fieldWithKeyboard(in: window)) == titlePlaceholder)
        }

        /// A character composed after the chips goes into the title whole, as typing there does.
        @Test func aComposedCharacterAfterTheChipsReachesTheTitleWhole() async throws {
            let rig = await makeRig()
            let (window, quick) = try await openQuickAdd(rig)
            defer { window.close() }

            type("Caf #", in: window)
            try await settle(window) { !quick.matches.isEmpty }
            returnKey(in: window)
            try await settle(window) { quick.draft.tags == ["home"] }
            #expect(quick.cursor == .end)

            try compose("\u{B4}", into: "\u{E9}", in: window)
            try await settle(window) { quick.title.utf8.elementsEqual("Caf\u{E9}".utf8) }

            #expect(Array(quick.title.utf8) == Array("Caf\u{E9}".utf8), "\(quick.title)")
            #expect(quick.draft.tags == ["home"])
        }

        /// A chosen chip shows no caret, and the keys act on it: Delete removes it, and a letter goes to the title.
        @Test func aChosenChipShowsNoCaretAndTakesTheKeys() async throws {
            let rig = await makeRig()
            let (window, quick) = try await openQuickAdd(rig)
            defer { window.close() }

            type("Tiles #", in: window)
            try await settle(window) { !quick.matches.isEmpty }
            returnKey(in: window)
            try await settle(window) { quick.draft.tags == ["home"] && window.firstResponder is NSTextView }
            let editor = try #require(window.firstResponder as? NSTextView)
            #expect(editor.insertionPointColor.alphaComponent > 0)

            press("\u{F702}", [.numericPad, .function], code: 123, in: window)
            pass(window)
            #expect(quick.cursor == .chip(0))
            #expect(editor.insertionPointColor.alphaComponent == 0)

            press("\u{7F}", code: 51, in: window)
            pass(window)
            #expect(quick.chips.isEmpty)
            #expect(quick.cursor == .title)
            #expect(placeholder(of: fieldWithKeyboard(in: window)) == titlePlaceholder)
            #expect(editor.insertionPointColor.alphaComponent > 0)

            type("s", in: window)
            #expect(quick.title == "Tiless", "\(quick.title)")
        }

        /// The window's text fields share one editor, so closing Quick Add on a chosen chip gives the caret back.
        @Test func closingOnAChosenChipGivesTheCaretBack() async throws {
            let rig = await makeRig()
            let (window, quick) = try await openQuickAdd(rig)
            defer { window.close() }

            type("Tiles #", in: window)
            try await settle(window) { !quick.matches.isEmpty }
            returnKey(in: window)
            try await settle(window) { quick.draft.tags == ["home"] && window.firstResponder is NSTextView }
            let editor = try #require(window.firstResponder as? NSTextView)
            press("\u{F702}", [.numericPad, .function], code: 123, in: window)
            pass(window)
            #expect(quick.cursor == .chip(0))
            #expect(editor.insertionPointColor.alphaComponent == 0)

            quick.cancel()
            try await settle(window) {
                rig.model.quickAddHost.quickAdd == nil && editor.insertionPointColor.alphaComponent > 0
            }
        }

        /// What an input method does in the field that has the keyboard: marks `marked`, then puts `text` in its place.
        private func compose(_ marked: String, into text: String, in window: NSWindow) throws {
            let client = try #require(window.firstResponder as? (NSTextView & NSTextInputClient))
            let none = NSRange(location: NSNotFound, length: 0)
            client.setMarkedText(
                marked, selectedRange: NSRange(location: (marked as NSString).length, length: 0),
                replacementRange: none)
            pass(window)
            client.insertText(text, replacementRange: none)
        }

        // MARK: Which keys Quick Add takes

        @Test func onlyTheFormsQuickAddAnswersAreItsKeys() {
            #expect(QuickAddKey(.upArrow, modifiers: []) == .up)
            #expect(QuickAddKey(.downArrow, modifiers: .numericPad) == .down)
            #expect(QuickAddKey(.upArrow, modifiers: .option) == nil)
            #expect(QuickAddKey(.downArrow, modifiers: .command) == nil)
            #expect(QuickAddKey(.upArrow, modifiers: .shift) == nil)
            #expect(QuickAddKey(.leftArrow, modifiers: .shift) == nil)
            #expect(QuickAddKey(.delete, modifiers: .option) == nil)
            #expect(QuickAddKey(KeyEquivalent("\u{7F}"), modifiers: []) == .delete)
            #expect(QuickAddKey(KeyEquivalent("\u{7F}"), modifiers: .option) == nil)
            #expect(QuickAddKey(.return, modifiers: []) == .returnKey)
            #expect(QuickAddKey(.return, modifiers: .shift) == .shiftReturn)
            #expect(QuickAddKey(.return, modifiers: .command) == .commandReturn)
            #expect(QuickAddKey(.return, modifiers: [.command, .shift]) == nil)
            #expect(QuickAddKey(.return, modifiers: .option) == nil)
            #expect(QuickAddKey(.escape, modifiers: .command) == nil)
            #expect(QuickAddKey(.tab, modifiers: .option) == .optionTab)
            #expect(QuickAddKey(.tab, modifiers: .control) == nil)
            #expect(QuickAddKey(.return, modifiers: .capsLock) == .returnKey)
        }
    }
}

/// A window that counts as key without being shown, as the window a person types in is.
private final class KeyWindow: NSWindow {
    override var isKeyWindow: Bool { true }
    override var canBecomeKey: Bool { true }
}
