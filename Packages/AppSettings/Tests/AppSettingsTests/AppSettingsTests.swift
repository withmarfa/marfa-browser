import BrowserCore
import BrowserDesign
import Foundation
import Testing

@testable import AppSettings

struct AppSettingsTests {
    @Test func everyChoiceHasWordsToShow() {
        #expect(AppTheme.allCases.allSatisfy { !$0.title.isEmpty })
        #expect(ItemOpening.choices.allSatisfy { !$0.title.isEmpty })
        #expect(AppIconChoice.allCases.allSatisfy { !$0.title.isEmpty })
    }

    @Test func everyAppearanceChoiceHasWordsAndAMeaningForTheDesign() {
        #expect(TintChoice.presets.allSatisfy { !$0.name.isEmpty && !$0.summary.isEmpty })
        #expect(AccentChoice.presets.allSatisfy { !$0.name.isEmpty })
        #expect(InterfaceStyleChoice.allCases.allSatisfy { !$0.title.isEmpty })
        #expect(ToolbarStyleChoice.allCases.allSatisfy { !$0.title.isEmpty })
        #expect(TypeIconChoice.allCases.allSatisfy { !$0.title.isEmpty })
        #expect(StartingPlace.allCases.allSatisfy { !$0.title.isEmpty })
        #expect(TintChoice.presets.map(\.windowTint) == WindowTint.presets)
        #expect(AccentChoice.system.color == nil)
        #expect(AccentChoice.orange.color != nil)
    }

    @Test func aCustomColourReachesTheDesignUnchanged() {
        let value = ColourValue(red: 0.25, green: 0.5, blue: 0.75)
        #expect(TintChoice.custom(value).windowTint == .custom(.init(red: 0.25, green: 0.5, blue: 0.75)))
    }

    @Test func theSettingsReopenOnTheLastPaneAndFallBackToGeneral() {
        #expect(SettingsPane(stored: "appearance") == .appearance)
        #expect(SettingsPane(stored: nil) == .general)
        #expect(SettingsPane(stored: "retired") == .general)
        #expect(SettingsPane.allCases.allSatisfy { SettingsPane(stored: $0.rawValue) == $0 })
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

@MainActor
struct EditorSampleTests {
    @Test func eachWidthIsOneOfTheDesignsPageWidths() {
        #expect(EditorPageWidth.narrow.points == PageWidth.narrow.rawValue)
        #expect(EditorPageWidth.standard.points == PageWidth.reading.rawValue)
        #expect(EditorPageWidth.wide.points == PageWidth.sound.rawValue)
        let widths = EditorPageWidth.allCases.map(\.points)
        #expect(widths == widths.sorted() && Set(widths).count == widths.count)
        #expect(EditorPageWidth.wide.share == 1 && EditorPageWidth.narrow.share < EditorPageWidth.standard.share)
        #expect(EditorPageWidth.allCases.allSatisfy { !$0.title.isEmpty })
        #expect(AppPreferences.defaultEditorTextSize == Int(TextStyle.reading.pointSize))
    }
}
