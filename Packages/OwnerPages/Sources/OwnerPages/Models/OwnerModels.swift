import Foundation

/// What the app lends the owner pages beyond the Marfa itself: where the types, the plugin list and the synced folders
/// come from, and where dismissals are kept.
public struct OwnerSources: Sendable {
    public let types: any OwnerTypeSource
    /// Reads a type's whole definition. `nil` while the package has no call for it, and changes to a definition are then not
    /// offered.
    public let definitions: (any TypeDefinitionSource)?
    public let plugins: any PluginCatalog
    public let folders: any OwnerFolders
    /// The `app.<vendor>` namespace this app keeps for itself, which the type list leaves off.
    public let ownVendor: String?

    public init(
        types: any OwnerTypeSource, definitions: (any TypeDefinitionSource)? = nil, plugins: any PluginCatalog,
        folders: any OwnerFolders, ownVendor: String? = nil
    ) {
        self.types = types
        self.definitions = definitions
        self.plugins = plugins
        self.folders = folders
        self.ownVendor = ownVendor
    }
}

/// Every model of Your Marfa for one open Marfa, made once so a page keeps its drafts while the owner moves between pages.
@MainActor
public final class OwnerModels {
    public let context: OwnerContext
    public let overview: OverviewModel
    public let account: AccountModel
    public let apps: AppsModel
    public let keys: KeysModel
    public let sources: SourcesModel
    public let webhooks: WebhooksModel
    public let types: TypesModel
    public let plugins: PluginsModel
    public let connectors: ConnectorsModel
    public let settings: SettingsModel
    public let health: HealthModel
    public let backups: BackupsModel
    public let auditLog: AuditLogModel
    public let fileStores: FileStoresModel
    public let addresses: AddressesModel
    public let cloudLink: CloudLinkModel
    public let folders: FoldersModel
    public let thisMac: ThisMacModel

    public init(
        context: OwnerContext, sources lent: OwnerSources, dismissals: any AttentionDismissals = MemoryDismissals()
    ) {
        self.context = context
        overview = OverviewModel(context: context, dismissals: dismissals)
        account = AccountModel(context: context)
        apps = AppsModel(context: context)
        keys = KeysModel(context: context)
        sources = SourcesModel(context: context)
        webhooks = WebhooksModel(context: context)
        types = TypesModel(
            context: context, source: lent.types, definitions: lent.definitions, ownVendor: lent.ownVendor)
        plugins = PluginsModel(context: context, catalog: lent.plugins)
        connectors = ConnectorsModel(context: context)
        settings = SettingsModel(context: context)
        health = HealthModel(context: context)
        backups = BackupsModel(context: context)
        auditLog = AuditLogModel(context: context)
        fileStores = FileStoresModel(context: context)
        addresses = AddressesModel(context: context)
        cloudLink = CloudLinkModel(context: context)
        folders = FoldersModel(context: context, source: lent.folders)
        thisMac = ThisMacModel()
    }

    /// Registers every model that holds text the owner typed with the app's list of fields to save before it quits.
    ///
    /// A connector's page registers itself when ``ConnectorsModel/model(forPlugin:)`` makes it, and every page still open
    /// registers again here after ``unregisterDrafts()``. Registering again while registered does nothing.
    public func registerDrafts() {
        for holder in draftHolders { holder.register() }
        for page in connectors.openPages { page.registerDrafts() }
    }

    /// Takes every model off the app's list, when the Marfa's pages go.
    ///
    /// Each draft is saved as they go. One that cannot be saved stays on the list and is reported, so a quit or a
    /// sign-out still asks about it, until the pages return and list it again. The task ends when every save has
    /// answered or the list's time limit has passed.
    @discardableResult
    public func unregisterDrafts() -> Task<Void, Never> {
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
        ]
    }
}
