import BrowserCore
import SwiftUI

struct EditorPane: View {
    @Bindable var preferences: AppPreferences

    var body: some View {
        SettingsPage {
            SettingsSection(title: Words.formatting) {
                SettingsToggleRow(
                    title: Words.showFormattingBar, note: Words.showFormattingBarNote,
                    isOn: $preferences.showsFormattingBar)
            }
        }
    }
}
