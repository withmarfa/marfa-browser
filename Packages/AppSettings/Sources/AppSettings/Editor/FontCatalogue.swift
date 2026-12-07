import AppKit
import BrowserCore

/// The font families on this Mac that an item's text can be set in, and what a stored choice means when a family is
/// gone.
struct FontCatalogue: Hashable, Sendable {
    /// Every family a person can choose for text, by name.
    let families: [String]
    /// The families whose fonts are all of one width, for code.
    let monospaced: [String]

    /// The families installed now, read once for the life of the app.
    static let installed: FontCatalogue = {
        let manager = NSFontManager.shared
        let all = manager.availableFontFamilies.filter { !$0.hasPrefix(".") }
        let fixed = manager.availableFonts.compactMap { name -> String? in
            guard let font = NSFont(name: name, size: 12), font.isFixedPitch else { return nil }
            return font.familyName
        }
        return FontCatalogue(families: all, monospaced: Array(Set(fixed)).sorted(by: Self.inOrder))
    }()

    init(families: [String], monospaced: [String]) {
        self.families = families.sorted(by: Self.inOrder)
        self.monospaced = monospaced.sorted(by: Self.inOrder)
    }

    private static func inOrder(_ first: String, _ second: String) -> Bool {
        first.localizedStandardCompare(second) == .orderedAscending
    }

    /// The font choices for text: the Mac's own, then each family.
    var textChoices: [String] { [AppPreferences.systemFont] + families }

    /// The font choices for code: SF Mono, then each monospaced family.
    var codeChoices: [String] { [AppPreferences.systemFont] + monospaced }

    /// The text font to draw: the stored family, or the Mac's own when it is not installed.
    func textFont(_ stored: String) -> String {
        families.contains(stored) ? stored : AppPreferences.systemFont
    }

    /// The code font to draw: the stored family, or SF Mono when it is not installed.
    func codeFont(_ stored: String) -> String {
        monospaced.contains(stored) ? stored : AppPreferences.systemFont
    }
}
