import BrowserCore
import SwiftUI

/// How an item's text reads and is typed: a sample, then its fonts, size and width, the formatting bar and typing.
///
/// These choices change how the text looks and how typing behaves, never how it is saved.
struct EditorPane: View {
    @Bindable var preferences: AppPreferences
    private let fonts = FontCatalogue.installed

    var body: some View {
        SettingsPage {
            SettingsSection {
                EditorSample(
                    font: fonts.textFont(preferences.editorFont), codeFont: fonts.codeFont(preferences.editorCodeFont),
                    size: preferences.editorTextSize, width: preferences.editorPageWidth)
            }
            SettingsSection(title: Words.text, caption: Words.textNote) {
                SettingsPopUpRow(
                    title: Words.font,
                    selection: Binding(
                        get: { fonts.textFont(preferences.editorFont) }, set: { preferences.editorFont = $0 }),
                    choices: fonts.textChoices, name: { $0 == AppPreferences.systemFont ? Words.system : $0 })
                SettingsPopUpRow(
                    title: Words.codeFont,
                    selection: Binding(
                        get: { fonts.codeFont(preferences.editorCodeFont) }, set: { preferences.editorCodeFont = $0 }),
                    choices: fonts.codeChoices, name: { $0 == AppPreferences.systemFont ? Words.sfMono : $0 })
                SettingsPopUpRow(
                    title: Words.textSize, selection: $preferences.editorTextSize,
                    choices: AppPreferences.editorTextSizes, name: { Words.points($0) })
                SettingsPopUpRow(
                    title: Words.pageWidth, selection: $preferences.editorPageWidth,
                    choices: EditorPageWidth.allCases, name: \.title)
            }
            SettingsSection(title: Words.formatting) {
                SettingsToggleRow(
                    title: Words.showFormattingBar, note: Words.showFormattingBarNote,
                    isOn: $preferences.showsFormattingBar)
            }
            SettingsSection(title: Words.typing) {
                SettingsToggleRow(title: Words.checkSpelling, isOn: $preferences.checksSpelling)
                SettingsToggleRow(title: Words.smartQuotes, isOn: $preferences.usesSmartQuotes)
                SettingsToggleRow(title: Words.continueLists, isOn: $preferences.continuesLists)
            }
        }
    }
}

extension EditorPageWidth {
    var title: String {
        switch self {
        case .narrow: Words.narrow
        case .standard: Words.standard
        case .wide: Words.wide
        }
    }
}
