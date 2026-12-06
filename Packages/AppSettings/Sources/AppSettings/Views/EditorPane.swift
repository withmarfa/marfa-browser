import BrowserCore
import SwiftUI

struct EditorPane: View {
    @Bindable var preferences: AppPreferences

    var body: some View {
        Form {
            Section(Words.formatting) {
                Toggle(isOn: $preferences.showsFormattingBar) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Words.showFormattingBar)
                        Text(Words.showFormattingBarNote).font(.callout).foregroundStyle(.secondary)
                    }
                }
                .settingsRow()
            }
        }
        .formStyle(.grouped)
    }
}
