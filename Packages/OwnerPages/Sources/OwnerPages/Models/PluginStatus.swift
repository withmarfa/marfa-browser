import BrowserDesign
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
    /// A connector that needs nothing and has not run yet, as the list says it.
    case notRunYet
    /// A connector that needs nothing and has not run yet, as its page says it.
    case waiting
    /// A connector the owner asked to run, on its page until that run is reported.
    case askedToRun
    /// A connector the owner paused.
    case paused
    /// A connector that needs the owner before it runs, as its next step says.
    case needsYou
    /// A connector whose last run failed.
    case failed
    /// A later version this Marfa can take is published.
    case updateAvailable

    /// How `plugin` stands, from its connector's registration and controls, whether it needs the owner before it runs
    /// (``PluginNeeds``), and whether an update is published.
    ///
    /// A failure and what needs the owner come before an update, so an update never hides them. On its page, a run the
    /// owner asked for shows until it is reported, and a connector that never ran waits for its first.
    static func of(
        _ plugin: Plugin, registration: Connector?, control: ConnectorControl?, needsOwner: Bool, hasUpdate: Bool,
        onPage: Bool = false
    ) -> PluginStatus {
        guard plugin.connector != nil else { return hasUpdate ? .updateAvailable : .types(plugin.types.count) }
        let paused = control?.isPaused == true
        let ran = registration?.lastRun != nil
        if onPage, !needsOwner, !paused, control?.runRequestedAt != nil { return ran ? .askedToRun : .waiting }
        if registration?.lastRun?.outcome == .failed { return .failed }
        if needsOwner { return .needsYou }
        if paused { return .paused }
        if !ran { return onPage ? .waiting : .notRunYet }
        return hasUpdate ? .updateAvailable : .active
    }

    /// The words the status shows.
    var words: String {
        switch self {
        case .types(let count): count == 1 ? Words.pluginTypeOne.string : Words.typeCount(count)
        case .active: Words.pluginActive.string
        case .notRunYet: Words.pluginNotRunYet.string
        case .waiting: Words.pluginWaiting.string
        case .askedToRun: Words.pluginAskedToRun.string
        case .paused: Words.pluginPaused.string
        case .needsYou: Words.pluginNeedsYou.string
        case .failed: Words.pluginFailed.string
        case .updateAvailable: Words.pluginUpdateAvailable.string
        }
    }

    /// How the status is drawn: with a dot when it needs the owner, working while the connector's first run or a run
    /// asked for is awaited, and quiet otherwise.
    var tone: RowStatusTone {
        switch self {
        case .failed, .needsYou: .needsYou
        case .waiting, .askedToRun: .working
        case .types, .active, .notRunYet, .paused, .updateAvailable: .quiet
        }
    }
}

/// The line under a plugin's name: what it is, its version, and where it runs or the version it can update to.
enum PluginDetail {
    /// "Connector. Version 0.4.2. It runs on Mac mini.", or "Type family. Version 0.0.14.".
    ///
    /// - Parameters:
    ///   - plugin: The installed plugin.
    ///   - hostName: The name of the host its connector runs on, or `nil` while it is not known.
    ///   - onThisMac: Whether that host is this Mac's.
    ///   - update: The later version published, or `nil`.
    static func line(for plugin: Plugin, hostName: String?, onThisMac: Bool = false, update: PluginVersion?) -> String {
        let version = plugin.version.description
        var line = plugin.connector == nil ? Words.detailTypeFamily(version) : Words.detailConnector(version)
        if let update {
            line += " " + Words.updateAvailable(update.description)
        } else if plugin.connector != nil {
            if plugin.connectorHost == nil {
                line += " " + Words.pluginRunsOnNoHost.string
            } else if onThisMac {
                line += " " + Words.pluginRunsOnThisMac.string
            } else if let hostName {
                line += " " + Words.runsOnHost(hostName)
            }
        }
        return line
    }
}
