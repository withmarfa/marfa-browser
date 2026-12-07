import AppKit
import BrowserCore
import BrowserDesign
import SwiftUI

extension CommandShortcut {
    /// The shortcut a key press makes, or `nil` when it is not one a command may have.
    init?(event: NSEvent) {
        guard event.type == .keyDown else { return nil }
        let typed = event.characters(byApplyingModifiers: []) ?? event.charactersIgnoringModifiers ?? ""
        guard typed.count == 1, let key = typed.first else { return nil }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        var modifiers: CommandModifiers = []
        if flags.contains(.command) { modifiers.insert(.command) }
        if flags.contains(.shift) { modifiers.insert(.shift) }
        if flags.contains(.option) { modifiers.insert(.option) }
        if flags.contains(.control) { modifiers.insert(.control) }
        guard let shortcut = ShortcutRules.shortcut(key: key, modifiers: modifiers) else { return nil }
        self = shortcut
    }
}

extension NSEvent {
    /// A press of Escape.
    fileprivate var isEscape: Bool { type == .keyDown && keyCode == 53 }

    /// A press of Delete with no modifier.
    fileprivate var isBareDelete: Bool {
        type == .keyDown && (keyCode == 51 || keyCode == 117)
            && modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty
    }
}

/// Takes the next key presses of the window ahead of its menus, which would otherwise answer a key such as Command-N
/// before a field could read it.
@MainActor
private final class KeyMonitor {
    private var token: Any?

    /// Calls `handler` for each key and mouse press until ``stop()``.
    ///
    /// It answers whether it took the event, which then goes no further.
    func start(_ handler: @escaping (NSEvent) -> Bool) {
        stop()
        token = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown]) { event in
            MainActor.assumeIsolated { handler(event) } ? nil : event
        }
    }

    func stop() {
        if let token { NSEvent.removeMonitor(token) }
        token = nil
    }
}

/// What a field that is recording does with each event it sees.
@MainActor
enum RecordingKeys {
    /// Acts on `event` and answers whether it was taken, so that it goes no further.
    static func respond(
        to event: NSEvent, stop: () -> Void, clear: () -> Void, record: (CommandShortcut) -> Void
    ) -> Bool {
        if event.type == .leftMouseDown {
            // Stopping and then passing the click on would let it reach the field's own button, which starts again.
            stop()
            return true
        }
        if event.isEscape {
            stop()
        } else if event.isBareDelete {
            clear()
        } else if let shortcut = CommandShortcut(event: event) {
            record(shortcut)
        }
        return true
    }
}

/// A field that records a shortcut: the keys in the middle, a button to clear them at its end.
///
/// The system has no shortcut recorder, so this takes key presses itself while it is recording. Escape stops, Delete
/// clears, and a click anywhere stops it and goes no further.
struct ShortcutField: View {
    let title: String
    let keys: String?
    let isRecording: Bool
    let start: () -> Void
    let stop: () -> Void
    let record: (CommandShortcut) -> Void
    let clear: () -> Void
    @State private var monitor = KeyMonitor()

    private var showsClear: Bool { keys != nil && !isRecording }

    var body: some View {
        Button(action: start) {
            Group {
                if isRecording {
                    Text(Words.typeShortcut).foregroundStyle(.secondary)
                } else if let keys {
                    Text(keys)
                } else {
                    Text(Words.recordShortcut).foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, showsClear ? 18 : 0)
        }
        .buttonStyle(.bordered)
        .tint(isRecording ? Color.accentColor : nil)
        .frame(width: ControlWidth.choice)
        .overlay(alignment: .trailing) {
            if showsClear {
                Button(action: clear) {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Words.clearShortcut)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
        .accessibilityValue(keys ?? "")
        .onChange(of: isRecording, initial: true) { _, recording in
            if recording {
                monitor.start { event in
                    RecordingKeys.respond(to: event, stop: stop, clear: clear, record: record)
                }
            } else {
                monitor.stop()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
            if isRecording { stop() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in
            if isRecording { stop() }
        }
        .onDisappear {
            monitor.stop()
            if isRecording { stop() }
        }
    }
}
