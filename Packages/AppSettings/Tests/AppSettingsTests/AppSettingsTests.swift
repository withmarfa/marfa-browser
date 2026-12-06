import BrowserCore
import Testing

@testable import AppSettings

struct AppSettingsTests {
    @Test func everyChoiceHasWordsToShow() {
        #expect(AppTheme.allCases.allSatisfy { !$0.title.isEmpty })
        #expect(ItemOpening.choices.allSatisfy { !$0.title.isEmpty })
        #expect(FileCacheLimit.choices.allSatisfy { !$0.title.isEmpty })
    }
}
