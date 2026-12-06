import BrowserCore
import SwiftUI

struct AppearancePane: View {
    @Bindable var preferences: AppPreferences
    @Bindable var icon: AppIconStore

    var body: some View {
        Form {
            Section(Words.theme) {
                SettingsRow(title: Words.colourScheme) {
                    Picker(Words.colourScheme, selection: $preferences.theme) {
                        ForEach(AppTheme.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(width: ControlWidth.popUp)
                }
                SettingsRow(title: Words.appIcon, note: Words.appIconNote) {
                    Picker(Words.appIcon, selection: $icon.choice) {
                        ForEach(AppIconChoice.allCases) { choice in
                            Label {
                                Text(choice.title)
                            } icon: {
                                if let artwork = choice.artwork { Image(nsImage: artwork).resizable() }
                            }
                            .tag(choice)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(width: ControlWidth.popUp)
                }
            }
        }
        .formStyle(.grouped)
    }
}
