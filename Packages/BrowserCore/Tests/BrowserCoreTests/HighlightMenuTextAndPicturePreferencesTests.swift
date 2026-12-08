import Foundation
import Testing

@testable import BrowserCore

@MainActor
@Suite struct HighlightMenuTextAndPicturePreferencesTests {
    private func scratch() throws -> (UserDefaults, () -> Void) {
        let suite = "HighlightMenuTextAndPicturePreferencesTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        return (defaults, { defaults.removePersistentDomain(forName: suite) })
    }

    @Test func theNewChoicesStartAtTheirDefaults() throws {
        let (defaults, remove) = try scratch()
        defer { remove() }
        let preferences = AppPreferences(defaults: defaults)
        #expect(preferences.highlight == .yellow)
        #expect(preferences.menuStyle == .withIcons)
        #expect(preferences.interfaceTextSize == 13)
        #expect(preferences.webPictures == .ask)
    }

    @Test func eachChoiceIsStoredUnderItsKeyAndReadBack() throws {
        let (defaults, remove) = try scratch()
        defer { remove() }
        let first = AppPreferences(defaults: defaults)
        first.highlight = .accent
        first.menuStyle = .mac
        first.interfaceTextSize = 24
        first.webPictures = .never
        #expect(defaults.string(forKey: AppPreferences.Key.highlight) == "accent")
        #expect(defaults.string(forKey: AppPreferences.Key.menuStyle) == "mac")
        #expect(defaults.integer(forKey: AppPreferences.Key.interfaceTextSize) == 24)
        #expect(defaults.string(forKey: AppPreferences.Key.webPictures) == "never")

        let second = AppPreferences(defaults: defaults)
        #expect(second.highlight == .accent)
        #expect(second.menuStyle == .mac)
        #expect(second.interfaceTextSize == 24)
        #expect(second.webPictures == .never)
    }

    @Test func aStoredValueTheAppDoesNotOfferFallsBackToTheDefault() throws {
        let (defaults, remove) = try scratch()
        defer { remove() }
        defaults.set("magenta", forKey: AppPreferences.Key.highlight)
        defaults.set("plain", forKey: AppPreferences.Key.menuStyle)
        defaults.set(40, forKey: AppPreferences.Key.interfaceTextSize)
        defaults.set("sometimes", forKey: AppPreferences.Key.webPictures)
        let preferences = AppPreferences(defaults: defaults)
        #expect(preferences.highlight == .yellow)
        #expect(preferences.menuStyle == .withIcons)
        #expect(preferences.interfaceTextSize == 13)
        #expect(preferences.webPictures == .ask)
    }

    @Test func theInterfaceTextSizesRunFromElevenToTwentyFour() {
        #expect(AppPreferences.interfaceTextSizes.first == 11)
        #expect(AppPreferences.interfaceTextSizes.last == 24)
        #expect(AppPreferences.interfaceTextSizes.contains(AppPreferences.defaultInterfaceTextSize))
    }

    @Test func theHighlightOffersSixColoursAndTheAccent() {
        #expect(HighlightChoice.allCases.count == 7)
        #expect(HighlightChoice.allCases.last == .accent)
    }
}
