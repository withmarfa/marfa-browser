/// What the settings window needs of the app's updater.
///
/// The app makes an updater only for a build that carries a feed and a key, and gives the window nothing otherwise, so
/// the window shows no update controls.
@MainActor
public protocol UpdateControl: AnyObject {
    /// Whether a check may start now, which is not so while one runs.
    var canCheckForUpdates: Bool { get }
    /// The version the last check found, if it found one.
    var availableVersion: String? { get }
    /// Whether the updater looks for new versions by itself and downloads them to install when the app quits.
    var updatesAutomatically: Bool { get set }
    /// Whether the person is offered beta versions as well as releases.
    var betaVersions: Bool { get set }
    /// Asks the feed now and shows the answer.
    func checkForUpdates()
}
