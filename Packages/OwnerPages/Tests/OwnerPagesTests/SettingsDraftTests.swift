import BrowserCore
import Foundation
import Marfa
import MarfaAPI
import Testing

@testable import OwnerPages

private let draftInstance = "01a1011b-b5e5-7be6-8f3b-77492475b5a4"

/// A settings listing with one integer, one plain text and one secret setting.
private let draftListing = """
    {"data":[
      {"key":"audit_retention_days","description":"Days to keep audit entries","value":30,"default":90,"stored":30,\
    "rule":"whole days","unreadable":false,"together":[],"secret":false},
      {"key":"name","description":"The Marfa's name","value":"Old name",\
    "default":null,"stored":"Old name","rule":"text","unreadable":false,"together":[],"secret":false},
      {"key":"object_store_secret_access_key","description":"Object store secret","value":null,"default":null,\
    "stored":null,"rule":"secret","unreadable":false,"together":[],"secret":true,"set":true}
    ],"rules":[],"start_only":[]}
    """

/// The settings the Marfa holds: the integer and the text the listing shows.
private func heldConfig(revision: String = "r1") -> String {
    "{\"instance_id\":\"\(draftInstance)\",\"enforcement\":{},\"enforcement_revision\":\"\(revision)\","
        + "\"types_without_writer\":[],\"secrets_set\":[\"object_store_secret_access_key\"],"
        + "\"audit_retention_days\":30,\"name\":\"Old name\"}"
}

private let tooSmall = Reply.refusal(400, "invalid_config", "audit_retention_days must be at least 1")

/// Holds each send at the scripted Marfa until the test releases it, so a test can act while the send is in flight.
private final class SendGate: Sendable {
    private let arrived = DispatchSemaphore(value: 0)
    private let released = DispatchSemaphore(value: 0)

    /// Called by the scripted Marfa: announces a send, waits for the test to release it, then answers `body`.
    func holding(_ body: String) -> Reply {
        arrived.signal()
        released.wait()
        return .ok(body)
    }

    func waitForArrival() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            DispatchQueue.global().async {
                self.arrived.wait()
                continuation.resume()
            }
        }
    }

    func release() {
        released.signal()
    }
}

@MainActor
private func draftModel(
    _ scripted: ScriptedMarfa, grants: any OwnerGrants, unsaved: UnsavedText
) throws -> SettingsModel {
    SettingsModel(
        context: OwnerContext(
            server: try scripted.server(), grants: grants, instanceID: draftInstance, unsaved: unsaved))
}

private typealias Reply = ScriptedMarfa.Reply

@Suite(.timeLimit(.minutes(1)))
@MainActor
struct SettingsDraftTests {
    @Test func aTypedUnsentValueIsListedByTheQuitFlushAndSavedWhenItGoes() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/config/settings"): .ok(draftListing)
            case ("GET", "/config"): .ok(heldConfig())
            case ("PATCH", "/config"): .ok(heldConfig(revision: "r2"))
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let unsaved = UnsavedText()
        let settings = try draftModel(scripted, grants: FixedGrants.everything, unsaved: unsaved)
        settings.registerDrafts()
        await settings.reload()

        settings.typeDraft("7", for: "audit_retention_days")

