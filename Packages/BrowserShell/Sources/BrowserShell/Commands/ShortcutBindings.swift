import BrowserCore
import SwiftUI

/// The shortcut each command has now: the person's own choice where there is one, else the command's default.
///
/// The Shortcuts settings pane will fill `overrides`. A command whose entry is `nil` has no shortcut.
public struct ShortcutBindings: Sendable {
    public var overrides: [String: CommandShortcut?]

    public init(overrides: [String: CommandShortcut?] = [:]) {
        self.overrides = overrides
    }

    public func shortcut(for command: BrowserCommand) -> CommandShortcut? {
        if let chosen = overrides[command.id] { return chosen }
        return command.defaultShortcut
    }

    /// The shortcut the menu bar gives the command now, which for a command that deletes depends on the focus.
    ///
    /// Command-Delete is also how a text field deletes to the start of a line. A menu item's shortcut is taken before
    /// the text field sees the key, so a delete command has its shortcut only while the list has focus, and the key
    /// reaches the text at any other time.
    public func shortcut(for command: BrowserCommand, listHasFocus: Bool) -> CommandShortcut? {
        if !listHasFocus, BrowserShell.needsListFocus(command) { return nil }
        return shortcut(for: command)
    }

    /// The commands of `catalog` that share a shortcut with another, which a menu cannot tell apart.
    public func clashes(in catalog: CommandCatalog) -> [[BrowserCommand]] {
        var byShortcut: [CommandShortcut: [BrowserCommand]] = [:]
        for command in catalog.commands {
            if let shortcut = shortcut(for: command) { byShortcut[shortcut, default: []].append(command) }
        }
        return byShortcut.values.filter { $0.count > 1 }
    }
}

extension CommandShortcut {
    var keyEquivalent: KeyEquivalent { KeyEquivalent(key) }

    var eventModifiers: EventModifiers {
        var result: EventModifiers = []
        if modifiers.contains(.command) { result.insert(.command) }
        if modifiers.contains(.shift) { result.insert(.shift) }
        if modifiers.contains(.option) { result.insert(.option) }
        if modifiers.contains(.control) { result.insert(.control) }
        return result
    }

    /// The shortcut as a person reads it, such as `⇧⌘F`.
    var display: String {
        var text = ""
        if modifiers.contains(.control) { text += "⌃" }
        if modifiers.contains(.option) { text += "⌥" }
        if modifiers.contains(.shift) { text += "⇧" }
        if modifiers.contains(.command) { text += "⌘" }
        switch key {
        case "\u{7F}": text += "⌫"
        case "\r": text += "↩"
        default: text += String(key).uppercased()
        }
        return text
    }
}

extension View {
    /// Gives the view the command's shortcut, when it has one now.
    @ViewBuilder func keyboardShortcut(
        _ command: BrowserCommand, bindings: ShortcutBindings, listHasFocus: Bool
    ) -> some View {
        if let shortcut = bindings.shortcut(for: command, listHasFocus: listHasFocus) {
            keyboardShortcut(shortcut.keyEquivalent, modifiers: shortcut.eventModifiers)
        } else {
            self
        }
    }
}
