import AuthenticationServices
import BrowserCore
import Foundation
import Marfa
import MarfaAPI
import MarfaTypes
import Observation
import SwiftUI

/// What the app shows of its sync with the owner's Marfa, which the Overview's Sync part reads and changes.
@MainActor
public protocol OwnerSync: AnyObject, Observable {
    /// Where the connection to the Marfa stands.
    var state: OwnerConnection { get }
    /// When the copy last caught up with the Marfa, or `nil` when it never has.
    var lastCaughtUp: Date? { get }
    /// How many changes have not been sent yet.
    var unsentCount: Int { get }
    /// Sends what is waiting, then asks the Marfa for what changed.
    func catchUpNow() async
}

/// What the sign-in holds, as the connection reads it: `nil` where the sign-in does not say.
struct LentGrants: OwnerGrants, Hashable {
    let held: Set<InstancePermission>?
    let scopes: Set<String>?

    func grants(_ permission: InstancePermission) -> Bool? { held.map { $0.contains(permission) } }
    func holds(scope: String) -> Bool? { scopes.map { $0.contains(scope) } }
}

/// The item types of the copy, read from it each time they are asked for.
struct CopyTypes: OwnerTypeSource {
    let read: @Sendable () async throws -> [ItemType]

    func itemTypes() async throws -> [ItemType] { try await read() }
}

/// The plugins the published index lists.
struct PublishedPlugins: PluginCatalog {
    func index() async throws(PluginReleaseError) -> [PluginIndexEntry] {
        try await PluginRelease().index()
    }

    func bundle(for entry: PluginIndexEntry) async throws(PluginReleaseError) -> ReleasedPlugin {
        try await PluginRelease().bundle(for: entry)
    }
}

/// Where the Plugins section is: its list, the published plugins, or one plugin's page.
enum PluginsPlace: Hashable, Sendable {
    case list
    case browse
    case plugin(String)
}

/// The permissions a page asked for that the owner has not yet allowed.
@MainActor @Observable
final class PermissionAsks {
    private(set) var permissions: Set<InstancePermission> = []

    func ask(_ asked: Set<InstancePermission>) { permissions.formUnion(asked) }
    func clear() { permissions = [] }
}

/// The Your Marfa pages of one open Marfa: their models, and the page each section shows.
///
/// The app makes one for each copy it opens and closes it when the copy goes, so a page keeps its drafts while the owner
/// moves between pages. A section with no page yet shows its placeholder.
@MainActor @Observable
public final class OwnerSurface {
    let models: OwnerModels
    let sync: any OwnerSync
    let navigation: NavigationHub
    let asks: PermissionAsks
    /// What the sign-in holds, which ``renew(server:held:scopes:)`` changes when the owner allows more.
    private(set) var grants: LentGrants
    @ObservationIgnored private let lease: OwnerLease
    /// The host of the Marfa's address, which a page names in its words.
    let instanceHost: String
    @ObservationIgnored private let signOutAction: @MainActor () async -> Void
    @ObservationIgnored private let signInAgainAction: @MainActor (WebAuthenticationSession) async -> Void
    /// Whether the copy was connected when its connection was last noted, so a connect is told from a change that keeps it.
    @ObservationIgnored private var wasConnected = false
    /// How many times the copy has connected since the surface was made.
    @ObservationIgnored private var connections = 0
    /// The connection the types and tags were last read on, so they are read once for each.
    @ObservationIgnored private var copyCountedOn: Int?
    /// The latest read of the section counts, which the next one waits for.
    @ObservationIgnored private var countRead: Task<Void, Never>?
    /// Where the Plugins section is, kept while the owner visits other sections.
    var pluginsPlace: PluginsPlace = .list
    /// What the owner typed to search the published plugins, kept while they open one and come back.
    var pluginSearch = ""

