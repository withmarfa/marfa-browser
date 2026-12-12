import Foundation
import Marfa
import MarfaAPI
import Testing

@testable import OwnerPages

/// The Webhooks and Backups pages' models against a test Marfa.
///
/// They run only when `MARFA_API_URL` and `MARFA_API_KEY` name a test instance and `MARFA_LIVE_DELETES` equals
/// `MARFA_API_URL`. The webhook test makes a webhook to an address that cannot answer, and the model deletes it; the
/// test deletes it too if anything fails first.
/// The backups test only reads: nothing is backed up or restored.
@MainActor
@Suite(.enabled(if: LiveMarfa.allowsWrites), .serialized, .timeLimit(.minutes(2)))
struct LiveWebhooksBackupsTests {
    private func context() throws -> (OwnerContext, Server) {
        let live = try #require(LiveMarfa())
        let server = try Server(url: live.url, key: live.key)
        return (OwnerContext(server: server, grants: FixedGrants.everything), server)
    }

    @Test func aWebhookIsMadePausedReadAndDeleted() async throws {
        let (context, server) = try context()
        let webhooks = WebhooksModel(context: context)
        await webhooks.reload()
        #expect(webhooks.load == .loaded)

        webhooks.newDraft.url = "https://example.invalid/329"
        webhooks.newDraft.events = [.itemCreated]
        let secret = try #require(await webhooks.make())
        defer { try? await server.deleteWebhook(id: secret.webhookID) }
        #expect(!secret.value.isEmpty)
        #expect(webhooks.newDraft.isEmpty)

        await webhooks.reload()
        let made = try #require(webhooks.webhooks.first { $0.id == secret.webhookID })
        #expect(made.isActive)
        #expect(made.url.absoluteString == "https://example.invalid/329")
        // A key made it, so the app treats it as another maker's: read-only, but the owner may delete it.
        #expect(made.maker?.kind == .key)
        #expect(!webhooks.canChange(made))
        #expect(webhooks.canRemove(made))

        _ = try await server.updateWebhook(id: made.id, version: made.version, isActive: false)
        await webhooks.reload()
        let paused = try #require(webhooks.webhooks.first { $0.id == made.id })
        #expect(!paused.isActive)

        await webhooks.showDeliveries(of: paused)
        #expect(webhooks.problem == nil)
        #expect(webhooks.deliveriesWebhook == paused.id)
        #expect(webhooks.deliveries.allSatisfy { $0.webhookID == paused.id })

        await webhooks.remove(paused)
        #expect(webhooks.problem == nil)
        await webhooks.reload()
        #expect(!webhooks.webhooks.contains { $0.id == made.id })
    }

    @Test func theBackupsRead() async throws {
        let (context, _) = try context()
        let backups = BackupsModel(context: context)
        await backups.reload()

        #expect(backups.load == .loaded, "\(backups.load)")
        #expect(backups.problem == nil)
        let taken = backups.backups.map(\.createdAt)
        #expect(taken == taken.sorted(by: >))
    }
}
