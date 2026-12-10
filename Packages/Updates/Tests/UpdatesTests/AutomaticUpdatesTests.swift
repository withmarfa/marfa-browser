import Foundation
import Observation
import TestSupport
import Testing

@testable import Updates

@MainActor
private final class FakeUpdater: UpdaterProperties {
    var automaticallyChecksForUpdates = false
    /// As Sparkle does: a write is ignored while automatic updates are not allowed, and a read is false then.
    var automaticallyDownloadsUpdates: Bool {
        get { storedDownloads && allowsAutomaticUpdates }
        set { if allowsAutomaticUpdates { storedDownloads = newValue } }
    }
    /// As Sparkle does: follows the checks unless the app's `SUAllowsAutomaticUpdates` sets it.
    var allowsAutomaticUpdates: Bool {
        get { allowsSetting ?? automaticallyChecksForUpdates }
        set { allowsSetting = newValue }
    }
    private(set) var storedDownloads = false
    private var allowsSetting: Bool?
    private var onChange: (@MainActor () -> Void)?

    func observeChanges(_ change: @escaping @MainActor () -> Void) -> Any {
        onChange = change
        return self
    }

    func changedBySparkle(checks: Bool, downloads: Bool) {
        automaticallyChecksForUpdates = checks
        storedDownloads = downloads
        onChange?()
    }
}

@MainActor
struct AutomaticUpdatesTests {
    private let defaults: ScratchDefaults

    init() throws {
        defaults = try ScratchDefaults.make("updates-tests")
    }

    private func updater(_ fake: FakeUpdater) -> AppUpdater {
        AppUpdater(defaults: defaults, startingUpdater: false, properties: fake)
    }

    @Test func turningTheSwitchOnChecksAndDownloads() {
        let fake = FakeUpdater()
        let updater = updater(fake)
        updater.updatesAutomatically = true
        #expect(fake.automaticallyChecksForUpdates)
        #expect(fake.automaticallyDownloadsUpdates)
        #expect(updater.updatesAutomatically)
    }

    @Test func turningTheSwitchOffStopsBoth() {
        let fake = FakeUpdater()
        fake.changedBySparkle(checks: true, downloads: true)
        let updater = updater(fake)
        updater.updatesAutomatically = false
        #expect(!fake.automaticallyChecksForUpdates)
        #expect(!fake.automaticallyDownloadsUpdates)
        #expect(!fake.storedDownloads)
        #expect(!updater.updatesAutomatically)
    }

    @Test func whereSparkleAllowsNoAutomaticUpdatesTheSwitchOnlyChecks() {
        let fake = FakeUpdater()
        fake.allowsAutomaticUpdates = false
        let updater = updater(fake)
        updater.updatesAutomatically = true
        #expect(fake.automaticallyChecksForUpdates)
        #expect(!fake.automaticallyDownloadsUpdates)
        #expect(updater.updatesAutomatically)
    }

    @Test func theSwitchReadsWhatSparkleHoldsNow() {
        let fake = FakeUpdater()
        let updater = updater(fake)
        #expect(!updater.updatesAutomatically)
        fake.changedBySparkle(checks: true, downloads: false)
        #expect(!updater.updatesAutomatically)
        fake.changedBySparkle(checks: true, downloads: true)
        #expect(updater.updatesAutomatically)
    }

    @Test func aChangeSparkleMakesDrawsTheSwitchAgain() async {
        let fake = FakeUpdater()
        let updater = updater(fake)
        let drawn = Drawn()
        withObservationTracking {
            _ = updater.updatesAutomatically
        } onChange: {
            drawn.set()
        }
        fake.changedBySparkle(checks: true, downloads: true)
        #expect(drawn.value)
    }
}

private final class Drawn: @unchecked Sendable {
    private(set) var value = false
    func set() { value = true }
}
