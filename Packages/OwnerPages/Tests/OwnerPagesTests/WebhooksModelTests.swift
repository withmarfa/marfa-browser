import AppKit
import BrowserCore
import Foundation
import Marfa
import MarfaAPI
import Synchronization
import TestSupport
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
        let url = try ScriptedMarfa.gone()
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

    @Test func theSheetTurnsIntoTheNewSecretAndStaysOnTheFormWhenRefused() async throws {
        let refuse = Mutex(true)
        let scripted = try await ScriptedMarfa.start { request in
            guard request.method == "POST" else { return .ok("{\"data\":[]}") }
            if refuse.withLock({ $0 }) { return .refusal(400, "private_address_refused", "no") }
            return .ok(String(webhookJSON().dropLast()) + ",\"secret\":\"whsec-SHEET\"}")
        }
        defer { scripted.stop() }
        let webhooks = try model(scripted)
        webhooks.newDraft.url = "https://example.com/hook"
        webhooks.newDraft.events = [.itemCreated]

        guard case .stay(let reason) = await webhooks.send(.new) else {
            Issue.record("A refused webhook must keep the form.")
            return
        }
        #expect(reason?.isEmpty == false)
        #expect(webhooks.newDraft.url == "https://example.com/hook")

        refuse.withLock { $0 = false }
        guard case .showSecret(let secret) = await webhooks.send(.new) else {
            Issue.record("A made webhook must show its secret in the sheet, not close it.")
            return
        }
        #expect(secret.value == "whsec-SHEET")
        #expect(webhooks.newDraft.isEmpty)
    }

    @Test func aSavedChangeClosesTheSheetAndAConflictKeepsItWithItsOwnRow() async throws {
        let conflicts = Mutex(true)
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/webhooks"): return .ok("{\"data\":[\(webhookJSON(version: 3))]}")
            case ("GET", "/webhooks/wh-1"): return .ok(webhookJSON(version: 4))
            case ("PATCH", "/webhooks/wh-1"):
                if conflicts.withLock({ $0 }) {
                    return .refusal(409, "version_conflict", "changed", details: "{\"version\":4}")
                }
                return .ok(webhookJSON(version: 5))
            default: return .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let webhooks = try model(scripted)
        await webhooks.reload()
        webhooks.beginEditing(try #require(webhooks.webhooks.first))
        webhooks.draft.url = "https://example.com/mine"

        guard case .stay(let reason) = await webhooks.send(.edit) else {
            Issue.record("A conflict must keep the sheet open.")
            return
        }
        #expect(reason == nil)
        #expect(webhooks.conflict != nil)

        webhooks.keepMine()
        conflicts.withLock { $0 = false }
        guard case .close = await webhooks.send(.edit) else {
            Issue.record("A saved change must close the sheet.")
            return
        }
    }

    @Test func whatTheOwnerTypesWhileAWebhookIsMadeStays() async throws {
        let gate = BlockingGate()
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
        try await reach { gate.arrivals > 0 }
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

        let report = await unsaved.flushAll(reportShown: true)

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

        let report = await unsaved.flushAll(reportShown: true)

        #expect(!report.canProceed)
        #expect(scripted.writes.isEmpty)
        #expect(webhooks.newDraft.url == "https://example.com/new")
        await webhooks.unregisterDrafts()?.value
        #expect(scripted.writes.isEmpty, "The page going makes nothing either.")
        #expect(unsaved.count == 1, "The page went, but the draft is not dropped.")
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
        #expect(!webhooks.canChange(try #require(byID["theirs"])))
        #expect(await webhooks.replaceSecret(of: try #require(byID["theirs"])) == nil)
        #expect(scripted.writes.isEmpty)

        let signedWithAKey = try model(scripted, clientID: nil)
        await signedWithAKey.reload()
        #expect(signedWithAKey.webhooks.allSatisfy { !signedWithAKey.isOwn($0) })
    }

    @Test func turningSendingOffWhileEditingLetsTheNextSaveThrough() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/webhooks"): return .ok("{\"data\":[\(webhookJSON(version: 3))]}")
            case ("PATCH", "/webhooks/wh-1"):
                let body = request.json
                if body?["active"] != nil, body?["url"] == nil {
                    return .ok(inactive(webhookJSON(version: 4)))
                }
                guard body?["version"] as? Int == 4 else { return .refusal(409, "version_conflict", "changed") }
                return .ok(inactive(webhookJSON(version: 5, url: "https://example.com/other")))
            default: return .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let webhooks = try model(scripted)
        await webhooks.reload()
        let webhook = try #require(webhooks.webhooks.first)
        webhooks.beginEditing(webhook)
        webhooks.draft.url = "https://example.com/other"

        await webhooks.setActive(webhook, to: false)
        let failure = await webhooks.saveEdit()

        #expect(failure == nil)
        #expect(webhooks.editing == nil)
        #expect(webhooks.webhooks.first?.version == 5)
        let sent = try #require(scripted.writes.last)
        #expect(sent.json?["version"] as? Int == 4)
        #expect(sent.json?["active"] as? Bool == false)
    }

    @Test func turningSendingOffAfterAnotherAppChangedTheWebhookStillMakesTheNextSaveConflict() async throws {
        let held = Mutex(3)
        let scripted = try await ScriptedMarfa.start { request in
            let version = held.withLock { $0 }
            switch (request.method, request.path) {
            case ("GET", "/webhooks"): return .ok("{\"data\":[\(webhookJSON(version: version))]}")
            case ("GET", "/webhooks/wh-1"): return .ok(webhookJSON(version: version))
            case ("PATCH", "/webhooks/wh-1"):
                guard request.json?["version"] as? Int == version else {
                    return .refusal(409, "version_conflict", "changed", details: "{\"version\":\(version)}")
                }
                held.withLock { $0 = version + 1 }
                return .ok(webhookJSON(version: version + 1))
            default: return .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let webhooks = try model(scripted)
        await webhooks.reload()
        webhooks.beginEditing(try #require(webhooks.webhooks.first))
        webhooks.draft.url = "https://example.com/mine"
        held.withLock { $0 = 5 }
        await webhooks.reload()

        await webhooks.setActive(try #require(webhooks.webhooks.first), to: false)
        let failure = await webhooks.saveEdit()

        #expect(failure?.isConflict == true)
        let sent = try #require(scripted.writes.last)
        #expect(sent.json?["version"] as? Int == 3)
        #expect(webhooks.draft.url == "https://example.com/mine")
    }

    @Test func replacingTheSecretWhileEditingLetsTheNextSaveThrough() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/webhooks"): return .ok("{\"data\":[\(webhookJSON(version: 3))]}")
            case ("POST", "/webhooks/wh-1/secret"):
                return .ok(
                    String(webhookJSON(version: 4).dropLast()) + ",\"secret\":\"whsec-1234567890abcdef1234567890ab\"}")
            case ("PATCH", "/webhooks/wh-1"):
                guard request.json?["version"] as? Int == 4 else { return .refusal(409, "version_conflict", "changed") }
                return .ok(webhookJSON(version: 5, url: "https://example.com/other"))
            default: return .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let webhooks = try model(scripted)
        await webhooks.reload()
        let webhook = try #require(webhooks.webhooks.first)
        webhooks.beginEditing(webhook)
        webhooks.draft.url = "https://example.com/other"

        #expect(await webhooks.replaceSecret(of: webhook) != nil)
        let failure = await webhooks.saveEdit()

        #expect(failure == nil)
        #expect(webhooks.webhooks.first?.version == 5)
    }

    @Test func twoOverlappingLoadsOfDeliveriesAppendOnePage() async throws {
        let gate = BlockingGate()
        let held = Mutex(false)
        let scripted = try await ScriptedMarfa.start { request in
            guard request.path == "/webhooks/wh-1/deliveries" else { return .ok("{\"data\":[\(webhookJSON())]}") }
            guard request.query.contains("cursor") else { return .ok(deliveryPage(["d1"], next: "c1")) }
            if !held.withLock({
                let was = $0
                $0 = true
                return was
            }) {
                gate.hold()
            }
            return .ok(deliveryPage(["d2"], next: nil))
        }
        defer { scripted.stop() }
        let webhooks = try model(scripted)
        await webhooks.reload()
        let webhook = try #require(webhooks.webhooks.first)
        await webhooks.showDeliveries(of: webhook)

        let first = Task { await webhooks.loadMoreDeliveries(of: webhook) }
        try await reach { gate.arrivals > 0 }
        await webhooks.loadMoreDeliveries(of: webhook)
        gate.open()
        await first.value

        #expect(webhooks.deliveries.map(\.id) == ["d1", "d2"])
        #expect(scripted.requests.filter { $0.query.contains("cursor") }.count == 1)
    }

    @Test func aPageOfDeliveriesThatArrivesAfterAnotherWebhookWasChosenIsDropped() async throws {
        let gate = BlockingGate()
        let scripted = try await ScriptedMarfa.start { request in
            switch request.path {
            case "/webhooks/wh-1/deliveries":
                guard request.query.contains("cursor") else { return .ok(deliveryPage(["d1"], next: "c1")) }
                gate.hold()
                return .ok(deliveryPage(["late"], next: "c2"))
            case "/webhooks/wh-2/deliveries": return .ok(deliveryPage(["d9"], next: nil, webhook: "wh-2"))
            default:
                return .ok("{\"data\":[\(webhookJSON()),\(webhookJSON(id: "wh-2"))]}")
            }
        }
        defer { scripted.stop() }
        let webhooks = try model(scripted)
        await webhooks.reload()
        let one = try #require(webhooks.webhooks.first { $0.id == "wh-1" })
        let two = try #require(webhooks.webhooks.first { $0.id == "wh-2" })
        await webhooks.showDeliveries(of: one)

        let late = Task { await webhooks.loadMoreDeliveries(of: one) }
        try await reach { gate.arrivals > 0 }
        await webhooks.showDeliveries(of: two)
        gate.open()
        await late.value

        #expect(webhooks.deliveries.map(\.id) == ["d9"])
        #expect(webhooks.deliveriesNext == nil)
    }

    @Test func theNextPageOfDeliveriesIsNeverReadWithAnotherWebhooksCursor() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch request.path {
            case "/webhooks/wh-1/deliveries": return .ok(deliveryPage(["d1"], next: "c1"))
            default: return .ok("{\"data\":[\(webhookJSON()),\(webhookJSON(id: "wh-2"))]}")
            }
        }
        defer { scripted.stop() }
        let webhooks = try model(scripted)
        await webhooks.reload()
        let one = try #require(webhooks.webhooks.first { $0.id == "wh-1" })
        let two = try #require(webhooks.webhooks.first { $0.id == "wh-2" })
        await webhooks.showDeliveries(of: one)

        await webhooks.loadMoreDeliveries(of: two)

        #expect(scripted.requests.filter { $0.query.contains("cursor") }.isEmpty)
        #expect(webhooks.deliveries.map(\.id) == ["d1"])
    }
}

