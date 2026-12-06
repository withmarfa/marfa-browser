import AppKit
import BrowserCore
import Foundation
import Testing

@testable import ItemEditor

/// A window that holds an editor saves its text before it closes.
///
/// The windows here are never shown.
@MainActor
struct EditorWindowGuardTests {
    final class Delegate: NSObject, NSWindowDelegate {
        var allowsClose = true
        var resized = 0
        var asked = 0
        func windowShouldClose(_ sender: NSWindow) -> Bool {
            asked += 1
            return allowsClose
        }
        func windowDidResize(_ notification: Notification) { resized += 1 }
    }

    /// A window that records how it is closed, and can say it has a sheet attached, without being shown.
    final class Recording: NSWindow {
        var closings: [String] = []
        var attached: NSWindow?
        override var attachedSheet: NSWindow? { attached }
        override func performClose(_ sender: Any?) { closings.append("performClose") }
        override func close() { closings.append("close") }
    }

    final class Closes {
        /// What the window's delegate answered each time the guard closed the window.
        var closed: [Bool] = []
        var told: [FlushReport] = []
    }

    private static func window() -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 200, height: 100), styleMask: [.titled, .closable],
            backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        return window
    }

    private static func guarding(
        _ window: NSWindow, _ unsaved: UnsavedText, _ closes: Closes
    ) -> EditorWindowGuard {
        EditorWindowGuard(
            window: window, unsavedText: unsaved,
            close: { window in closes.closed.append(window.delegate?.windowShouldClose?(window) ?? false) },
            tell: { _, report in closes.told.append(report) })
    }

    @Test func aWindowSavesItsEditorsTextBeforeItCloses() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item())
        let unsaved = UnsavedText()
        let editor = session(document, unsavedText: unsaved, rescue: scratch.rescue)
        await editor.start()
        let window = Self.window()
        let closes = Closes()
        let guarding = Self.guarding(window, unsaved, closes)
        guarding.add(editor)
        editor.bodyEdited("Typed just before closing")

        #expect(!guarding.windowShouldClose(window), "The window waits for the text to save.")
        await guarding.settle()

        #expect(document.current?.body == "Typed just before closing")
        #expect(closes.closed == [true], "Once the text is saved, the guard closes the window and lets it go.")
        #expect(closes.told.isEmpty)
    }

    @Test func aWindowWhoseTextCannotBeKeptStaysOpenAndSaysWhy() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item())
        document.answer = .refused("Your Marfa won’t take this change.")
        let unsaved = UnsavedText()
        let editor = session(document, unsavedText: unsaved, rescue: scratch.blocked)
        await editor.start()
        let window = Self.window()
        let closes = Closes()
        let guarding = Self.guarding(window, unsaved, closes)
        guarding.add(editor)
        editor.bodyEdited("Text the Marfa refuses")

        #expect(!guarding.windowShouldClose(window))
        await guarding.settle()

        #expect(closes.closed.isEmpty)
        #expect(closes.told.first?.failures.map(\.name) == ["Text"])
    }

    @Test func aWindowFlushesOnlyItsOwnEditors() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let unsaved = UnsavedText()
        let mine = session(FakeDocument(item()), unsavedText: unsaved, rescue: scratch.rescue)
        let otherDocument = FakeDocument(item())
        otherDocument.answer = .refused("Your Marfa won’t take this change.")
        let other = session(otherDocument, unsavedText: unsaved, rescue: scratch.blocked)
        await mine.start()
        await other.start()
        other.bodyEdited("In another window")
        let window = Self.window()
        let closes = Closes()
        let guarding = Self.guarding(window, unsaved, closes)
        guarding.add(mine)

        #expect(!guarding.windowShouldClose(window), "The page may hold text it has not reported, so it is asked.")
        await guarding.settle()

        #expect(closes.closed == [true])
        #expect(closes.told.isEmpty, "Text another window cannot keep does not hold this one open.")
        #expect(otherDocument.saves.isEmpty)
    }

    @Test func aWindowWithNoEditorClosesAsItsOwnDelegateSays() {
        let window = Self.window()
        let delegate = Delegate()
        window.delegate = delegate
        let unsaved = UnsavedText()
        let closes = Closes()
        let guarding = Self.guarding(window, unsaved, closes)

        delegate.allowsClose = false
        #expect(!guarding.windowShouldClose(window))
        delegate.allowsClose = true
        #expect(guarding.windowShouldClose(window))
    }

    @Test func theWindowsOwnDelegateIsAskedOnceWhetherTheWindowMayCloseAfterTheTextIsKept() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let unsaved = UnsavedText()
        let editor = session(FakeDocument(item()), unsavedText: unsaved, rescue: scratch.rescue)
        await editor.start()
        let window = Self.window()
        let delegate = Delegate()
        window.delegate = delegate
        let closes = Closes()
        let guarding = Self.guarding(window, unsaved, closes)
        guarding.add(editor)

        #expect(!guarding.windowShouldClose(window))
        await guarding.settle()

        #expect(closes.closed == [true])
        #expect(delegate.asked == 1, "SwiftUI’s own delegate decides once, when the window is about to close.")
    }

    @Test func aDelegateSetAfterTheGuardStandsBehindIt() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let unsaved = UnsavedText()
        let editor = session(FakeDocument(item()), unsavedText: unsaved, rescue: scratch.rescue)
        await editor.start()
        let window = Self.window()
        let closes = Closes()
        let guarding = Self.guarding(window, unsaved, closes)
        guarding.add(editor)

        let later = Delegate()
        later.allowsClose = false
        window.delegate = later

        #expect(window.delegate === guarding, "The guard stays in front of a delegate SwiftUI sets again.")
        #expect(!guarding.windowShouldClose(window))
        await guarding.settle()
        #expect(closes.closed == [false], "The delegate set later still decides.")
        #expect(later.asked == 1)
    }

    @Test func aWindowWithASheetAttachedIsNotClosedAndItsTextIsNotFlushed() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item())
        let unsaved = UnsavedText()
        let editor = session(document, unsavedText: unsaved, rescue: scratch.rescue)
        await editor.start()
        editor.bodyEdited("Typed")
        let window = Recording(
            contentRect: NSRect(x: 0, y: 0, width: 200, height: 100), styleMask: [.titled, .closable],
            backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.attached = NSWindow()
        let guarding = EditorWindowGuard(window: window, unsavedText: unsaved)
        guarding.add(editor)

        #expect(!guarding.windowShouldClose(window), "A window does not close under a sheet.")
        await guarding.settle()
        #expect(window.closings.isEmpty)
        #expect(document.saves.isEmpty, "The text saves on its pause, as before.")
    }

    @Test func aWindowWithNoCloseButtonClosesOnceItsTextIsKept() async throws {
        let scratch = Scratch()
        defer { scratch.remove() }
        let document = FakeDocument(item())
        let unsaved = UnsavedText()
        let editor = session(document, unsavedText: unsaved, rescue: scratch.rescue)
        await editor.start()
        editor.bodyEdited("Typed")
        let window = Recording(
            contentRect: NSRect(x: 0, y: 0, width: 200, height: 100), styleMask: [.titled], backing: .buffered,
            defer: true)
        window.isReleasedWhenClosed = false
        let guarding = EditorWindowGuard(window: window, unsavedText: unsaved)
        guarding.add(editor)

        #expect(!guarding.windowShouldClose(window))
        await guarding.settle()

        #expect(document.current?.body == "Typed")
        #expect(window.closings == ["close"], "With no close button to press, the guard closes the window itself.")
    }

    @Test func theGuardPassesEveryOtherCallOnAndStepsAsideWhenLetGo() {
        let window = Self.window()
        let delegate = Delegate()
        window.delegate = delegate
        let unsaved = UnsavedText()
        // AppKit hands the delegate back autoreleased, so the pool is drained before the guard can be gone.
        autoreleasepool {
            let guarding = EditorWindowGuard.guarding(window, unsavedText: unsaved)
            #expect(window.delegate === guarding)
            #expect(EditorWindowGuard.guarding(window, unsavedText: unsaved) === guarding, "A window has one guard.")
            #expect(guarding.responds(to: #selector(NSWindowDelegate.windowDidResize(_:))))
            NotificationCenter.default.post(name: NSWindow.didResizeNotification, object: window)
            (window.delegate as? NSObject)?.perform(
                #selector(NSWindowDelegate.windowDidResize(_:)),
                with: Notification(name: NSWindow.didResizeNotification, object: window))
            #expect(delegate.resized >= 1)
        }
        #expect(window.delegate === delegate, "The window’s own delegate is back once no editor holds the guard.")
    }
}
