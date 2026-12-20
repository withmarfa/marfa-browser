import BrowserCore
import Marfa
import MarfaAPI

/// What a connector still needs of the owner on the Marfa: the required settings left empty, by label, and whether its
/// service needs a sign-in.
struct ConnectorGaps: Hashable, Sendable {
    let missing: [String]
    let needsSignIn: Bool

    static let none = ConnectorGaps(missing: [], needsSignIn: false)

    /// The gaps `settings` and `signIn` show, but for the settings in `filled`, which something other than the owner
    /// fills; a connector whose service declares no sign-in has no status to read.
    static func of(settings: ConnectorSettings?, signIn: ConnectorSignInStatus?, leavingOut filled: Set<String> = [])
        -> ConnectorGaps
    {
        let labels = Dictionary((settings?.settings ?? []).map { ($0.name, $0.label) }) { first, _ in first }
        let missing = (settings?.missing ?? []).filter { !filled.contains($0) }.map { labels[$0] ?? $0 }
        guard let signIn else { return ConnectorGaps(missing: missing, needsSignIn: false) }
        return ConnectorGaps(missing: missing, needsSignIn: signIn.state != .signedIn || signIn.refusedReason != nil)
    }
}

/// The one thing a plugin needs next before its connector runs, in the order the plugin's page meets them: where it
/// runs, what this Mac needs, its settings, its sign-in, then a problem its connector reports.
enum PluginNeeds {
    /// The line that names what `plugin` needs next, or `nil` when it needs nothing.
    ///
    /// - Parameters:
    ///   - plugin: The installed plugin.
    ///   - needs: What each helper on this Mac says the plugin needs of it.
    ///   - gaps: What its connector needs on the Marfa.
    ///   - problem: The first problem its connector reports, or `nil`.
    static func next(for plugin: Plugin, onThisMac needs: [ThisMacNeed], gaps: ConnectorGaps, problem: String?)
        -> String?
    {
        guard plugin.connector != nil else { return nil }
        if plugin.connectorHost == nil {
            return needs.first { $0.step == .whereItRuns }?.words ?? Words.nextChooseHost.string
        }
        if let need = needs.min(by: { $0.step < $1.step }) { return need.words }
        if let only = gaps.missing.first {
            return gaps.missing.count == 1 ? Words.nextFillIn(only) : Words.nextFillInRequired.string
        }
        if gaps.needsSignIn { return Words.nextSignIn(plugin.connector?.sourceName ?? plugin.title) }
        return problem
    }

    /// Whether meeting the connector's last need should ask it to run once: it needed something a moment ago and needs
    /// nothing now, and it has never run, is not paused and has not been asked already.
    static func asksFirstRun(needed earlier: String?, needs now: String?, control: ConnectorControl?, hasRun: Bool)
        -> Bool
    {
        guard earlier != nil, now == nil, let control, !hasRun else { return false }
        return !control.isPaused && control.runRequestedAt == nil
    }
}
