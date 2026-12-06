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
public enum OwnerPage: String, CaseIterable, Hashable, Sendable {
    case account, passkeys, browsers, apps, keys, sources, types, links, plugins, connectors, webhooks
    case backups, housekeeping, limits, fileStorage, network, monitoring, activity, folders, trash

    /// The permissions of which any one opens the page.
    ///
    /// Empty when the page opens for every sign-in.
    public var permissions: [InstancePermission] {
        switch self {
        case .housekeeping: [.instanceRead]
        case .limits: [.instanceRead, .configManage]
        case .fileStorage: [.blobsManage, .instanceRead]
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
    public var lockedLine: String {
        switch self {
        case .passkeys: String(localized: "The app isn’t allowed to manage your passkeys.", bundle: .module)
        case .browsers: String(localized: "The app isn’t allowed to manage your browser sign-ins.", bundle: .module)
        case .apps: String(localized: "The app isn’t allowed to list, narrow or disconnect apps.", bundle: .module)
        case .types:
            String(localized: "The app isn’t allowed to change types, their icons, words or fields.", bundle: .module)
        case .links: String(localized: "The app isn’t allowed to change link types.", bundle: .module)
        case .plugins: String(localized: "The app isn’t allowed to install, update or remove plugins.", bundle: .module)
        case .sources: String(localized: "The app isn’t allowed to rename or mark sources.", bundle: .module)
        case .network:
            String(localized: "The app isn’t allowed to see or change the server’s addresses.", bundle: .module)
        case .fileStorage:
            String(localized: "The app isn’t allowed to see or change how the server keeps files.", bundle: .module)
        case .connectors:
            String(localized: "The app isn’t allowed to see, pause, run or set up connectors.", bundle: .module)
        case .webhooks:
            String(localized: "The app isn’t allowed to list, make, change or remove webhooks.", bundle: .module)
        case .backups: String(localized: "The app isn’t allowed to see, take or restore backups.", bundle: .module)
        case .housekeeping:
            String(localized: "The app isn’t allowed to read the jobs the server runs by itself.", bundle: .module)
        case .monitoring:
            String(localized: "The app isn’t allowed to see or change how the server is monitored.", bundle: .module)
        case .limits: String(localized: "The app isn’t allowed to see or change the server’s limits.", bundle: .module)
        case .activity: String(localized: "The app isn’t allowed to read the audit log.", bundle: .module)
        case .account, .keys, .folders, .trash: ""
        }
    }

    /// The permission the owner can allow to open the page, or `nil` when the credential holds one of them or does not say.
    public func missingPermission(in grants: any OwnerGrants) -> InstancePermission? {
        guard let first = permissions.first else { return nil }
        let answers = permissions.map { grants.grants($0) }
        return answers.contains(where: { $0 != false }) ? nil : first
    }
}

/// What a page of Your Marfa shows in place of itself, or that it may show itself.
public enum OwnerPageAccess: Hashable, Sendable {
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
    public static func of(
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
    public func line(for page: OwnerPage, serverName: String, now: Date = .now, calendar: Calendar = .current) -> String
    {
        switch self {
        case .opening: String(localized: "Opening your Marfa.", bundle: .module)
        case .noMarfa: String(localized: "Connect to a Marfa to see this page.", bundle: .module)
        case .signedOut:
            String(localized: "\(serverName) ended the app’s sign-in. Sign in again to go on.", bundle: .module)
        case .notAnswering(let lastAnswered): Self.notAnswering(lastAnswered, now: now, calendar: calendar)
        case .needsPermission: page.lockedLine
        case .open: ""
        }
    }

    static func notAnswering(_ lastAnswered: Date?, now: Date, calendar: Calendar) -> String {
        guard let lastAnswered else { return String(localized: "The app keeps trying.", bundle: .module) }
        let time = lastAnswered.formatted(.dateTime.hour().minute())
        if calendar.isDate(lastAnswered, inSameDayAs: now) {
            return String(localized: "Last answered today, \(time). The app keeps trying.", bundle: .module)
        }
        let day = lastAnswered.formatted(.dateTime.day().month(.wide))
        return String(localized: "Last answered \(day), \(time). The app keeps trying.", bundle: .module)
    }
}
