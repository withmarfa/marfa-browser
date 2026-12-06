import BrowserCore
import SwiftUI

/// The settings window, opened with Command-comma.
public struct AppSettingsView: View {
    @Bindable private var preferences: AppPreferences

    public init(preferences: AppPreferences) {
        self.preferences = preferences
    }

    public var body: some View {
        Form {
            Picker("Appearance", selection: $preferences.theme) {
                ForEach(AppTheme.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            Picker("Open items", selection: $preferences.itemOpening) {
                ForEach(ItemOpening.choices, id: \.self) { Text($0.title).tag($0) }
            }
            Picker("Keep files up to", selection: $preferences.fileCacheLimit) {
                ForEach(FileCacheLimit.choices, id: \.self) { Text($0.title).tag($0) }
            }
        }
        .formStyle(.grouped)
        .frame(width: 420)
    }
}

/// What the settings package adds beyond the foundation.
public enum AppSettings {
    /// The commands the settings package adds.
    ///
    /// The app lists them with every package's commands.
    public static let commands: [BrowserCommand] = []
}

extension AppTheme {
    var title: String {
        switch self {
        case .system: "Match System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }
}

extension ItemOpening {
    var title: String {
        switch self {
        case .fullPane: "In the full window"
        case .besideList: "Beside the list"
        case .ownWindow: "In their own window"
        }
    }
}

extension FileCacheLimit {
    var title: String {
        switch self {
        case .unlimited: "No limit"
        case .gigabytes(let count): "\(count) GB"
        }
    }
}
