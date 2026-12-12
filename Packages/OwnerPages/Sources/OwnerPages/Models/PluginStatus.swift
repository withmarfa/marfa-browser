import Foundation
import Marfa
import MarfaAPI

/// How an installed plugin stands, as its row and its page say it.
///
/// Only what needs the owner, and a failure, is drawn with a dot. A good state is plain words.
enum PluginStatus: Hashable, Sendable {
    /// A type family: how many types it installed.
    case types(Int)
    /// A connector that runs as it should.
    case active
    /// A connector the owner paused.
    case paused
    /// A connector that needs the owner before it runs: it runs on no host, or it reports a problem.
    case needsYou
    /// A connector whose last run failed.
    case failed
    /// A later version this Marfa can take is published.
    case updateAvailable

    /// How `plugin` stands, from its connector's registration and controls, and whether an update is published.
    ///
    /// A failure and what needs the owner come before an update, so an update never hides them.
    static func of(
        _ plugin: Plugin, registration: Connector?, control: ConnectorControl?, hasUpdate: Bool
    ) -> PluginStatus {
        guard plugin.connector != nil else { return hasUpdate ? .updateAvailable : .types(plugin.types.count) }
        if registration?.lastRun?.outcome == .failed { return .failed }
        if plugin.connectorHost == nil || !(registration?.problems.isEmpty ?? true) { return .needsYou }
        if control?.isPaused == true { return .paused }
        return hasUpdate ? .updateAvailable : .active
    }

    /// The words the status shows.
    var words: String {
        switch self {
        case .types(let count): count == 1 ? Words.pluginTypeOne.string : Words.typeCount(count)
        case .active: Words.pluginActive.string
        case .paused: Words.pluginPaused.string
        case .needsYou: Words.pluginNeedsYou.string
        case .failed: Words.pluginFailed.string
        case .updateAvailable: Words.pluginUpdateAvailable.string
        }
    }

    /// Whether the status takes a dot: a failure, or something that needs the owner.
    var needsOwner: Bool { self == .failed || self == .needsYou }
}

/// The line under a plugin's name: what it is, its version, and where it runs or the version it can update to.
enum PluginDetail {
    /// "Connector. Version 0.4.2. It runs on Mac mini.", or "Type family. Version 0.0.14.".
    ///
    /// - Parameters:
    ///   - plugin: The installed plugin.
    ///   - hostName: The name of the host its connector runs on, or `nil` while it is not known.
    ///   - update: The later version published, or `nil`.
    static func line(for plugin: Plugin, hostName: String?, update: PluginVersion?) -> String {
        let version = plugin.version.description
        var line = plugin.connector == nil ? Words.detailTypeFamily(version) : Words.detailConnector(version)
        if let update {
            line += " " + Words.updateAvailable(update.description)
        } else if plugin.connector != nil {
            if plugin.connectorHost == nil {
                line += " " + Words.pluginRunsOnNoHost.string
            } else if let hostName {
                line += " " + Words.runsOnHost(hostName)
            }
        }
        return line
    }
}
