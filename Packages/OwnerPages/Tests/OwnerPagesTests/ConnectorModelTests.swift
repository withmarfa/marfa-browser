import BrowserCore
import Foundation
import Marfa
import MarfaAPI
import Synchronization
import TestSupport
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

/// Settings with a secret, a number, a switch and a pop-up, as a connector with every kind declares them.
private let everyKindJSON = """
    {"plugin":"github","missing":[],"settings":[
     {"name":"token","label":"Token","kind":"text","required":true,"secret":true,"set":true,"value":null,"default":null},
     {"name":"limit","label":"Limit","kind":"number","required":false,"secret":false,"set":true,"value":10,"default":null},
     {"name":"drafts","label":"Drafts","kind":"boolean","required":false,"secret":false,"set":true,"value":false,"default":null},
     {"name":"order","label":"Order","kind":"choice","choices":["newest","oldest"],"required":false,"secret":false,"set":true,"value":"newest","default":null}]}
    """

private func mappingJSON(version: Int, target: String = "user.issue") -> String {
    "{\"version\":\(version),\"rewrites\":[],\"kinds\":{\"issue\":{\"target_type\":\"\(target)\"}}}"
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

    @Test func aRefusedSaveKeepsThePlainValuesAndDropsTheSecretOnceSent() async throws {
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
        connector.draft.values["owner"] = "withmarfa"

        let saved = await connector.saveSettings()

        #expect(!saved)
        #expect(scripted.writes.first?.json?["token"] as? String == "ghp_typed")
        #expect(connector.draft.secrets.isEmpty)
        #expect(connector.secretsToEnterAgain == ["token"])
        #expect(connector.draft.values["owner"] == "withmarfa")
        #expect(connector.hasUnsavedDraft)
        let failure = try #require(connector.problem)
        #expect(!failure.message.contains("ghp_typed"))
        var held = ""
        dump(connector, to: &held)
        #expect(!held.contains("ghp_typed"))
    }

    @Test func aPastedSecretIsSentTrimmedAndAWhitespaceOnlyOneIsNotSent() async throws {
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
        connector.draft.secrets["token"] = "\n  ghp_pasted \t\n"

        #expect(await connector.saveSettings())
        #expect(scripted.writes.first?.json?["token"] as? String == "ghp_pasted")
        #expect(ConnectorModel.trimmedSecret(" \n\t ") == nil)
        #expect(ConnectorModel.trimmedSecret("ghp with space ") == "ghp with space")
    }

    @Test func aRefusedSwitchLeavesTheDraftSoItIsNeverSentAgain() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/plugins/github/connector"): .ok(control)
            case ("GET", "/plugins/github/connector/settings"): .ok(settingsJSON(tokenSet: false))
            case ("PATCH", "/plugins/github/connector/settings"):
                .refusal(400, "validation_error", "owner is not a valid owner")
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let connector = try model(scripted)
        await connector.reload()

        await connector.changeSetting("owner", to: "bad value")

        #expect(scripted.writes.count == 1)
        #expect(connector.draft.values["owner"] == nil)
        #expect(connector.settingProblems["owner"] != nil)
        #expect(connector.problem == nil, "The reason is said under the row alone.")
        #expect(connector.hasUnsavedDraft == false)
        #expect(await connector.saveDraft() == nil)
        #expect(scripted.writes.count == 1)
    }

    @Test func anAcceptedSwitchIsSentOnceAndShowsNoProblem() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/plugins/github/connector"): .ok(control)
            case ("GET", "/plugins/github/connector/settings"): .ok(settingsJSON(tokenSet: false))
            case ("PATCH", "/plugins/github/connector/settings"): .ok(settingsJSON(tokenSet: false))
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let connector = try model(scripted)
        await connector.reload()

        await connector.changeSetting("owner", to: "withmarfa")

        #expect(scripted.writes.first?.json?["owner"] as? String == "withmarfa")
        #expect(connector.draft.values["owner"] == nil)
        #expect(connector.settingProblems["owner"] == nil)
    }

    @Test func aSwitchSendsOnlyItselfAndLeavesWhatWasTypedUnsent() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/plugins/github/connector"): .ok(control)
            case ("GET", "/plugins/github/connector/settings"): .ok(everyKindJSON)
            case ("PATCH", "/plugins/github/connector/settings"):
                .ok(everyKindJSON.replacingOccurrences(of: "\"value\":false", with: "\"value\":true"))
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let connector = try model(scripted)
        await connector.reload()
        connector.draft.secrets["token"] = "ghp_half"
        connector.draft.values["limit"] = "ten"

        await connector.changeSetting("drafts", to: "true")

        let sent = try #require(scripted.writes.first)
        #expect(scripted.writes.count == 1)
        #expect(sent.json?.keys.sorted() == ["drafts"])
        #expect(sent.json?["drafts"] as? Bool == true)
        #expect(!sent.text.contains("ghp_half"))
        #expect(connector.draft.secrets == ["token": "ghp_half"])
        #expect(connector.draft.values == ["limit": "ten"])
        #expect(connector.secretsToEnterAgain.isEmpty)
        #expect(connector.choosing.isEmpty)
        let drafts = try #require(connector.settings?.settings.first { $0.name == "drafts" })
        #expect(drafts.state == .plain(value: .bool(true), defaultValue: nil, isSet: true))
    }

    @Test func aRefusedPopUpGoesBackAndSaysWhyUnderTheRowTheRefusalNames() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/plugins/github/connector"): .ok(control)
            case ("GET", "/plugins/github/connector/settings"): .ok(everyKindJSON)
            case ("PATCH", "/plugins/github/connector/settings"):
                .refusal(
                    400, "validation_error", "refused",
                    details: "{\"errors\":[{\"path\":\"limit\",\"code\":\"invalid\",\"message\":\"limit is too low\"}]}"
                )
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let connector = try model(scripted)
        await connector.reload()

        await connector.changeSetting("order", to: "oldest")

        #expect(scripted.writes.first?.json?.keys.sorted() == ["order"])
        #expect(connector.settingProblems == ["limit": "limit is too low"])
        #expect(connector.choosing["order"] == nil, "The pop-up shows the Marfa's value again.")
        #expect(connector.problem == nil)
        #expect(!connector.hasUnsavedDraft)
    }

    @Test func aRefusalNamingNoRowIsSaidUnderTheSwitch() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/plugins/github/connector"): .ok(control)
            case ("GET", "/plugins/github/connector/settings"): .ok(everyKindJSON)
            case ("PATCH", "/plugins/github/connector/settings"):
                .refusal(400, "validation_error", "drafts cannot change now", details: "{\"errors\":[]}")
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let connector = try model(scripted)
        await connector.reload()

        await connector.changeSetting("drafts", to: "true")

        #expect(connector.settingProblems == ["drafts": "drafts cannot change now"])
        connector.clearRefusals()
        #expect(connector.settingProblems.isEmpty)
    }

    @Test func aSecretOfOnlyWhitespaceIsNeverSent() async throws {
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
        connector.draft.secrets["token"] = " \n\t "

        #expect(await connector.saveSecret("token") == false)
        #expect(scripted.writes.isEmpty)
        #expect(connector.settingProblems["token"] == Words.secretNothingEntered.string)
        #expect(connector.draft.secrets["token"] == " \n\t ")

        #expect(await connector.saveDraft() == nil)
        #expect(scripted.writes.isEmpty, "A quit sends no empty change.")
        #expect(connector.draft.isEmpty)
    }

    @Test func whatTheOwnerTypesWhileSettingsSaveStays() async throws {
        let gate = BlockingGate()
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/plugins/github/connector"): return .ok(control)
            case ("GET", "/plugins/github/connector/settings"): return .ok(settingsJSON(tokenSet: false))
            case ("PATCH", "/plugins/github/connector/settings"):
                gate.hold()
                return .ok(settingsJSON(tokenSet: true))
            default: return .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let connector = try model(scripted)
        await connector.reload()
        connector.draft.values["owner"] = "withmarfa"
        connector.draft.values["repo"] = "marfa"
        let saving = Task { await connector.saveSettings() }
        try await reach { gate.arrivals > 0 }
        connector.draft.values["owner"] = "withmarfa-next"
        connector.draft.secrets["token"] = "ghp_typed_during"
        gate.open()

        #expect(await saving.value)
        #expect(connector.draft.values == ["owner": "withmarfa-next"])
        #expect(connector.draft.secrets == ["token": "ghp_typed_during"])
        #expect(connector.hasUnsavedDraft)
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

    @Test func aRefusedKindSwitchGoesBackAndSaysWhyUnderItsRowAlone() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/plugins/github/connector"): .ok(control)
            case ("GET", "/plugins/github/connector/mapping"): .ok(mappingJSON(version: 3))
            case ("PUT", "/plugins/github/connector/mapping"):
                .refusal(400, "validation_error", "issue cannot be switched off")
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let connector = try model(scripted)
        await connector.reload()

        await connector.change(kind: "issue") { $0.enabled = false }

        #expect(connector.kindProblems["issue"] == "issue cannot be switched off")
        #expect(connector.problem == nil, "The reason is said under the row alone.")
        #expect(connector.mappingDraft?.kinds["issue"]?.enabled == nil)
        #expect(!connector.hasUnsavedMapping)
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

    @Test func aMappingTheOwnerLeftAloneFollowsTheMarfaAndIsNotSaved() async throws {
        let version = Mutex(3)
        let scripted = try await ScriptedMarfa.start { request in
            let current = version.withLock { $0 }
            return switch (request.method, request.path) {
            case ("GET", "/plugins/github/connector"): .ok(control)
            case ("GET", "/plugins/github/connector/mapping"):
                .ok("{\"version\":\(current),\"rewrites\":[],\"kinds\":{\"issue\":{\"target_type\":\"user.issue\"}}}")
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let connector = try model(scripted)
        await connector.reload()
        version.withLock { $0 = 4 }
        await connector.reload()

        #expect(connector.mappingDraft?.version == 4)
        #expect(!connector.hasUnsavedDraft)
        #expect(await connector.saveDraft() == nil)
        #expect(scripted.writes.isEmpty)
    }

    @Test func theMappingKeptAfterAConflictSavesOverTheCurrentVersion() async throws {
        let reads = Mutex(0)
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/plugins/github/connector"): .ok(control)
            case ("GET", "/plugins/github/connector/mapping"):
                .ok(
                    mappingJSON(
                        version: reads.withLock { read in
                            read += 1
                            return read == 1 ? 3 : 4
                        }))
            case ("PUT", "/plugins/github/connector/mapping"):
                request.json?["version"] as? Int == 4
                    ? .ok("{\"version\":5,\"rewrites\":[],\"kinds\":{\"issue\":{\"target_type\":\"user.mine\"}}}")
                    : .refusal(409, "connector_mapping_stale", "changed", details: "{\"version\":4}")
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let connector = try model(scripted)
        await connector.reload()
        var draft = try #require(connector.mappingDraft)
        draft.kinds["issue"]?.targetType = "user.mine"
        connector.mappingDraft = draft
        #expect(await connector.saveMapping() == false)

        connector.keepMyMapping()
        let saved = await connector.saveMapping()

        #expect(saved)
        #expect(scripted.writes.last?.json?["version"] as? Int == 4)
        #expect(connector.mapping?.version == 5)
        #expect(!connector.hasUnsavedMapping)
    }

    @Test func keepingMyMappingSendsBackNoKindTheOwnerLeftAlone() async throws {
        let reads = Mutex(0)
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/plugins/github/connector"): return .ok(control)
            case ("GET", "/plugins/github/connector/mapping"):
                let first = reads.withLock { read in
                    read += 1
                    return read == 1
                }
                return first
                    ? .ok(
                        #"{"version":3,"rewrites":[],"kinds":{"issue":{"target_type":"user.issue"},"pr":{"target_type":"user.pr"}}}"#
                    )
                    : .ok(
                        #"{"version":4,"rewrites":[],"kinds":{"issue":{"target_type":"user.issue"},"pr":{"target_type":"user.change"},"wiki":{"target_type":"user.page"}}}"#
                    )
            case ("PUT", "/plugins/github/connector/mapping"):
                return request.json?["version"] as? Int == 4
                    ? .ok(#"{"version":5,"rewrites":[],"kinds":{}}"#)
                    : .refusal(409, "connector_mapping_stale", "changed", details: "{\"version\":4}")
            default: return .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let connector = try model(scripted)
        await connector.reload()
        var draft = try #require(connector.mappingDraft)
        draft.kinds["issue"]?.targetType = "user.mine"
        connector.mappingDraft = draft
        #expect(await connector.saveMapping() == false)

        connector.keepMyMapping()
        #expect(await connector.saveMapping())

        let kinds = try #require(scripted.writes.last?.json?["kinds"] as? [String: [String: Any]])
        #expect(kinds["issue"]?["target_type"] as? String == "user.mine")
        #expect(kinds["pr"]?["target_type"] as? String == "user.change")
        #expect(kinds["wiki"]?["target_type"] as? String == "user.page")
    }

    @Test func everyConnectorPageIsRegisteredOnceAndItsDraftIsSavedBeforeAQuit() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/plugins/github/connector"): .ok(control)
            case ("GET", "/plugins/github/connector/settings"): .ok(settingsJSON(tokenSet: true))
            case ("PATCH", "/plugins/github/connector/settings"): .ok(settingsJSON(tokenSet: true))
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let unsaved = UnsavedText()
        let connectors = ConnectorsModel(
            context: OwnerContext(
                server: try scripted.server(), grants: FixedGrants.everything, instanceID: instance, unsaved: unsaved))
        let connector = connectors.model(forPlugin: "github")
        #expect(connectors.model(forPlugin: "github") === connector)
        #expect(unsaved.count == 1)
        await connector.reload()
        connector.draft.values["owner"] = "withmarfa"

        let report = await unsaved.flushAll(reportShown: true)

        #expect(report.canProceed)
        #expect(scripted.writes.first?.json?["owner"] as? String == "withmarfa")
        #expect(!connector.hasUnsavedDraft)
        connectors.closeModel(forPlugin: "github")
        #expect(unsaved.count == 0)
    }

    @Test func theVendorSignInAddressIsHandedOverAndNotKept() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("POST", "/plugins/github/connector/sign-in"):
                .ok(
                    #"{"id":"si-1","url":"https://github.com/login/oauth?state=SECRET-STATE","expires_at":"2026-12-06T12:00:00.000Z"}"#
                )
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let connector = try model(scripted)

        let url = await connector.startSignIn()

        #expect(url?.absoluteString.contains("SECRET-STATE") == true)
        var held = ""
        dump(connector, to: &held)
        #expect(!held.contains("SECRET-STATE"))
    }
}
