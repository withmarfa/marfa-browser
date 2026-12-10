import Foundation
import Testing

@testable import Updates

struct UpdateSettingsTests {
    private let feed = "https://downloads.example.com/appcast.xml"
    private let key = "AbCdEf0123456789="

    @Test func aBuildWithBothValuesUpdatesItself() {
        #expect(UpdateSettings.isConfigured(in: [UpdateSettings.feedKey: feed, UpdateSettings.publicKeyKey: key]))
    }

    @Test func aBuildMissingEitherValueStartsNoUpdater() {
        #expect(!UpdateSettings.isConfigured(in: nil))
        #expect(!UpdateSettings.isConfigured(in: [:]))
        #expect(!UpdateSettings.isConfigured(in: [UpdateSettings.feedKey: feed]))
        #expect(!UpdateSettings.isConfigured(in: [UpdateSettings.publicKeyKey: key]))
        #expect(!UpdateSettings.isConfigured(in: [UpdateSettings.feedKey: "", UpdateSettings.publicKeyKey: key]))
        #expect(!UpdateSettings.isConfigured(in: [UpdateSettings.feedKey: feed, UpdateSettings.publicKeyKey: " \n"]))
        #expect(!UpdateSettings.isConfigured(in: [UpdateSettings.feedKey: feed, UpdateSettings.publicKeyKey: 3]))
    }

    @Test func betaVersionsAddTheBetaChannel() {
        #expect(UpdateSettings.allowedChannels(betaIsOn: true) == ["beta"])
        #expect(UpdateSettings.allowedChannels(betaIsOn: false).isEmpty)
    }

    @MainActor
    @Test func aBuildWithNoFeedOrKeyHasNoUpdater() throws {
        let name = "updates-tests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        #expect(AppUpdater.standard(info: [:], defaults: defaults) == nil)
        #expect(AppUpdater.standard(info: [UpdateSettings.feedKey: feed], defaults: defaults) == nil)
    }

    @MainActor
    @Test func anUpdaterThatIsNotStartedReportsNoResultYet() {
        let defaults = UserDefaults(suiteName: "updates-tests-\(UUID().uuidString)")!
        let updater = AppUpdater(defaults: defaults, startingUpdater: false)
        #expect(updater.result == .unknown)
    }

    @Test func onlyAFoundUpdateNamesAVersion() {
        #expect(AppUpdater.Result.available(version: "0.2").availableVersion == "0.2")
        #expect(AppUpdater.Result.upToDate.availableVersion == nil)
        #expect(AppUpdater.Result.unknown.availableVersion == nil)
    }

    @MainActor
    @Test func theBetaChoiceIsKeptOnThisMacForTheNextCheck() {
        let name = "updates-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let updater = AppUpdater(defaults: defaults, startingUpdater: false)
        #expect(!updater.betaVersions)
        updater.betaVersions = true
        #expect(defaults.bool(forKey: UpdateSettings.betaKey))
        #expect(AppUpdater(defaults: defaults, startingUpdater: false).betaVersions)
    }
}