    /// - Parameters:
    ///   - server: The Marfa the pages call.
    ///   - held: The owner permissions the sign-in holds, or `nil` when it does not say.
    ///   - scopes: The access scopes the sign-in holds, or `nil` when it does not say.
    ///   - instanceID: The Marfa the pages were shown for; a write is refused when another Marfa answers.
    ///   - clientID: The OAuth client of the app's sign-in, or `nil` for a key.
    ///   - instanceHost: The host of the Marfa's address.
    ///   - unsaved: The app's list of text fields to save before it quits or signs out.
    ///   - navigation: Where a page's button goes, such as Show Storage.
    ///   - sync: How the copy's sync stands.
    ///   - types: Reads the copy's item types.
    ///   - typeCounts: Reads how many items of each type the copy holds, in every state or only those listed.
    ///   - tags: Reads the tags in use and how many items carry each.
    ///   - itemTitles: Reads the titles of the items with these IDs, the Bin's included; an item the copy does not hold
    ///     is left out.
    ///   - folders: The folders this Mac keeps in step with the Marfa.
    ///   - signOut: Signs out as the app's Sign Out does, asking first about changes waiting to send.
    ///   - signInAgain: Signs in again through the session, so the owner can allow more.
    public convenience init(
        server: Server, held: Set<InstancePermission>?, scopes: Set<String>?, instanceID: String?, clientID: String?,
        instanceHost: String, unsaved: UnsavedText?, navigation: NavigationHub, sync: any OwnerSync,
        types: @escaping @Sendable () async throws -> [ItemType],
        typeCounts: @escaping @Sendable (_ everyState: Bool) async throws -> [String: Int],
        tags: @escaping @Sendable () async throws -> TagReading,
        itemTitles: @escaping @Sendable ([String]) async throws -> [String: String], folders: any OwnerFolders,
        signOut: @escaping @MainActor () async -> Void,
        signInAgain: @escaping @MainActor (WebAuthenticationSession) async -> Void
    ) {
        self.init(
            server: server, held: held, scopes: scopes, instanceID: instanceID, clientID: clientID,
            instanceHost: instanceHost, unsaved: unsaved, navigation: navigation, sync: sync, types: types,
            typeCounts: typeCounts, tags: tags, itemTitles: itemTitles, plugins: PublishedPlugins(), folders: folders,
            signOut: signOut, signInAgain: signInAgain)
    }

    /// Makes the pages with the published plugins read from `plugins`, as a test gives them.
    init(
        server: Server, held: Set<InstancePermission>?, scopes: Set<String>?, instanceID: String?, clientID: String?,
        instanceHost: String, unsaved: UnsavedText?, navigation: NavigationHub, sync: any OwnerSync,
        types: @escaping @Sendable () async throws -> [ItemType],
        typeCounts: @escaping @Sendable (_ everyState: Bool) async throws -> [String: Int],
        tags: @escaping @Sendable () async throws -> TagReading,
        itemTitles: (@Sendable ([String]) async throws -> [String: String])? = nil, plugins: any PluginCatalog,
        folders: any OwnerFolders,
        signOut: @escaping @MainActor () async -> Void,
        signInAgain: @escaping @MainActor (WebAuthenticationSession) async -> Void
    ) {
        let asks = PermissionAsks()
        let grants = LentGrants(held: held, scopes: scopes)
        let lease = OwnerLease(server: server, grants: grants, clientID: clientID)
        self.asks = asks
        self.grants = grants
        self.lease = lease
        self.sync = sync
        self.navigation = navigation
        self.instanceHost = instanceHost
        signOutAction = signOut
        signInAgainAction = signInAgain
        models = OwnerModels(
            context: OwnerContext(
                lease: lease, instanceID: instanceID,
                allowMore: { permissions in asks.ask(permissions) }, unsaved: unsaved),
            sources: OwnerSources(
                types: CopyTypes(read: types), counts: CopyCounts(read: typeCounts),
                definitions: MarfaTypeDefinitions(), tags: CopyTags(read: tags),
                titles: itemTitles.map(CopyTitles.init(read:)),
                plugins: plugins, folders: folders))
        models.registerDrafts()
        wasConnected = sync.state == .connected
        followConnection()
        Task { await readSectionCounts() }
    }

    /// Takes the pages' drafts off the app's list as the copy goes.
    ///
    /// Each draft is saved as it goes, and one that cannot be saved stays on the list and is reported.
    @discardableResult
    public func close() -> Task<Void, Never> {
        models.unregisterDrafts()
    }

    /// The content of a section of Your Marfa: its page, or its placeholder while the page is not built.
    public func pane(for section: YourMarfaSection) -> AnyView {
        switch section {
        case .overview: AnyView(OverviewPage(surface: self))
        case .storage: AnyView(StoragePage(surface: self))
        case .you: AnyView(YouPage(surface: self))
        case .types: AnyView(TypesPage(surface: self))
        case .tags: AnyView(TagsPage(surface: self))
        case .plugins: AnyView(PluginsSection(surface: self))
        case .hosts: AnyView(HostsPage(surface: self))
        case .signIns: AnyView(SignInsPage(surface: self))
        case .apps: AnyView(AppsPage(surface: self))
        case .keys: AnyView(KeysPage(surface: self))
        case .jobs: AnyView(JobsPage(surface: self))
        case .activity: AnyView(ActivityPage(surface: self))
        case .settings: AnyView(SettingsPage(surface: self))
        case .folders: AnyView(FoldersPage(surface: self))
        case .webhooks: AnyView(WebhooksPage(surface: self))
        case .backups: AnyView(BackupsPage(surface: self))
        default: OwnerPages.placeholder(for: section)
        }
    }

