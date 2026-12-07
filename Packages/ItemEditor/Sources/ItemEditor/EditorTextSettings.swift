import BrowserCore
import BrowserDesign
import Foundation

/// How the person set an item's text in the Editor settings, as the editor page draws it.
///
/// Each family is checked against the fonts on this Mac as the settings window checks it, so a family that is gone is
/// drawn in the Mac's own font, which is `nil` here. None of these changes the item's text: the fonts, size and width
/// change how it is drawn, and smart quotes and list continuation act only on what the person types as they type it.
struct EditorTextSettings: Equatable, Sendable {
    /// The family of the text, or `nil` for the system font.
    var font: String?
    /// The family of code, or `nil` for the system's monospaced font.
    var codeFont: String?
    var textSize: Int
    /// The width of the text's column, in points.
    var pageWidth: Double
    var checksSpelling: Bool
    var smartQuotes: Bool
    var continuesLists: Bool

    @MainActor
    init(_ preferences: AppPreferences, fonts: FontCatalogue = .installed) {
        font = Self.family(fonts.textFont(preferences.editorFont))
        codeFont = Self.family(fonts.codeFont(preferences.editorCodeFont))
        textSize = preferences.editorTextSize
        pageWidth = Double(preferences.editorPageWidth.column.rawValue)
        checksSpelling = preferences.checksSpelling
        smartQuotes = preferences.usesSmartQuotes
        continuesLists = preferences.continuesLists
    }

    private static func family(_ resolved: String) -> String? {
        resolved == AppPreferences.systemFont ? nil : resolved
    }

    /// The settings as the page's `setSettings` takes them.
    var page: [String: Any] {
        [
            "font": font ?? NSNull(), "codeFont": codeFont ?? NSNull(), "textSize": textSize, "pageWidth": pageWidth,
            "checksSpelling": checksSpelling, "smartQuotes": smartQuotes, "continuesLists": continuesLists,
        ]
    }
}

extension EditorPageWidth {
    /// The design's width for the column, as the Editor settings' sample draws it.
    var column: PageWidth {
        switch self {
        case .narrow: .narrow
        case .standard: .reading
        case .wide: .sound
        }
    }
}
