import Foundation
import Observation
import Sparkle

/// The app's updater, which wraps Sparkle's standard controller.
///
/// It is made once at launch and only for a build that carries a feed and a public key. A build without them has no
/// updater, so the app shows no update controls.
@MainActor @Observable
public final class AppUpdater {
    /// What the last check found, for words in the app's own settings.
    enum Result: Equatable, Sendable {
        case unknown
        case upToDate
        case available(version: String)

        /// The version the last check found, if it found one.
        public var availableVersion: String? {
            if case .available(let version) = self { version } else { nil }
        }
    }

    /// Whether a check may start now, which is not so while one runs.
    public private(set) var canCheckForUpdates = false
    /// What the last check in this run found.
    private(set) var result = Result.unknown
    /// The version the last check found, if it found one.
    public var availableVersion: String? { result.availableVersion }
    /// Whether the person is offered beta versions as well as releases.
    ///
    /// It stays on this Mac, and the next check applies it.
    public var betaVersions: Bool {
        didSet { defaults.set(betaVersions, forKey: UpdateSettings.betaKey) }
    }
    /// Whether the updater looks for new versions by itself and downloads them to install when the app quits.
    ///
    /// It reads and writes Sparkle's own properties, which Sparkle keeps and tells of when its own alert changes them.
    /// Turning it on also sets `automaticallyDownloadsUpdates`, but only where the updater allows automatic updates.
    public var updatesAutomatically: Bool {
        get {
            _ = changes
            return properties.automaticallyChecksForUpdates
                && (properties.automaticallyDownloadsUpdates || !properties.allowsAutomaticUpdates)
        }
        set {
            // Sparkle ignores the download setting while automatic updates are not allowed, which follows the checks,
            // so checks go on before downloads and off after them.
            if newValue {
                properties.automaticallyChecksForUpdates = true
                if properties.allowsAutomaticUpdates { properties.automaticallyDownloadsUpdates = true }
            } else {
                properties.automaticallyDownloadsUpdates = false
                properties.automaticallyChecksForUpdates = false
            }
            changes += 1
        }
    }

    /// Counts what Sparkle changed under the settings, so a view that read `updatesAutomatically` draws again.
    private var changes = 0
    private let controller: SPUStandardUpdaterController
    private let properties: any UpdaterProperties
    private var propertyObservation: Any?
    private let defaults: UserDefaults
    // periphery:ignore - Sparkle holds its delegate weakly, so this keeps it alive.
    private let channels: Channels
    private var observation: NSKeyValueObservation?

    // periphery:ignore - the app calls it only in a Release build, which the index does not hold.
    /// The updater for this build, or nil where the build carries no feed or key.
    public static func standard(
        info: [String: Any]? = Bundle.main.infoDictionary, defaults: UserDefaults
    ) -> AppUpdater? {
        UpdateSettings.isConfigured(in: info) ? AppUpdater(defaults: defaults) : nil
    }

    /// Starts the updater unless a test asks it not to.
    convenience init(defaults: UserDefaults, startingUpdater: Bool = true) {
        self.init(defaults: defaults, startingUpdater: startingUpdater, properties: nil)
    }

    /// A test passes its own properties in place of the updater's.
    init(defaults: UserDefaults, startingUpdater: Bool, properties: (any UpdaterProperties)?) {
        let channels = Channels(defaults: defaults)
        let controller = SPUStandardUpdaterController(
            startingUpdater: startingUpdater, updaterDelegate: channels, userDriverDelegate: nil)
        self.channels = channels
        self.controller = controller
        self.defaults = defaults
        self.properties = properties ?? controller.updater
        betaVersions = defaults.bool(forKey: UpdateSettings.betaKey)
        channels.owner = self
        propertyObservation = self.properties.observeChanges { [weak self] in self?.changes += 1 }
        observation = controller.updater.observe(\.canCheckForUpdates, options: [.initial, .new]) {
            [weak self] updater, _ in
            MainActor.assumeIsolated { self?.canCheckForUpdates = updater.canCheckForUpdates }
        }
    }

    /// Asks the feed now and shows the answer, whether there is a new version or not.
    public func checkForUpdates() {
        controller.checkForUpdates(nil)
    }

    /// Answers which channels the updater may look in each time it checks, so a change to the beta choice applies to
    /// the next check without a restart.
    ///
    /// It leaves the relaunch alone: Sparkle's installer quits the app with a quit Apple Event, which the app decides
    /// as it does a quit from the Dock, and a quit started here as well would be a second one.
    private final class Channels: NSObject, SPUUpdaterDelegate {
        private let defaults: UserDefaults
        weak var owner: AppUpdater?

        init(defaults: UserDefaults) {
            self.defaults = defaults
        }

        func allowedChannels(for updater: SPUUpdater) -> Set<String> {
            UpdateSettings.allowedChannels(betaIsOn: defaults.bool(forKey: UpdateSettings.betaKey))
        }

        func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
            let version = item.displayVersionString
            MainActor.assumeIsolated { owner?.result = .available(version: version) }
        }

        func updaterDidNotFindUpdate(_ updater: SPUUpdater, error: any Error) {
            let reason = (error as NSError).userInfo[SPUNoUpdateFoundReasonKey] as? NSNumber
            let onLatest = reason?.int32Value == SPUNoUpdateFoundReason.onLatestVersion.rawValue
            MainActor.assumeIsolated { owner?.result = onLatest ? .upToDate : .unknown }
        }
    }
}