    /// The counts the list of Your Marfa shows at the end of its rows: how many types, tags, plugins, hosts, sign-ins, apps,
    /// keys, folders and webhooks there are, once read, for each the signed-in owner may see.
    ///
    /// A count stays while the rows it counts are held, so a refresh that is under way does not blank it. A count of tags
    /// is left off while the copy is still filling, because the Marfa may hold more of them yet.
    public var sectionCounts: [YourMarfaSection: Int] {
        var counts: [YourMarfaSection: Int] = [:]
        if models.types.load == .loaded || !models.types.rows.isEmpty { counts[.types] = models.types.rows.count }
        if models.tags.load == .loaded || !models.tags.tags.isEmpty, !models.tags.isPartial {
            counts[.tags] = models.tags.tags.count
        }
        let account = models.account
        if account.canManageSignIns, account.signInsFailure == nil,
            account.load == .loaded || !account.signIns.isEmpty
        {
            counts[.signIns] = account.signIns.count
        }
        if models.apps.canManage, models.apps.load == .loaded || !models.apps.grants.isEmpty {
            counts[.apps] = models.apps.grants.count
        }
        if models.keys.canRevoke, models.keys.load == .loaded || !models.keys.keys.isEmpty {
            counts[.keys] = models.keys.keys.count
        }
        if models.plugins.load == .loaded || !models.plugins.installed.isEmpty {
            counts[.plugins] = models.plugins.installed.count
        }
        if models.connectors.load == .loaded || !models.connectors.hosts.isEmpty {
            counts[.hosts] = models.connectors.hosts.count
        }
        if models.folders.load == .loaded || !models.folders.folders.isEmpty {
            counts[.folders] = models.folders.folders.count
        }
        if models.webhooks.load == .loaded || !models.webhooks.webhooks.isEmpty {
            counts[.webhooks] = models.webhooks.webhooks.count
        }
        return counts
    }

    /// Reads what the section list counts, so the counts show before a page opens: the sign-in, apps and keys where the
    /// owner may see them, the types and tags once the copy is connected, and the installed plugins, the hosts and the
    /// webhooks, which the Marfa answers for itself.
    ///
    /// The plugins, hosts and webhooks are read again after a read that failed, so counts missed while offline show once the copy
    /// connects. One read runs at a time, after those asked for before it, and the types and tags are read once for each
    /// time the copy connects, even when it connects while a read waits on the Marfa.
    func readSectionCounts() async {
        let earlier = countRead
        let read = Task { [weak self] in
            await earlier?.value
            await self?.readSectionCountsInTurn()
        }
        countRead = read
        await read.value
    }

    private func readSectionCountsInTurn() async {
        await models.account.reload()
        await models.apps.reload()
        await models.keys.reload()
        noteConnection()
        if sync.state == .connected, copyCountedOn != connections {
            copyCountedOn = connections
            await models.types.reload()
            await models.tags.reload()
        }
        if Self.needsCountRead(models.plugins.load) { await models.plugins.refreshInstalled() }
        if models.connectors.canManage, Self.needsCountRead(models.connectors.load) {
            await models.connectors.reloadHosts()
        }
        if Self.needsCountRead(models.folders.load) { await models.folders.reload() }
        if models.webhooks.canManage, Self.needsCountRead(models.webhooks.load) { await models.webhooks.reload() }
    }

    private static func needsCountRead(_ load: OwnerLoad) -> Bool {
        switch load {
        case .notLoaded, .failed: true
        case .loading, .loaded: false
        }
    }

    /// Reads the section counts when the copy goes from not connected to connected.
    ///
    /// A copy that connects after it opens is counted. A change that keeps the copy connected, or takes it away, reads nothing.
    private func followConnection() {
        withObservationTracking {
            _ = sync.state
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.followConnection()
                await self.connectionChanged()
            }
        }
    }

    /// Reads the counts when the copy has just connected.
    private func connectionChanged() async {
        if noteConnection() { await readSectionCounts() }
    }

    /// Notes the copy's connection, and answers whether it has just connected.
    @discardableResult
    private func noteConnection() -> Bool {
        let connected = sync.state == .connected
        defer { wasConnected = connected }
        guard connected, !wasConnected else { return false }
        connections += 1
        return true
    }

    /// Whether a page's access lets it show its content, and its write controls act now.
    func access(_ page: OwnerPage) -> OwnerPageAccess {
        OwnerPageAccess.of(page, connection: sync.state, grants: grants)
    }

    /// Signs out as the app's own Sign Out does.
    func signOut() async {
        await signOutAction()
    }

    /// Lends the pages the credential, client and grants of the sign-in the owner has just made.
    ///
    /// The pages read what the sign-in allows. A page whose grants change reads again (see ``OwnerPageView``).
    public func renew(server: Server, held: Set<InstancePermission>?, scopes: Set<String>?, clientID: String?) {
        let grants = LentGrants(held: held, scopes: scopes)
        lease.server = server
        lease.grants = grants
        lease.clientID = clientID
        self.grants = grants
        copyCountedOn = nil
        Task { await readSectionCounts() }
    }

    /// Signs in again through `session`, so the owner can allow what the pages asked for, then clears the asks.
    func signInAgain(using session: WebAuthenticationSession) async {
        await signInAgainAction(session)
        asks.clear()
    }
}
