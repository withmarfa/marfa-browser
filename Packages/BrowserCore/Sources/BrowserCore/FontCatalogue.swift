import AppKit

/// The font families on this Mac that an item's text can be set in, and what a stored choice means when a family is
/// gone.
///
/// The Editor settings offer these families, and the editor draws an item's text in the one they resolve to, so a
/// family that is no longer installed falls back in the same way in both.
public struct FontCatalogue: Hashable, Sendable {
    /// Every family a person can choose for text, by name.
    public let families: [String]
    /// The families with a fixed-width face, for code.
    public let monospaced: [String]

    /// The families installed now, read once for the life of the app.
    public static let installed: FontCatalogue = {
        let manager = NSFontManager.shared
        let all = manager.availableFontFamilies.filter { !$0.hasPrefix(".") && drawsLatin($0) }
        let fixed = all.filter { family in
            (manager.availableMembers(ofFontFamily: family) ?? []).contains {
                (($0[3] as? Int) ?? 0) & Int(NSFontTraitMask.fixedPitchFontMask.rawValue) != 0
            }
        }
        return FontCatalogue(families: all, monospaced: fixed)
    }()

    /// Whether the family's default face has a glyph for a Latin letter, so it can set text a person writes.
    private static func drawsLatin(_ family: String) -> Bool {
        let font = CTFontCreateWithName(family as CFString, 12, nil)
        var glyph = CGGlyph()
        var letter = UniChar(UnicodeScalar("A").value)
        return CTFontGetGlyphsForCharacters(font, &letter, &glyph, 1) && glyph != 0
    }

    public init(families: [String], monospaced: [String]) {
        self.families = families.sorted(by: Self.inOrder)
        self.monospaced = monospaced.sorted(by: Self.inOrder)
    }

    private static func inOrder(_ first: String, _ second: String) -> Bool {
        first.localizedStandardCompare(second) == .orderedAscending
    }

    /// The font choices for text: the Mac's own, then each family.
    public var textChoices: [String] { [AppPreferences.systemFont] + families }

    /// The font choices for code: SF Mono, then each monospaced family.
    public var codeChoices: [String] { [AppPreferences.systemFont] + monospaced }

    /// The text font to draw: the stored family, or the Mac's own when it is not installed.
    public func textFont(_ stored: String) -> String {
        families.contains(stored) ? stored : AppPreferences.systemFont
    }

    /// The code font to draw: the stored family, or SF Mono when it is not installed.
    public func codeFont(_ stored: String) -> String {
        monospaced.contains(stored) ? stored : AppPreferences.systemFont
    }
}
