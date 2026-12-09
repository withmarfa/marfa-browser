import AppKit
import SwiftUI
import Testing

@testable import BrowserDesign

/// Quick Add's keys in a real window that is made but never shown.
@MainActor @Suite(.serialized) struct QuickAddKeyRouteTests {
    @MainActor final class Log {
        var keys: [QuickAddKey] = []
    }

    private struct Host: View {
        let log: Log
        @State private var title = "Tiles"
        @State private var selection: TextSelection?
        @State private var end = ""
        @FocusState private var focus: QuickAddFocus?

        var body: some View {
            let note = QuickAddIcon("lucide:sticky-note", family: .gold)
            QuickAdd(
                typeIcon: note, typeLabel: Text(verbatim: "Note"), typeMenu: { Button("Note") {} },
                tierMenu: { Button("Library") {} },
                words: .init(
                    placeholder: Text(verbatim: "New Note"), inWord: Text(verbatim: "In"),
                    tier: Text(verbatim: "Library"), tierSymbol: .library,
                    tierHelp: Text(verbatim: "Library or Feed"), addText: Text(verbatim: "Add Text"),
                    add: Text(verbatim: "Add"), addAndOpen: Text(verbatim: "Add and Open")),
                title: $title, titleSelection: $selection, chips: [], chosenChip: nil, token: nil, endText: $end,
                focus: $focus, keyboard: .title, rows: [], matches: [], chosenMatch: 0, failure: nil, canAdd: true,
                addHelp: nil, isBusy: false, onChooseChip: { _ in }, onChooseMatch: { _ in },
                onKey: { key, _ in
                    log.keys.append(key)
                    return true
                }
            )
        }
    }

    private func makeWindow(log: Log) -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 900, height: 500), styleMask: [.titled], backing: .buffered,
            defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: Host(log: log))
        return window
    }

    private func settle(_ window: NSWindow) async throws {
        for _ in 0..<10 {
            window.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(30))
        }
    }

    /// The character AppKit gives Shift-Tab.
    private static let backTab = "\u{19}"

    /// Sends a key to the window as the keyboard does.
    private func send(_ characters: String, modifiers: NSEvent.ModifierFlags, to window: NSWindow) {
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            guard
                let event = NSEvent.keyEvent(
                    with: type, location: .zero, modifierFlags: modifiers,
                    timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: window.windowNumber, context: nil, characters: characters,
                    charactersIgnoringModifiers: characters, isARepeat: false, keyCode: 48)
            else { continue }
            window.sendEvent(event)
        }
    }

    @Test func tabAndShiftTabInTheWindowReachQuickAddAsTheirOwnKeys() async throws {
        let log = Log()
        let window = makeWindow(log: log)
        window.makeKey()
        defer { window.close() }
        try await settle(window)
        send("\t", modifiers: [], to: window)
        send(Self.backTab, modifiers: [.shift], to: window)
        try await settle(window)
        #expect(log.keys == [.tab, .shiftTab])
    }

    @Test func shiftTabIsTheBackTabCharacterWithShiftAndOptionTabStaysApart() {
        let backTab = KeyEquivalent(Character(Self.backTab))
        #expect(QuickAddKey(backTab, modifiers: .shift) == .shiftTab)
        #expect(QuickAddKey(.tab, modifiers: .shift) == .shiftTab)
        #expect(QuickAddKey(.tab, modifiers: .option) == .optionTab)
        #expect(QuickAddKey(backTab, modifiers: []) == nil)
        #expect(QuickAddKey(backTab, modifiers: [.shift, .command]) == nil)
    }
}
