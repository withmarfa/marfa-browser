import BrowserCore
import BrowserDesign
import SwiftUI

/// The shortcut each command has now: the person's own choice where there is one, else the command's default.
///
/// The Shortcuts settings pane fills `overrides`. A command whose entry is `nil` has no shortcut.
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
    ///
    /// While Quick Add shows, a shortcut on a key Quick Add answers itself, such as Command-Return for Add and Open, is
    /// left off, because the menu bar takes a key before Quick Add's field sees it.
    public func shortcut(for command: BrowserCommand, listHasFocus: Bool, quickAddShows: Bool = false)
        -> CommandShortcut?
    {
        if !listHasFocus, BrowserShell.needsListFocus(command) { return nil }
        guard let shortcut = shortcut(for: command) else { return nil }
        if quickAddShows, QuickAddKey(shortcut.keyEquivalent, modifiers: shortcut.eventModifiers) != nil { return nil }
        return shortcut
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
    /// The key a menu item gives this shortcut.
    ///
    /// A shortcut holds the Delete key as the Mac types it (U+007F), but SwiftUI's name for that key in a menu is
    /// `KeyEquivalent.delete` (U+0008).
    var keyEquivalent: KeyEquivalent { KeyEquivalent.macDelete.character == key ? .delete : KeyEquivalent(key) }

    var eventModifiers: EventModifiers {
        var result: EventModifiers = []
        if modifiers.contains(.command) { result.insert(.command) }
        if modifiers.contains(.shift) { result.insert(.shift) }
        if modifiers.contains(.option) { result.insert(.option) }
        if modifiers.contains(.control) { result.insert(.control) }
        return result
    }
}

extension View {
    /// Gives the view the command's shortcut, when it has one now.
    @ViewBuilder func keyboardShortcut(
        _ command: BrowserCommand, bindings: ShortcutBindings, listHasFocus: Bool, quickAddShows: Bool
    ) -> some View {
        if let shortcut = bindings.shortcut(for: command, listHasFocus: listHasFocus, quickAddShows: quickAddShows) {
            keyboardShortcut(shortcut.keyEquivalent, modifiers: shortcut.eventModifiers)
        } else {
            self
        }
    }
}
