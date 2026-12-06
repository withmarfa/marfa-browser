import Foundation
import Marfa
import MarfaAPI
import Testing

@testable import OwnerPages

private let instance = "01a1011b-b5e5-7be6-8f3b-77492475b5a4"
private let control =
    "{\"plugin\":\"github\",\"source\":\"github\",\"host\":null,\"registration\":null,\"paused\":false,\"mapping_version\":3,\"rewrites\":0,\"previews\":0,\"run_every_minutes\":15,\"run_every_minutes_default\":15,\"run_every_minutes_set\":null}"

private func settingsJSON(tokenSet: Bool) -> String {
    """
    {"plugin":"github","missing":[],"settings":[
     {"name":"token","label":"Token","kind":"text","required":true,"secret":true,"set":\(tokenSet),"value":"ghp_LEAK","default":"ghp_LEAK"},
     {"name":"owner","label":"Owner","kind":"text","required":false,"secret":false,"set":true,"value":"marfa","default":null}]}
    """
}

@MainActor
private func model(_ scripted: ScriptedMarfa, grants: any OwnerGrants = FixedGrants.everything) throws -> ConnectorModel
{
    ConnectorModel(
        context: OwnerContext(server: try scripted.server(), grants: grants, instanceID: instance), plugin: "github")
}

@Suite(.timeLimit(.minutes(1)))
@MainActor
struct ConnectorModelTests {
    @Test func aSecretIsToldAsSetAndItsValueIsNeverKept() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/plugins/github/connector"): .ok(control)
            case ("GET", "/plugins/github/connector/settings"): .ok(settingsJSON(tokenSet: true))
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let connector = try model(scripted)
        await connector.reload()

        let token = try #require(connector.settings?.settings.first { $0.name == "token" })
        #expect(connector.isSet(token))
        #expect(token.state == .secret(.set))
        #expect(!String(reflecting: connector.settings as Any).contains("ghp_LEAK"))
        #expect(!String(describing: connector.settings as Any).contains("ghp_LEAK"))
    }

    @Test func aSecretTheOwnerTypedGoesOnceAndLeavesTheDraftWhenTheMarfaHasIt() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/plugins/github/connector"): .ok(control)
            case ("GET", "/plugins/github/connector/settings"): .ok(settingsJSON(tokenSet: false))
            case ("PATCH", "/plugins/github/connector/settings"): .ok(settingsJSON(tokenSet: true))
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let connector = try model(scripted)
        await connector.reload()
        connector.draft.secrets["token"] = "ghp_typed"
        connector.draft.values["owner"] = "withmarfa"

        let saved = await connector.saveSettings()

        let sent = try #require(scripted.writes.first)
        #expect(saved)
        #expect(sent.json?["token"] as? String == "ghp_typed")
        #expect(connector.draft.secrets.isEmpty)
        #expect(connector.draft.isEmpty)
        #expect(!connector.hasUnsavedDraft)
        #expect(connector.settings?.settings.first { $0.name == "token" }?.state == .secret(.set))
    }

    @Test func aRefusedSaveKeepsWhatTheOwnerTypedAndNeverEchoesTheSecret() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/plugins/github/connector"): .ok(control)
            case ("GET", "/plugins/github/connector/settings"): .ok(settingsJSON(tokenSet: false))
            case ("PATCH", "/plugins/github/connector/settings"):
                .refusal(400, "validation_error", "the token ghp_typed has white space")
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let connector = try model(scripted)
        await connector.reload()
        connector.draft.secrets["token"] = "ghp_typed"

        let saved = await connector.saveSettings()

        #expect(!saved)
        #expect(connector.draft.secrets["token"] == "ghp_typed")
        #expect(connector.hasUnsavedDraft)
        let failure = try #require(connector.problem)
        #expect(!failure.message.contains("ghp_typed"))
    }

    @Test func aMissingPermissionHidesRunningAndMakesNoCall() async throws {
        let scripted = try await ScriptedMarfa.start { _ in .refusal(403, "forbidden") }
        defer { scripted.stop() }
        let connector = try model(scripted, grants: FixedGrants([.instanceRead]))

        #expect(!connector.canManage)
        await connector.runNow()
        await connector.reload()

        #expect(scripted.requests.isEmpty)
    }

    @Test func runNowAsksTheMarfaToRunAndShowsTheAnswer() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/plugins/github/connector"): .ok(control)
            case ("POST", "/plugins/github/connector/run"):
                .ok(
                    control.replacingOccurrences(of: "\"run_requested_at\":null", with: "").replacingOccurrences(
                        of: "\"paused\":false", with: "\"paused\":true"))
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let connector = try model(scripted)
        await connector.reload()
        await connector.runNow()

        #expect(scripted.writes.count == 1)
        #expect(connector.isPaused)
    }

    @Test func aChangedMappingKeepsTheDraftAndShowsTheCurrentOne() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/plugins/github/connector"): .ok(control)
            case ("GET", "/plugins/github/connector/mapping"):
                .ok("{\"version\":3,\"rewrites\":[],\"kinds\":{\"issue\":{\"target_type\":\"user.issue\"}}}")
            case ("PUT", "/plugins/github/connector/mapping"):
                .refusal(409, "connector_mapping_stale", "changed", details: "{\"version\":4}")
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let connector = try model(scripted)
        await connector.reload()
        var draft = try #require(connector.mappingDraft)
        draft.kinds["issue"]?.targetType = "user.mine"
        connector.mappingDraft = draft
        #expect(connector.hasUnsavedMapping)

        let saved = await connector.saveMapping()

        let sent = try #require(scripted.writes.first)
        #expect(!saved)
        #expect(sent.json?["version"] as? Int == 3)
        #expect(connector.problem?.isConflict == true)
        #expect(connector.mappingDraft?.kinds["issue"]?.targetType == "user.mine")
        #expect(connector.hasUnsavedMapping)
    }
}
