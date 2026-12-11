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
            SettingsSection(title: Words.text.string, caption: Words.textNote.string) {
                SettingsPopUpRow(
                    title: Words.font.string,
                    selection: Binding(
                        get: { fonts.textFont(preferences.editorFont) }, set: { preferences.editorFont = $0 }),
                    choices: fonts.textChoices, name: { $0 == AppPreferences.systemFont ? Words.system.string : $0 })
                SettingsPopUpRow(
                    title: Words.codeFont.string,
                    selection: Binding(
                        get: { fonts.codeFont(preferences.editorCodeFont) }, set: { preferences.editorCodeFont = $0 }),
                    choices: fonts.codeChoices, name: { $0 == AppPreferences.systemFont ? Words.sfMono.string : $0 })
                SettingsPopUpRow(
                    title: Words.textSize.string, selection: $preferences.editorTextSize,
                    choices: AppPreferences.editorTextSizes, name: { Words.points($0) })
                SettingsPopUpRow(
                    title: Words.pageWidth.string, selection: $preferences.editorPageWidth,
                    choices: EditorPageWidth.allCases, name: \.title)
            }
            SettingsSection(title: Words.formatting.string) {
                SettingsToggleRow(
                    title: Words.showFormattingBar.string, note: Words.showFormattingBarNote.string,
                    isOn: $preferences.showsFormattingBar)
            }
            SettingsSection(title: Words.typing.string) {
                SettingsToggleRow(title: Words.checkSpelling.string, isOn: $preferences.checksSpelling)
                SettingsToggleRow(title: Words.smartQuotes.string, isOn: $preferences.usesSmartQuotes)
                SettingsToggleRow(title: Words.continueLists.string, isOn: $preferences.continuesLists)
            }
        }
    }
}

extension EditorPageWidth {
    var title: String {
        switch self {
        case .narrow: Words.narrow.string
        case .standard: Words.standard.string
        case .wide: Words.wide.string
        }
    }
}
