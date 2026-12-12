import Foundation
import Marfa

/// Where the app's connection to the Marfa stands, as a page of Your Marfa needs to know it.
public enum OwnerConnection: Hashable, Sendable {
    /// The Marfa is being opened.
    case opening
    /// No Marfa is open.
    case notConnected
    /// The Marfa ended the app's sign-in.
    case signedOut
    /// The Marfa is not answering. `lastAnswered` is when it last did, where that is known.
    case notAnswering(lastAnswered: Date?)
    /// The Marfa answers.
    case connected
}

/// A page of Your Marfa that is gated by what the credential may do.
enum OwnerPage: String, CaseIterable, Hashable, Sendable {
    case account, passkeys, browsers, apps, keys, sources, types, links, plugins, connectors, webhooks
    case backups, housekeeping, limits, fileStorage, network, monitoring, activity, folders, trash

    /// The permissions of which any one opens the page.
    ///
    /// Empty when the page opens for every sign-in.
    var permissions: [InstancePermission] {
        switch self {
        case .housekeeping: [.instanceRead]
        case .limits: [.instanceRead, .configManage]
        case .fileStorage: [.instanceRead]
        case .passkeys, .browsers: [.signInsManage]
        case .backups: [.backupsManage]
        case .network, .monitoring: [.configManage]
        case .apps: [.grantsManage]
        case .sources: [.keysManage]
        case .types, .links, .plugins: [.schemaWrite]
        case .connectors: [.connectorsManage]
        case .webhooks: [.webhooksManage]
        case .activity: [.auditRead]
        case .account, .keys, .folders, .trash: []
        }
    }

    /// What the app may not do on the page without the permission, to follow "The app isn’t allowed to".
    var lockedLine: String {
        switch self {
        case .passkeys: Words.lockedPasskeys.string
        case .browsers: Words.lockedBrowsers.string
        case .apps: Words.lockedApps.string
        case .types:
            Words.lockedTypes.string
        case .links: Words.lockedLinks.string
        case .plugins: Words.lockedPlugins.string
        case .sources: Words.lockedSources.string
        case .network:
            Words.lockedNetwork.string
        case .fileStorage:
            Words.lockedFileStorage.string
        case .connectors:
            Words.lockedConnectors.string
        case .webhooks:
            Words.lockedWebhooks.string
        case .backups: Words.lockedBackups.string
        case .housekeeping:
            Words.lockedHousekeeping.string
        case .monitoring:
            Words.lockedMonitoring.string
        case .limits: Words.lockedLimits.string
        case .activity: Words.lockedActivity.string
        case .account, .keys, .folders, .trash: ""
        }
    }

    /// The permission the owner can allow to open the page, or `nil` when the credential holds one of them or does not say.
    func missingPermission(in grants: any OwnerGrants) -> InstancePermission? {
        guard let first = permissions.first else { return nil }
        let answers = permissions.map { grants.grants($0) }
        return answers.contains(where: { $0 != false }) ? nil : first
    }
}

/// What a page of Your Marfa shows in place of itself, or that it may show itself.
enum OwnerPageAccess: Hashable, Sendable {
    case opening
    /// No Marfa is open: the owner connects one first.
    case noMarfa
    /// The Marfa ended the sign-in: the owner signs in again.
    case signedOut
    /// The Marfa is not answering: the owner tries again.
    case notAnswering(lastAnswered: Date?)
    /// The owner did not approve a permission the page needs: the owner can sign in again to allow it.
    case needsPermission(InstancePermission)
    /// The page shows its content.
    case open

    /// Decides what `page` shows.
    ///
    /// A page never falls back to something of its own when it cannot open.
    static func of(
        _ page: OwnerPage, connection: OwnerConnection, grants: any OwnerGrants
    ) -> OwnerPageAccess {
        switch connection {
        case .opening: .opening
        case .notConnected: .noMarfa
        case .signedOut: .signedOut
        case .notAnswering(let lastAnswered): .notAnswering(lastAnswered: lastAnswered)
        case .connected: page.missingPermission(in: grants).map(OwnerPageAccess.needsPermission) ?? .open
        }
    }

    /// The words under the title of the state, in the owner's terms.
    func line(for page: OwnerPage, serverName: String, now: Date = .now, calendar: Calendar = .current) -> String {
        switch self {
        case .opening: Words.stateOpening.string
        case .noMarfa: Words.stateNoMarfa.string
        case .signedOut:
            Words.stateSignedOut(serverName)
        case .notAnswering(let lastAnswered): Self.notAnswering(lastAnswered, now: now, calendar: calendar)
        case .needsPermission: page.lockedLine
        case .open: ""
        }
    }

    static func notAnswering(_ lastAnswered: Date?, now: Date, calendar: Calendar) -> String {
        guard let lastAnswered else { return Words.stateNotAnswering.string }
        if calendar.isDate(lastAnswered, inSameDayAs: now) {
            return Words.stateLastAnsweredToday(at: lastAnswered)
        }
        return Words.stateLastAnswered(on: lastAnswered)
    }
}
