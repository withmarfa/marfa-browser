import BrowserCore
import SwiftUI

extension CommandModifiers {
    /// The modifiers as SwiftUI names them.
    var eventModifiers: EventModifiers {
        var result: EventModifiers = []
        if contains(.command) { result.insert(.command) }
        if contains(.shift) { result.insert(.shift) }
        if contains(.option) { result.insert(.option) }
        if contains(.control) { result.insert(.control) }
        return result
    }
}

extension ShortcutStore {
    /// The key a menu item or button of `command` answers to now, or `nil` when the command has none.
    ///
    /// It is the person's choice where there is one, so a menu reads this and never the command's default.
    public func keyboardShortcut(for command: BrowserCommand) -> KeyboardShortcut? {
        guard let shortcut = self.shortcut(for: command) else { return nil }
        return KeyboardShortcut(KeyEquivalent(shortcut.key), modifiers: shortcut.modifiers.eventModifiers)
    }
}

extension View {
    /// Gives the view the shortcut `store` holds for `command`, which is none when the command has none.
    @ViewBuilder
    public func keyboardShortcut(_ command: BrowserCommand, in store: ShortcutStore) -> some View {
        if let shortcut = store.keyboardShortcut(for: command) {
            keyboardShortcut(shortcut)
        } else {
            self
        }
    }
}
