import BrowserCore
import Foundation
import Marfa
import MarfaAPI
import Synchronization
import Testing

@testable import OwnerPages

private func webhookJSON(
    id: String = "wh-1", version: Int = 3, makerKind: String = "app", makerID: String = "client-1",
    url: String = "https://example.com/hook"
) -> String {
    """
    {"id":"\(id)","url":"\(url)","events":["item.created"],"type_filter":null,"active":true,"version":\(version),
     "created_at":"2026-12-01T10:00:00.000Z","updated_at":"2026-12-01T10:00:00.000Z",
     "maker":{"kind":"\(makerKind)","id":"\(makerID)","name":"Marfa Browser"}}
    """
}

@MainActor
private func model(
    _ scripted: ScriptedMarfa, grants: any OwnerGrants = FixedGrants.everything, clientID: String? = "client-1"
) throws -> WebhooksModel {
    WebhooksModel(
        context: OwnerContext(
            server: try scripted.server(), grants: grants, instanceID: "01a1011b-b5e5-7be6-8f3b-77492475b5a4",
            clientID: clientID))
}

@Suite(.timeLimit(.minutes(1)))
@MainActor
struct WebhooksModelTests {
    @Test func aChangeSendsTheVersionThePageRead() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/webhooks"): .ok("{\"data\":[\(webhookJSON(version: 7))]}")
            case ("PATCH", "/webhooks/wh-1"): .ok(webhookJSON(version: 8))
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let webhooks = try model(scripted)
        await webhooks.reload()
        let webhook = try #require(webhooks.webhooks.first)
        webhooks.beginEditing(webhook)
        webhooks.draft.url = "https://example.com/other"
        await webhooks.saveEdit()

