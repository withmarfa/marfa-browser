import SwiftUI

/// A command's keys as the Mac writes them, such as `⌥⇧⌘C`: the modifiers in the menu's order, then the key.
///
/// It holds plain values, so a package that knows the app's commands turns its own shortcut into one.
public struct ShortcutKeys: Hashable, Sendable {
    /// A modifier key held with the key.
    public struct Modifiers: OptionSet, Hashable, Sendable {
        public let rawValue: Int

        public init(rawValue: Int) {
            self.rawValue = rawValue
        }

        public static let command = Modifiers(rawValue: 1 << 0)
        public static let shift = Modifiers(rawValue: 1 << 1)
        public static let option = Modifiers(rawValue: 1 << 2)
        public static let control = Modifiers(rawValue: 1 << 3)
    }

    public var key: Character
    public var modifiers: Modifiers

    /// Creates the keys.
    ///
    /// - Parameters:
    ///   - key: The key, as a menu's key equivalent names it: `\r` for Return, `\u{7F}` for Delete, `\u{F701}` for the
    ///     down arrow.
    ///   - modifiers: The modifiers held with it.
    public init(_ key: Character, _ modifiers: Modifiers = []) {
        self.key = key
        self.modifiers = modifiers
    }

    /// The keys as a person reads them, such as `⌥⇧⌘C`.
    public var glyphs: String {
        var text = ""
        if modifiers.contains(.control) { text += "⌃" }
        if modifiers.contains(.option) { text += "⌥" }
        if modifiers.contains(.shift) { text += "⇧" }
        if modifiers.contains(.command) { text += "⌘" }
        return text + Self.name(of: key)
    }

    private static func name(of key: Character) -> String {
        switch key {
        case "\u{7F}": "⌫"
        case "\u{F728}": "⌦"
        case "\r": "↩"
        case "\t": "⇥"
        case "\u{1B}": "⎋"
        case "\u{F700}": "↑"
        case "\u{F701}": "↓"
        case "\u{F702}": "←"
        case "\u{F703}": "→"
        case " ": String(localized: Words.spaceKey.text)
        default: functionKeyName(of: key) ?? String(key).uppercased()
        }
    }

    /// F1 to F12 for a function key, which a menu's key equivalent names from `\u{F704}`.
    private static func functionKeyName(of key: Character) -> String? {
        guard key.unicodeScalars.count == 1, let value = key.unicodeScalars.first?.value,
            (0xF704...0xF70F).contains(value)
        else { return nil }
        return "F\(value - 0xF704 + 1)"
    }
}

/// A shortcut beside a command: its keys in the quiet gray, with no box round them.
public struct ShortcutText: View {
    private let keys: ShortcutKeys
    private let isQuiet: Bool

    /// Creates the shortcut.
    ///
    /// - Parameters:
    ///   - keys: The keys.
    ///   - isQuiet: Whether it is drawn in the tertiary gray, as on a chosen row of a menu the app draws itself.
    public init(_ keys: ShortcutKeys, isQuiet: Bool = false) {
        self.keys = keys
        self.isQuiet = isQuiet
    }

    public var body: some View {
        Text(verbatim: keys.glyphs)
            .textStyle(.callout)
            .tracking(Self.tracking)
            .lineLimit(1)
            .fixedSize()
            .foregroundStyle(isQuiet ? DesignColor.textTertiary : DesignColor.textSecondary)
    }

    /// The space between the keys, which the design sets at 0.04 em of the callout's 12 points.
    static let tracking: CGFloat = 0.48
}
