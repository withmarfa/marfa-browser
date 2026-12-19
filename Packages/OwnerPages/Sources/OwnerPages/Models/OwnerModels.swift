import Foundation

/// What the app lends the owner pages beyond the Marfa itself: where the types, the plugin list and the synced folders
/// come from, and where dismissals are kept.
struct OwnerSources: Sendable {
    let types: any OwnerTypeSource
    /// Reads how many items each type holds. `nil` leaves the counts off the type list.
    let counts: (any OwnerCountSource)?
    /// Reads a type's whole definition. `nil` while the package has no call for it, and changes to a definition are then not
    /// offered.
    let definitions: (any TypeDefinitionSource)?
    /// Reads the tags in use. `nil` leaves the Tags page empty.
    let tags: (any OwnerTagSource)?
    /// Reads items' titles for the Activity page. `nil` names each item there by its ID.
    let titles: (any OwnerTitleSource)?
    let plugins: any PluginCatalog
    let folders: any OwnerFolders
    /// The `app.<vendor>` namespace this app keeps for itself, which the type list leaves off.
    let ownVendor: String?

    init(
        types: any OwnerTypeSource, counts: (any OwnerCountSource)? = nil,
        definitions: (any TypeDefinitionSource)? = nil, tags: (any OwnerTagSource)? = nil,
        titles: (any OwnerTitleSource)? = nil, plugins: any PluginCatalog, folders: any OwnerFolders,
        ownVendor: String? = nil
    ) {
        self.types = types
        self.counts = counts
        self.definitions = definitions
        self.tags = tags
        self.titles = titles
        self.plugins = plugins
        self.folders = folders
        self.ownVendor = ownVendor
    }
}

/// Every model of Your Marfa for one open Marfa, made once so a page keeps its drafts while the owner moves between pages.
@MainActor
final class OwnerModels {
    let overview: OverviewModel
    let account: AccountModel
    let apps: AppsModel
    let keys: KeysModel
    let sources: SourcesModel
    let webhooks: WebhooksModel
    let types: TypesModel
    let tags: TagsModel
    let plugins: PluginsModel
    let connectors: ConnectorsModel
    let settings: SettingsModel
    let health: HealthModel
    let backups: BackupsModel
    let auditLog: AuditLogModel
    let fileStores: FileStoresModel
    let addresses: AddressesModel
    let cloudLink: CloudLinkModel
    let folders: FoldersModel

    init(
        context: OwnerContext, sources lent: OwnerSources, dismissals: any AttentionDismissals = MemoryDismissals()
    ) {
        overview = OverviewModel(context: context, dismissals: dismissals)
        keys = KeysModel(context: context)
        account = AccountModel(context: context, keys: keys)
        apps = AppsModel(context: context, account: account)
        sources = SourcesModel(context: context)
        webhooks = WebhooksModel(context: context)
        types = TypesModel(
            context: context, source: lent.types, itemCounts: lent.counts, definitions: lent.definitions,
            ownVendor: lent.ownVendor)
        tags = TagsModel(context: context, source: lent.tags)
        plugins = PluginsModel(context: context, catalog: lent.plugins)
        connectors = ConnectorsModel(context: context)
        settings = SettingsModel(context: context)
        health = HealthModel(context: context)
        backups = BackupsModel(context: context)
        auditLog = AuditLogModel(context: context, titles: lent.titles)
        fileStores = FileStoresModel(context: context)
        addresses = AddressesModel(context: context)
        cloudLink = CloudLinkModel(context: context)
        folders = FoldersModel(context: context, source: lent.folders)
    }

    /// Registers every model that holds text the owner typed with the app's list of fields to save before it quits.
    ///
    /// A connector's page registers itself when ``ConnectorsModel/model(forPlugin:)`` makes it, and every page still open
    /// registers again here after ``unregisterDrafts()``. Registering again while registered does nothing.
    func registerDrafts() {
        for holder in draftHolders { holder.register() }
        for page in connectors.openPages { page.registerDrafts() }
    }

    /// Takes every model off the app's list, when the Marfa's pages go.
    ///
    /// Each draft is saved as they go. One that cannot be saved stays on the list and is reported, so a quit or a
    /// sign-out still asks about it, until the pages return and list it again. The task ends when every save has
    /// answered or the list's time limit has passed.
    @discardableResult
    func unregisterDrafts() -> Task<Void, Never> {
        let saves =
            draftHolders.compactMap { $0.unregister() } + connectors.openPages.compactMap { $0.unregisterDrafts() }
        return Task { for save in saves { await save.value } }
    }

    private var draftHolders: [(register: () -> Void, unregister: () -> Task<Void, Never>?)] {
        [
            (account.registerDrafts, account.unregisterDrafts), (keys.registerDrafts, keys.unregisterDrafts),
            (sources.registerDrafts, sources.unregisterDrafts), (webhooks.registerDrafts, webhooks.unregisterDrafts),
            (types.registerDrafts, types.unregisterDrafts), (settings.registerDrafts, settings.unregisterDrafts),
            (addresses.registerDrafts, addresses.unregisterDrafts),
            (connectors.registerDrafts, connectors.unregisterDrafts),
        ]
    }
}
