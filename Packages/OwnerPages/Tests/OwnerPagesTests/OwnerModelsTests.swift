import BrowserCore
import Foundation
import Marfa
import MarfaAPI
import Synchronization
import Testing

@testable import OwnerPages

private struct NoTypes: OwnerTypeSource {
    func itemTypes() async throws -> [ItemType] {
        throw MarfaError.forbidden(code: "forbidden", message: "no", server: nil)
    }
}

private struct NoCatalog: PluginCatalog {
    func index() async throws(PluginReleaseError) -> [PluginIndexEntry] { [] }
    func bundle(for entry: PluginIndexEntry) async throws(PluginReleaseError) -> ReleasedPlugin {
        throw .addressUnreadable
    }
}

private struct NoFolders: OwnerFolders {
    func list() async throws -> [ListedFolder] { [] }
    func pause(_ directory: URL) async throws -> Bool { false }
    func resume(_ directory: URL) async throws -> Bool { false }
    func remove(_ directory: URL) async throws -> FolderRemoval { throw MarfaError.invalid(message: "none") }
    func revoke(folder id: String) async throws {}
}

private actor Asked {
    private(set) var all: [Set<InstancePermission>] = []
    func add(_ permissions: Set<InstancePermission>) { all.append(permissions) }
}

@Suite(.timeLimit(.minutes(1)))
@MainActor
struct OwnerModelsTests {
    private func models(
        _ scripted: ScriptedMarfa, asked: Asked = Asked(), unsaved: UnsavedText? = nil
    ) throws -> OwnerModels {
        OwnerModels(
            context: OwnerContext(
                server: try scripted.server(), grants: UnknownGrants(), allowMore: { await asked.add($0) },
                unsaved: unsaved),
            sources: OwnerSources(types: NoTypes(), plugins: NoCatalog(), folders: NoFolders()))
    }

    @Test func noPageLoadOffersASignInSheet() async throws {
        let scripted = try await ScriptedMarfa.start { _ in
            .refusal(403, "forbidden", "needs more", details: #"{"required_scope":"config.manage"}"#)
        }
        defer { scripted.stop() }
        let asked = Asked()
        let models = try models(scripted, asked: asked)

        await models.overview.reload()
        await models.account.reload()
        await models.apps.reload()
        await models.keys.reload()
        await models.sources.reload()
        await models.webhooks.reload()
        await models.types.reload()
        await models.plugins.reload()
        await models.connectors.reload()
        await models.settings.reload()
        await models.health.reload()
        await models.backups.reload()
        await models.auditLog.reload()
        await models.fileStores.reload()
        await models.addresses.reload()
        await models.cloudLink.reload()
        await models.folders.reload()

        #expect(scripted.requests.count > 10)
        #expect(await asked.all.isEmpty)
        #expect(models.settings.load.failure?.offersSignIn == true)
    }

    @Test func everyDraftIsRegisteredOnceAndLetGo() async throws {
        let scripted = try await ScriptedMarfa.start { _ in .refusal(404, "not_found") }
        defer { scripted.stop() }
        let unsaved = UnsavedText()
        let models = try models(scripted, unsaved: unsaved)

        models.registerDrafts()
        let registered = unsaved.count
        models.registerDrafts()

        #expect(registered == 7)
        #expect(unsaved.count == registered)
        await models.unregisterDrafts().value
        #expect(unsaved.count == 0, "Nothing was typed, so nothing stays.")
    }

    @Test func anOpenConnectorPageIsRegisteredAgainWhenYourMarfaReopens() async throws {
        let scripted = try await ScriptedMarfa.start { _ in .refusal(404, "not_found") }
        defer { scripted.stop() }
        let unsaved = UnsavedText()
        let models = try models(scripted, unsaved: unsaved)
        models.registerDrafts()
        let connector = models.connectors.model(forPlugin: "github")
        connector.draft.values["owner"] = "withmarfa"
        #expect(unsaved.count == 8)

        models.unregisterDrafts()
        models.registerDrafts()

        #expect(unsaved.count == 8)
    }
}