@Suite(.timeLimit(.minutes(1)))
@MainActor
struct WebhookActsTests {
    @Test func deleteSendsTheDeleteForThatWebhookAndTakesItOffTheList() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/webhooks"): .ok("{\"data\":[\(webhookJSON())]}")
            case ("DELETE", "/webhooks/wh-1"): .status(204, "")
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let webhooks = try model(scripted)
        await webhooks.reload()
        let webhook = try #require(webhooks.webhooks.first)

        await webhooks.remove(webhook)

        #expect(scripted.writes.map { "\($0.method) \($0.path)" } == ["DELETE /webhooks/wh-1"])
        #expect(webhooks.webhooks.isEmpty)
        #expect(webhooks.problem == nil)
    }

    @Test func theOwnerDeletesAnotherMakersWebhookButChangesNothingElseOfIt() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/webhooks"):
                .ok("{\"data\":[\(webhookJSON(makerID: "client-2")),\(webhookJSON(id: "wh-2", makerKind: "key"))]}")
            case ("DELETE", _): .status(204, "")
            default: .refusal(403, "forbidden")
            }
        }
        defer { scripted.stop() }
        let webhooks = try model(scripted)
        await webhooks.reload()
        let theirs = try #require(webhooks.webhooks.first)
        let aKeys = try #require(webhooks.webhooks.last)

        await webhooks.setActive(theirs, to: false)
        #expect(await webhooks.replaceSecret(of: theirs) == nil)
        webhooks.beginEditing(theirs)
        #expect(webhooks.editing == nil)
        #expect(scripted.writes.isEmpty, "Only the maker changes a webhook, so nothing is sent.")

        #expect(webhooks.canRemove(theirs))
        #expect(webhooks.removeNeeds(theirs) == [.webhooksManage, .keysManage])
        await webhooks.remove(theirs)
        await webhooks.remove(aKeys)

        #expect(
            scripted.writes.map { "\($0.method) \($0.path)" } == ["DELETE /webhooks/wh-1", "DELETE /webhooks/wh-2"])
        #expect(webhooks.webhooks.isEmpty)
        #expect(webhooks.problem == nil)
    }

    @Test func anotherMakersWebhookIsNotDeletedWithoutKeysManage() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/webhooks"):
                .ok("{\"data\":[\(webhookJSON(makerID: "client-2")),\(webhookJSON(id: "wh-2"))]}")
            case ("DELETE", _): .status(204, "")
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let lacking = FixedGrants([.webhooksManage])
        let webhooks = try model(scripted, grants: lacking)
        await webhooks.reload()
        let theirs = try #require(webhooks.webhooks.first)
        let mine = try #require(webhooks.webhooks.last)

        #expect(!webhooks.canRemove(theirs))
        #expect(webhooks.canRemove(mine))
        await webhooks.remove(theirs)
        await webhooks.remove(mine)

        #expect(scripted.writes.map(\.path) == ["/webhooks/wh-2"])
        let tip = Words.permissionNotAllowedTo(Words.allowedTo(.keysManage))
        #expect(OwnerWriteGate.blockedTip(for: .open, needs: webhooks.removeNeeds(theirs), grants: lacking) == tip)
        #expect(OwnerWriteGate.blockedTip(for: .open, needs: webhooks.removeNeeds(mine), grants: lacking) == nil)
    }

    @Test func theReasonAnotherMakersWebhookCannotChangeSaysItCanStillBeDeleted() {
        #expect(Words.webhooksNotOwnCanDelete.string.hasSuffix("You can still delete it."))
        #expect(!Words.webhooksNotOwn.string.contains("delete"))
    }

    @Test func redeliverSendsThatDeliveryAgainAndShowsItsNewState() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/webhooks"): .ok("{\"data\":[\(webhookJSON())]}")
            case ("GET", "/webhooks/wh-1/deliveries"): .ok(deliveryPage(["d1"], next: nil, status: "failed"))
            case ("POST", "/webhooks/wh-1/deliveries/d1/redeliver"): .ok(delivery("d1", status: "pending", attempt: 0))
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let webhooks = try model(scripted)
        await webhooks.reload()
        let webhook = try #require(webhooks.webhooks.first)
        await webhooks.showDeliveries(of: webhook)
        let failed = try #require(webhooks.deliveries.first)
        #expect(DeliveryOutcome(failed).mark == .needsYou)

        await webhooks.redeliver(failed, of: webhook)

        #expect(scripted.writes.map(\.path) == ["/webhooks/wh-1/deliveries/d1/redeliver"])
        #expect(webhooks.deliveries.first?.status == .pending)
        #expect(webhooks.problem == nil)
    }

    @Test func anOutcomeIsMarkedOnlyWhenItFailedOrIsStillBeingTried() async throws {
        let statuses = ["succeeded", "failed", "pending", "canceled"]
        let rows = statuses.enumerated().map { delivery("d\($0)", status: $1, attempt: 1) }
        let page = "{\"data\":[\(rows.joined(separator: ","))],\"next_cursor\":null}"
        let scripted = try await ScriptedMarfa.start { request in
            switch request.path {
            case "/webhooks": .ok("{\"data\":[\(webhookJSON())]}")
            default: .ok(page)
            }
        }
        defer { scripted.stop() }
        let webhooks = try model(scripted)
        await webhooks.reload()
        await webhooks.showDeliveries(of: try #require(webhooks.webhooks.first))

        let outcomes = webhooks.deliveries.map(DeliveryOutcome.init)
        #expect(outcomes.map(\.mark) == [nil, .needsYou, .working, nil])
        #expect(
            outcomes.map(\.words) == [
                Words.deliverySucceeded.string, Words.deliveryFailed.string, Words.deliveryTryingAgain.string,
                Words.deliveryNotSent.string,
            ])
    }

    @Test func withoutThePermissionNoWriteIsSentAndEachControlSaysWhy() async throws {
        let scripted = try await ScriptedMarfa.start { _ in .ok("{\"data\":[\(webhookJSON())]}") }
        defer { scripted.stop() }
        let lacking = FixedGrants([.instanceRead])
        let webhooks = try model(scripted, grants: lacking)
        let everything = try model(scripted)
        await everything.reload()
        let webhook = try #require(everything.webhooks.first)
        let before = scripted.requests.count

        await webhooks.setActive(webhook, to: false)
        await webhooks.remove(webhook)
        #expect(await webhooks.replaceSecret(of: webhook) == nil)
        await webhooks.showDeliveries(of: webhook)

        #expect(scripted.requests.count == before)
        let tip = Words.permissionNotAllowedTo(Words.allowedTo(.webhooksManage))
        #expect(OwnerWriteGate.blockedTip(for: .open, needs: [.webhooksManage], grants: lacking) == tip)
        #expect(OwnerWriteGate.blockedTip(for: .open, needs: [.webhooksManage], grants: FixedGrants.everything) == nil)
    }

    @Test func aCopiedSecretAsksClipboardManagersNotToShowOrKeepIt() throws {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("marfa-browser-test-\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }

        SecretPasteboard.copy("whsec-COPIED", to: pasteboard)

        #expect(pasteboard.string(forType: .string) == "whsec-COPIED")
        let types = try #require(pasteboard.types)
        #expect(types.contains(SecretPasteboard.concealed))
        #expect(types.contains(SecretPasteboard.transient))
        #expect(SecretPasteboard.concealed.rawValue == "org.nspasteboard.ConcealedType")
        #expect(SecretPasteboard.transient.rawValue == "org.nspasteboard.TransientType")
    }
}

private func inactive(_ webhook: String) -> String {
    webhook.replacingOccurrences(of: "\"active\":true", with: "\"active\":false")
}

private func deliveryPage(_ ids: [String], next: String?, webhook: String = "wh-1", status: String = "succeeded")
    -> String
{
    let rows = ids.map { delivery($0, status: status, attempt: 1, webhook: webhook) }
    let cursor = next.map { "\"\($0)\"" } ?? "null"
    return "{\"data\":[\(rows.joined(separator: ","))],\"next_cursor\":\(cursor)}"
}

private func delivery(_ id: String, status: String, attempt: Int, webhook: String = "wh-1") -> String {
    #"{"id":"\#(id)","status":"\#(status)","webhook_id":"\#(webhook)","event_type":"item.created","status_code":200,"attempt":\#(attempt),"succeeded":\#(status == "succeeded"),"error":null,"created_at":"2026-12-01T10:00:00.000Z"}"#
}