        #expect(settings.hasUnsavedDraft)
        #expect(await unsaved.flushAll(reportShown: true).canProceed)
        #expect(scripted.requests(to: "/config").filter { $0.method == "PATCH" }.count == 1)
        #expect(settings.drafts["audit_retention_days"] == nil)
        #expect(!settings.hasUnsavedDraft)
    }

    @Test func aTypedValueEqualToTheHeldOneIsNotAnUnsavedDraft() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/config/settings"): .ok(draftListing)
            case ("GET", "/config"): .ok(heldConfig())
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let unsaved = UnsavedText()
        let settings = try draftModel(scripted, grants: FixedGrants.everything, unsaved: unsaved)
        settings.registerDrafts()
        await settings.reload()

        settings.typeDraft("30", for: "audit_retention_days")

        #expect(!settings.hasUnsavedDraft)
        #expect(await unsaved.flushAll(reportShown: true).canProceed)
        #expect(scripted.requests(to: "/config").allSatisfy { $0.method != "PATCH" })
    }

    @Test func aRefusedSettingKeepsTheTypedTextAndSaysWhy() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/config/settings"): .ok(draftListing)
            case ("GET", "/config"): .ok(heldConfig())
            case ("PATCH", "/config"): tooSmall
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let settings = try draftModel(scripted, grants: FixedGrants.everything, unsaved: UnsavedText())
        await settings.reload()
        settings.typeDraft("0", for: "audit_retention_days")

        let sent = await settings.sendDraft("audit_retention_days", confirmingWith: nil)

        #expect(!sent)
        #expect(settings.drafts["audit_retention_days"] == "0")
        #expect(settings.shownText("audit_retention_days") == "0")
        #expect(settings.heldText("audit_retention_days") == "30")
        #expect(settings.refusals["audit_retention_days"] != nil)
        #expect(settings.hasUnsavedDraft)
    }

    @Test func aNonNumberIsKeptAsDraftWithoutAnyRequest() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/config/settings"): .ok(draftListing)
            case ("GET", "/config"): .ok(heldConfig())
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let settings = try draftModel(scripted, grants: FixedGrants.everything, unsaved: UnsavedText())
        await settings.reload()
        settings.typeDraft("thirty", for: "audit_retention_days")

        #expect(!(await settings.sendDraft("audit_retention_days", confirmingWith: nil)))
        #expect(settings.drafts["audit_retention_days"] == "thirty")
        #expect(scripted.requests(to: "/config").count == 1)
        #expect(scripted.requests.allSatisfy { $0.method != "PATCH" })
    }

    @Test func aSecretIsClearedOnSendEvenWhenTheMarfaRefusesIt() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/config/settings"): .ok(draftListing)
            case ("GET", "/config"): .ok(heldConfig())
            case ("PATCH", "/config"): .refusal(400, "invalid_config", "secret is too short")
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let settings = try draftModel(scripted, grants: FixedGrants.everything, unsaved: UnsavedText())
        await settings.reload()
        settings.typeDraft("hunter2", for: "object_store_secret_access_key")

        let sent = await settings.sendDraft("object_store_secret_access_key", confirmingWith: nil)

        #expect(!sent)
        #expect(settings.drafts["object_store_secret_access_key"] == nil)
        #expect(settings.refusals["object_store_secret_access_key"] != nil)
        #expect(!settings.hasUnsavedDraft)
    }

    @Test func aSignInThatCannotChangeSettingsReadsTheValuesFromTheListing() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/config/settings"): .ok(draftListing)
            default: .refusal(403, "forbidden")
            }
        }
        defer { scripted.stop() }
        let settings = try draftModel(scripted, grants: FixedGrants([.instanceRead]), unsaved: UnsavedText())

        #expect(settings.shownText("audit_retention_days") == "")
        await settings.reload()

        #expect(settings.config == nil)
        #expect(settings.value(.auditRetentionDays) == 30)
        #expect(settings.heldText("audit_retention_days") == "30")
        #expect(settings.shownText("name") == "Old name")
        #expect(settings.shownText("audit_retention_days") == "30")
        #expect(scripted.requests(to: "/config").isEmpty)
    }

    @Test func typingWhileASendIsInFlightKeepsTheNewText() async throws {
        let gate = SendGate()
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/config/settings"): .ok(draftListing)
            case ("GET", "/config"): .ok(heldConfig())
            case ("PATCH", "/config"): gate.holding(heldConfig(revision: "r2"))
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let settings = try draftModel(scripted, grants: FixedGrants.everything, unsaved: UnsavedText())
        await settings.reload()
        settings.typeDraft("7", for: "audit_retention_days")

        let send = Task { await settings.sendDraft("audit_retention_days", confirmingWith: nil) }
        await gate.waitForArrival()
        settings.typeDraft("8", for: "audit_retention_days")
        gate.release()

        #expect(await send.value)
        #expect(settings.drafts["audit_retention_days"] == "8")
        #expect(settings.shownText("audit_retention_days") == "8")
        #expect(settings.hasUnsavedDraft)
    }

    @Test func aSecondSendWhileOneIsInFlightSendsNothing() async throws {
        let gate = SendGate()
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/config/settings"): .ok(draftListing)
            case ("GET", "/config"): .ok(heldConfig())
            case ("PATCH", "/config"): gate.holding(heldConfig(revision: "r2"))
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let settings = try draftModel(scripted, grants: FixedGrants.everything, unsaved: UnsavedText())
        await settings.reload()
        settings.typeDraft("7", for: "audit_retention_days")

        let first = Task { await settings.sendDraft("audit_retention_days", confirmingWith: nil) }
        await gate.waitForArrival()
        let second = await settings.sendDraft("audit_retention_days", confirmingWith: nil)
        gate.release()

        #expect(!second)
        #expect(await first.value)
        #expect(scripted.requests(to: "/config").filter { $0.method == "PATCH" }.count == 1)
        #expect(settings.drafts["audit_retention_days"] == nil)
    }

    @Test func typingNewTextClearsTheRefusalForThatSetting() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/config/settings"): .ok(draftListing)
            case ("GET", "/config"): .ok(heldConfig())
            case ("PATCH", "/config"): tooSmall
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let settings = try draftModel(scripted, grants: FixedGrants.everything, unsaved: UnsavedText())
        await settings.reload()
        settings.typeDraft("0", for: "audit_retention_days")
        #expect(!(await settings.sendDraft("audit_retention_days", confirmingWith: nil)))
        #expect(settings.refusals["audit_retention_days"] != nil)

        settings.typeDraft("2", for: "audit_retention_days")

        #expect(settings.refusals["audit_retention_days"] == nil)
        #expect(settings.drafts["audit_retention_days"] == "2")
    }
}
