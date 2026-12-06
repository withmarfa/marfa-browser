import BrowserCore
import Foundation
import Testing

@testable import AppSettings

struct AppSettingsTests {
    @Test func everyChoiceHasWordsToShow() {
        #expect(AppTheme.allCases.allSatisfy { !$0.title.isEmpty })
        #expect(ItemOpening.choices.allSatisfy { !$0.title.isEmpty })
        #expect(FileCacheLimit.choices.allSatisfy { !$0.title.isEmpty })
        #expect(AppIconChoice.allCases.allSatisfy { !$0.title.isEmpty })
    }

    @Test func theVersionLineNamesTheAppAndItsVersion() {
        let info: [String: Any] = ["CFBundleDisplayName": "Marfa Browser", "CFBundleShortVersionString": "0.1"]
        #expect(AppVersion.line(info: info) == "Marfa Browser 0.1")
        #expect(AppVersion.line(info: ["CFBundleName": "MarfaBrowser"]) == "MarfaBrowser")
        #expect(AppVersion.line(info: nil) == "Marfa Browser")
    }

    @Test func theSettingsAddNoCommandsOfTheirOwn() {
        #expect(AppSettings.commands.isEmpty)
    }
}

/// A `UserDefaults` that is thrown away with the test.
struct ScratchDefaults {
    let defaults: UserDefaults
    private let name: String

    init() {
        name = "AppSettingsTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: name)!
    }

    func remove() { defaults.removePersistentDomain(forName: name) }
}