        let sent = try #require(scripted.writes.first)
        #expect(sent.json?["version"] as? Int == 7)
        #expect(webhooks.webhooks.first?.version == 8)
        #expect(webhooks.editing == nil)
    }

    @Test func aChangedWebhookKeepsTheDraftAndShowsTheCurrentOne() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/webhooks"): .ok("{\"data\":[\(webhookJSON(version: 3))]}")
            case ("PATCH", "/webhooks/wh-1"): .refusal(409, "version_conflict", "changed", details: "{\"version\":4}")
            case ("GET", "/webhooks/wh-1"): .ok(webhookJSON(version: 4, url: "https://example.com/elsewhere"))
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let webhooks = try model(scripted)
        await webhooks.reload()
        let webhook = try #require(webhooks.webhooks.first)
        webhooks.beginEditing(webhook)
        webhooks.draft.url = "https://example.com/mine"
        await webhooks.saveEdit()

        #expect(webhooks.problem?.isConflict == true)
        #expect(webhooks.problem?.currentVersion == 4)
        #expect(webhooks.draft.url == "https://example.com/mine")
        #expect(webhooks.editing == "wh-1")
        #expect(webhooks.conflict?.url.absoluteString == "https://example.com/elsewhere")
        #expect(webhooks.hasUnsavedDraft)

        webhooks.useCurrent()
        #expect(webhooks.draft.url == "https://example.com/elsewhere")
        #expect(webhooks.conflict == nil)
    }

    @Test func aRefusedMakeKeepsTheDraftAndSaysWhy() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            request.method == "POST" ? .refusal(400, "private_address_refused", "no") : .ok("{\"data\":[]}")
        }
        defer { scripted.stop() }
        let webhooks = try model(scripted)
        webhooks.newDraft.url = "http://192.168.0.5/hook"
        webhooks.newDraft.events = [.itemCreated]
        let made = await webhooks.make()

        #expect(made == nil)
        #expect(webhooks.newDraft.url == "http://192.168.0.5/hook")
        #expect(webhooks.newDraft.events == [.itemCreated])
        #expect(webhooks.problem != nil)
        #expect(webhooks.problem?.message.isEmpty == false)
    }

    @Test func aMissingPermissionHidesTheActionWithoutACall() async throws {
        let scripted = try await ScriptedMarfa.start { _ in .ok("{\"data\":[]}") }
        defer { scripted.stop() }
        let webhooks = try model(scripted, grants: FixedGrants([.keysManage]))
        #expect(!webhooks.canManage)
        #expect(webhooks.allowance.missing == .webhooksManage)
        await webhooks.reload()
        webhooks.newDraft.url = "https://example.com/hook"
        webhooks.newDraft.events = [.itemCreated]
        #expect(await webhooks.make() == nil)
        #expect(scripted.requests.isEmpty)
    }

    @Test func offlineSaysTheTaskNeedsAConnection() async throws {
        let url = try await ScriptedMarfa.gone()
        let webhooks = WebhooksModel(
            context: OwnerContext(server: try Server(url: url, key: "k"), grants: FixedGrants.everything))
        await webhooks.reload()
        #expect(webhooks.load.failure == .offline)
        #expect(webhooks.load.failure?.message.localizedCaseInsensitiveContains("connect") == true)
    }

    @Test func aSecretIsShownOnceAndNotKept() async throws {
        let secret = "whsec-SENTINEL-1234567890abcdef1234567890"
        let scripted = try await ScriptedMarfa.start { request in
            if request.method == "POST" {
                return .ok(String(webhookJSON(makerKind: "app").dropLast()) + ",\"secret\":\"\(secret)\"}")
            }
            return .ok("{\"data\":[\(webhookJSON())]}")
        }
        defer { scripted.stop() }
        let webhooks = try model(scripted)
        webhooks.newDraft.url = "https://example.com/hook"
        webhooks.newDraft.events = [.itemCreated]
        let shown = try #require(await webhooks.make())
        #expect(shown.value == secret)
        var dumped = ""
        dump(shown, to: &dumped)
        #expect(!dumped.contains(secret))
        #expect(!"\(shown)".contains(secret))

        var held = ""
        dump(webhooks, to: &held)
        #expect(!held.contains(secret))
        await webhooks.reload()
        #expect(!"\(webhooks.webhooks)".contains(secret))
    }

    @Test func whatTheOwnerTypesWhileAWebhookIsMadeStays() async throws {
        let gate = RequestGate()
        let scripted = try await ScriptedMarfa.start { request in
            guard request.method == "POST" else { return .ok("{\"data\":[]}") }
            gate.hold()
            return .ok(String(webhookJSON().dropLast()) + ",\"secret\":\"whsec-x\"}")
        }
        defer { scripted.stop() }
        let webhooks = try model(scripted)
        webhooks.newDraft.url = "https://example.com/hook"
        webhooks.newDraft.events = [.itemCreated]
        let making = Task { await webhooks.make() }
        try await gate.waitForArrival()
        webhooks.newDraft.url = "https://example.com/next"
        gate.open()

        #expect(await making.value != nil)
        #expect(webhooks.newDraft.url == "https://example.com/next")
        #expect(webhooks.newDraft.events.isEmpty)
        #expect(webhooks.hasUnsavedDraft)
    }

    @Test func aNewSecretIsHandedOverAndNotKept() async throws {
        let secret = "whsec-REPLACED-1234567890abcdef1234567890"
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/webhooks"): .ok("{\"data\":[\(webhookJSON(version: 3))]}")
            case ("POST", "/webhooks/wh-1/secret"):
                .ok(String(webhookJSON(version: 4).dropLast()) + ",\"secret\":\"\(secret)\"}")
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let webhooks = try model(scripted)
        await webhooks.reload()
        let webhook = try #require(webhooks.webhooks.first)
        let shown = try #require(await webhooks.replaceSecret(of: webhook))
        #expect(shown.value == secret)
        var held = ""
        dump(webhooks, to: &held)
        #expect(!held.contains(secret))
    }

    @Test func aDraftReadBeforeAReloadSendsTheVersionItWasReadAt() async throws {
        let held = Mutex(3)
        let scripted = try await ScriptedMarfa.start { request in
            let version = held.withLock { $0 }
            switch (request.method, request.path) {
            case ("GET", "/webhooks"): return .ok("{\"data\":[\(webhookJSON(version: version))]}")
            case ("GET", "/webhooks/wh-1"): return .ok(webhookJSON(version: version))
            case ("PATCH", "/webhooks/wh-1"):
                return request.json?["version"] as? Int == version
                    ? .ok(webhookJSON(version: version + 1))
                    : .refusal(409, "version_conflict", "changed", details: "{\"version\":\(version)}")
            default: return .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let webhooks = try model(scripted)
        await webhooks.reload()
        webhooks.beginEditing(try #require(webhooks.webhooks.first))
        webhooks.draft.url = "https://example.com/mine"
        held.withLock { $0 = 4 }
        await webhooks.reload()

        let failure = await webhooks.saveEdit()

        let sent = try #require(scripted.writes.first)
        #expect(sent.json?["version"] as? Int == 3)
        #expect(failure?.isConflict == true)
        #expect(webhooks.draft.url == "https://example.com/mine")
    }

    @Test func aDraftTheOwnerLeftAloneIsNotSavedAndFollowsTheMarfa() async throws {
        let held = Mutex(("https://example.com/hook", 3))
        let scripted = try await ScriptedMarfa.start { request in
            let (url, version) = held.withLock { $0 }
            return request.path == "/webhooks"
                ? .ok("{\"data\":[\(webhookJSON(version: version, url: url))]}") : .refusal(404, "not_found")
        }
        defer { scripted.stop() }
        let webhooks = try model(scripted)
        await webhooks.reload()
        webhooks.beginEditing(try #require(webhooks.webhooks.first))
        held.withLock { $0 = ("https://example.com/elsewhere", 4) }
        await webhooks.reload()

        #expect(!webhooks.hasUnsavedDraft)
        #expect(await webhooks.saveDraft() == nil)
        #expect(scripted.writes.isEmpty)
        #expect(webhooks.draft.url == "https://example.com/elsewhere")
    }

    @Test func theDraftKeptAfterAConflictSavesOverTheCurrentVersion() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/webhooks"): .ok("{\"data\":[\(webhookJSON(version: 3))]}")
            case ("GET", "/webhooks/wh-1"): .ok(webhookJSON(version: 4, url: "https://example.com/elsewhere"))
            case ("PATCH", "/webhooks/wh-1"):
                request.json?["version"] as? Int == 4
                    ? .ok(webhookJSON(version: 5, url: "https://example.com/mine"))
                    : .refusal(409, "version_conflict", "changed", details: "{\"version\":4}")
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let webhooks = try model(scripted)
        await webhooks.reload()
        webhooks.beginEditing(try #require(webhooks.webhooks.first))
        webhooks.draft.url = "https://example.com/mine"
        #expect(await webhooks.saveEdit()?.isConflict == true)

        webhooks.keepMine()
        let failure = await webhooks.saveEdit()

        #expect(failure == nil)
        #expect(scripted.writes.last?.json?["version"] as? Int == 4)
        #expect(scripted.writes.last?.json?["url"] as? String == "https://example.com/mine")
        #expect(webhooks.editing == nil)
        #expect(webhooks.webhooks.first?.version == 5)
    }

    @Test func aFlushThatSavesNothingSaysSo() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            request.path == "/webhooks" ? .ok("{\"data\":[\(webhookJSON())]}") : .refusal(404, "not_found")
        }
        defer { scripted.stop() }
        let unsaved = UnsavedText()
        let webhooks = WebhooksModel(
            context: OwnerContext(
                server: try scripted.server(), grants: FixedGrants.everything, clientID: "client-1", unsaved: unsaved))
        webhooks.registerDrafts()
        await webhooks.reload()
        webhooks.beginEditing(try #require(webhooks.webhooks.first))
        webhooks.draft.events = []

        let report = await unsaved.flushAll()

        #expect(!report.canProceed)
        #expect(scripted.writes.isEmpty)
        #expect(webhooks.draft.events.isEmpty)
    }

    @Test func aNewWebhookTheOwnerIsTypingStopsAQuitAndIsNotMadeBehindTheirBack() async throws {
        let scripted = try await ScriptedMarfa.start { _ in .ok("{\"data\":[]}") }
        defer { scripted.stop() }
        let unsaved = UnsavedText()
        let webhooks = WebhooksModel(
            context: OwnerContext(server: try scripted.server(), grants: FixedGrants.everything, unsaved: unsaved))
        webhooks.registerDrafts()
        webhooks.registerDrafts()
        #expect(unsaved.count == 1)
        webhooks.newDraft.url = "https://example.com/new"

        let report = await unsaved.flushAll()

        #expect(!report.canProceed)
        #expect(scripted.writes.isEmpty)
        #expect(webhooks.newDraft.url == "https://example.com/new")
        webhooks.unregisterDrafts()
        #expect(unsaved.count == 0)
    }

    @Test func theAppsOwnWebhooksAreRecognisedByClientIDNotByName() async throws {
        let scripted = try await ScriptedMarfa.start { _ in
            .ok(
                "{\"data\":[\(webhookJSON(id: "mine", makerID: "client-1")),\(webhookJSON(id: "theirs", makerID: "client-2")),"
                    + "\(webhookJSON(id: "key", makerKind: "key", makerID: "client-1"))]}")
        }
        defer { scripted.stop() }
        let webhooks = try model(scripted)
        await webhooks.reload()
        let byID = Dictionary(uniqueKeysWithValues: webhooks.webhooks.map { ($0.id, $0) })
        #expect(webhooks.isOwn(try #require(byID["mine"])))
        #expect(!webhooks.isOwn(try #require(byID["theirs"])))
        #expect(!webhooks.isOwn(try #require(byID["key"])))

        webhooks.beginEditing(try #require(byID["theirs"]))
        #expect(webhooks.editing == nil)
        await webhooks.remove(try #require(byID["theirs"]))
        #expect(scripted.writes.isEmpty)

        let signedWithAKey = try model(scripted, clientID: nil)
        await signedWithAKey.reload()
        #expect(signedWithAKey.webhooks.allSatisfy { !signedWithAKey.isOwn($0) })
    }
}
