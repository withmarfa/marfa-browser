import AppKit
import Testing

@testable import BrowserShell

@MainActor
struct ListFocusTests {
    private func window() -> NSWindow {
        NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 100, height: 100), styleMask: [.titled], backing: .buffered,
            defer: true)
    }

    @Test func aListTakesFocusWhenNothingHoldsIt() {
        let window = window()
        window.contentView = NSView()
        #expect(ListFocus.mayTake(from: nil, in: window))
        #expect(ListFocus.mayTake(from: window, in: window))
        #expect(ListFocus.mayTake(from: window.contentView, in: window))
        #expect(ListFocus.mayTake(from: nil, in: nil))
    }

    @Test func aListKeepsHandsOffATextFieldOrTheEditorThatHoldsFocus() {
        let window = window()
        let content = NSView()
        let field = NSTextField()
        content.addSubview(field)
        window.contentView = content
        #expect(!ListFocus.mayTake(from: field, in: window))
        #expect(!ListFocus.mayTake(from: NSTextView(), in: window))
        #expect(!ListFocus.mayTake(from: NSView(), in: window))
        #expect(!ListFocus.mayTake(from: field, in: nil))
    }
}
