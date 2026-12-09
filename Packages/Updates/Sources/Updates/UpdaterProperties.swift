import Foundation
import Sparkle

/// The settings of Sparkle's updater that the app's switch reads and writes.
///
/// `SPUUpdater` is the one real conformer. A test passes its own, so the switch is tested without a running updater.
@MainActor
protocol UpdaterProperties: AnyObject {
    var automaticallyChecksForUpdates: Bool { get set }
    var automaticallyDownloadsUpdates: Bool { get set }
    /// Whether the option to download updates in the background may be on at all.
    var allowsAutomaticUpdates: Bool { get }
    /// Calls `change` whenever one of the settings changes, until the returned object goes.
    func observeChanges(_ change: @escaping @MainActor () -> Void) -> Any
}

extension SPUUpdater: UpdaterProperties {
    func observeChanges(_ change: @escaping @MainActor () -> Void) -> Any {
        let notify: @Sendable (SPUUpdater, NSKeyValueObservedChange<Bool>) -> Void = { _, _ in
            MainActor.assumeIsolated { change() }
        }
        return [
            observe(\.automaticallyChecksForUpdates, changeHandler: notify),
            observe(\.automaticallyDownloadsUpdates, changeHandler: notify),
            observe(\.allowsAutomaticUpdates, changeHandler: notify),
        ]
    }
}
