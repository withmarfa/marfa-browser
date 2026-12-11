import BrowserCore
import Foundation

/// A shortcut the Mac keeps for itself, so no command may take it.
enum ReservedShortcut: CaseIterable, Sendable {
    case quit, hide, hideOthers, minimise, closeWindow, settings
    case undo, redo, cut, copy, paste, selectAll

    var shortcut: CommandShortcut {
        switch self {
        case .quit: CommandShortcut("q")
        case .hide: CommandShortcut("h")
        case .hideOthers: CommandShortcut("h", [.command, .option])
        case .minimise: CommandShortcut("m")
        case .closeWindow: CommandShortcut("w")
        case .settings: CommandShortcut(",")
        case .undo: CommandShortcut("z")
        case .redo: CommandShortcut("z", [.command, .shift])
        case .cut: CommandShortcut("x")
        case .copy: CommandShortcut("c")
        case .paste: CommandShortcut("v")
        case .selectAll: CommandShortcut("a")
        }
    }

    /// What the Mac uses the shortcut for, to finish "The Mac uses ⌘Q to …".
    var purpose: String {
        switch self {
        case .quit: Words.purposeQuit.string
        case .hide: Words.purposeHide.string
        case .hideOthers: Words.purposeHideOthers.string
        case .minimise: Words.purposeMinimise.string
        case .closeWindow: Words.purposeCloseWindow.string
        case .settings: Words.purposeSettings.string
        case .undo: Words.purposeUndo.string
        case .redo: Words.purposeRedo.string
        case .cut: Words.purposeCut.string
        case .copy: Words.purposeCopy.string
        case .paste: Words.purposePaste.string
        case .selectAll: Words.purposeSelectAll.string
        }
    }

    static func holding(_ shortcut: CommandShortcut) -> ReservedShortcut? {
        allCases.first { $0.shortcut == shortcut }
    }
}

/// How a pressed key becomes a shortcut, and how a shortcut is written.
///
/// It is pure, so a test can run it without a keyboard.
enum ShortcutRules {
    /// The commands whose shortcut the system owns, so the Shortcuts pane does not offer them.
    ///
    /// The Settings command opens the settings window, which the system binds to Command-comma.
    static let fixedCommandIDs: Set<String> = [BrowserCommand.settings.id]

    /// The shortcut a key press makes, or `nil` when it is not one a command may have.
    ///
    /// A shortcut needs Command, Control or Option, so a letter typed on its own never becomes one. A function key
    /// needs none.
    static func shortcut(key: Character, modifiers: CommandModifiers) -> CommandShortcut? {
        let key = String(key).lowercased().first ?? key
        let holdsMenuModifier = !modifiers.isDisjoint(with: [.command, .control, .option])
        guard holdsMenuModifier || isFunctionKey(key) else { return nil }
        // A shifted symbol is the same key as its plain one, so Shift stays a modifier.
        return CommandShortcut(key, modifiers)
    }

    static func isFunctionKey(_ key: Character) -> Bool {
        guard let value = key.unicodeScalars.first?.value, key.unicodeScalars.count == 1 else { return false }
        return (0xF704...0xF70F).contains(value)
    }

    /// The shortcut as a menu writes it, such as `⇧⌘F`.
    static func display(_ shortcut: CommandShortcut) -> String {
        display(modifiers: shortcut.modifiers) + name(of: shortcut.key)
    }

    /// The modifiers alone in the order a menu writes them, such as `⌃⌥⇧⌘`, with Control as ⌃ and never ^.
    static func display(modifiers: CommandModifiers) -> String {
        var text = ""
        if modifiers.contains(.control) { text += "⌃" }
        if modifiers.contains(.option) { text += "⌥" }
        if modifiers.contains(.shift) { text += "⇧" }
        if modifiers.contains(.command) { text += "⌘" }
        return text
    }

    private static func name(of key: Character) -> String {
        switch key {
        case "\u{7F}": return "⌫"
        case "\u{F728}": return "⌦"
        case "\r": return "↩"
        case "\t": return "⇥"
        case " ": return Words.spaceKey.string
        case "\u{F700}": return "↑"
        case "\u{F701}": return "↓"
        case "\u{F702}": return "←"
        case "\u{F703}": return "→"
        default:
            if isFunctionKey(key), let value = key.unicodeScalars.first?.value { return "F\(value - 0xF704 + 1)" }
            return String(key).uppercased()
        }
    }
}
