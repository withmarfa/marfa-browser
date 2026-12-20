import Foundation
import Marfa
import MarfaAPI
import Synchronization
import Testing

@testable import OwnerPages

private let instance = "01a1011b-b5e5-7be6-8f3b-77492475b5a4"

private func configJSON(revision: String, strict: [String] = [], withoutWriter: [String] = []) -> String {
    let levers =
        strict.isEmpty ? "{}" : "{\"strict_mode\":{\"types\":[\(strict.map { "\"\($0)\"" }.joined(separator: ","))]}}"
    let missing = withoutWriter.map { "\"\($0)\"" }.joined(separator: ",")
    return
        "{\"instance_id\":\"\(instance)\",\"enforcement\":\(levers),\"enforcement_revision\":\"\(revision)\",\"types_without_writer\":[\(missing)],\"secrets_set\":[\"object_store_secret_access_key\"]}"
}

private let listing = "{\"data\":[],\"rules\":[],\"start_only\":[]}"

@MainActor
private func model(_ scripted: ScriptedMarfa, grants: any OwnerGrants = FixedGrants.everything) throws -> SettingsModel
{
    SettingsModel(context: OwnerContext(server: try scripted.server(), grants: grants, instanceID: instance))
}

@Suite(.timeLimit(.minutes(1)))
@MainActor
struct SettingsModelTests {
    @Test func aWriteRuleChangeSendsTheRevisionTheOwnerReadAndNamesTypesLeftWithoutAWriter() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/config/settings"): .ok(listing)
            case ("GET", "/config"): .ok(configJSON(revision: "r1"))
            case ("PATCH", "/config"):
                .ok(configJSON(revision: "r2", strict: ["user.note"], withoutWriter: ["user.note"]))
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let settings = try model(scripted)
        await settings.reload()
        var draft = try #require(settings.enforcementDraft)
        draft.levers.strictMode = ["user.note"]
        settings.enforcementDraft = draft
        #expect(settings.hasUnsavedDraft)

        let saved = await settings.saveEnforcement(confirmingWith: nil)

        let sent = try #require(scripted.writes.first)
        #expect(saved)
        #expect(sent.json?["enforcement_revision"] as? String == "r1")
        #expect(settings.typesLeftWithoutWriter == ["user.note"])
        #expect(settings.enforcementDraft?.revision == "r2")
        #expect(!settings.hasUnsavedDraft)
    }

    @Test func aChangedRuleKeepsTheDraftAndShowsWhatTheMarfaHoldsNow() async throws {
        let calls = ConfigReads()
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/config/settings"): .ok(listing)
            case ("GET", "/config"): .ok(calls.next())
            case ("PATCH", "/config"): .refusal(409, "version_conflict", "changed", details: "{\"revision\":\"r9\"}")
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let settings = try model(scripted)
        await settings.reload()
        var draft = try #require(settings.enforcementDraft)
        draft.levers.strictMode = ["user.mine"]
        settings.enforcementDraft = draft

        let saved = await settings.saveEnforcement(confirmingWith: nil)

        #expect(!saved)
        #expect(settings.problem?.isConflict == true)
        #expect(settings.problem?.currentRevision == "r9")
        #expect(settings.enforcementDraft?.levers.strictMode == ["user.mine"])
        #expect(settings.conflict?.enforcementRevision == "r9")
        #expect(settings.conflict?.enforcement.strictMode == ["user.theirs"])

        settings.useCurrent()
        #expect(settings.enforcementDraft?.levers.strictMode == ["user.theirs"])
        #expect(settings.enforcementDraft?.revision == "r9")
        #expect(settings.conflict == nil)
    }

    @Test func aRuleDraftReadBeforeAReloadSendsTheRevisionItWasReadAt() async throws {
        let held = Mutex(("r1", [String]()))
        let scripted = try await ScriptedMarfa.start { request in
            let (revision, strict) = held.withLock { $0 }
            switch (request.method, request.path) {
            case ("GET", "/config/settings"): return .ok(listing)
            case ("GET", "/config"): return .ok(configJSON(revision: revision, strict: strict))
            case ("PATCH", "/config"):
                return .refusal(409, "version_conflict", "changed", details: "{\"revision\":\"\(revision)\"}")
            default: return .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let settings = try model(scripted)
        await settings.reload()
        var draft = try #require(settings.enforcementDraft)
        draft.levers.strictMode = ["user.mine"]
        settings.enforcementDraft = draft
        held.withLock { $0 = ("r2", ["user.theirs"]) }
        await settings.reload()

        #expect(await settings.saveEnforcement(confirmingWith: nil) == false)

        #expect(scripted.writes.first?.json?["enforcement_revision"] as? String == "r1")
        #expect(settings.enforcementDraft?.levers.strictMode == ["user.mine"])
    }

    @Test func aRuleDraftTheOwnerLeftAloneIsNotSavedAndFollowsTheMarfa() async throws {
        let held = Mutex(("r1", [String]()))
        let scripted = try await ScriptedMarfa.start { request in
            let (revision, strict) = held.withLock { $0 }
            switch (request.method, request.path) {
            case ("GET", "/config/settings"): return .ok(listing)
            case ("GET", "/config"): return .ok(configJSON(revision: revision, strict: strict))
            default: return .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let settings = try model(scripted)
        await settings.reload()
        held.withLock { $0 = ("r2", ["user.theirs"]) }
        await settings.reload()

        #expect(!settings.hasUnsavedDraft)
        #expect(await settings.saveDraft() == nil)
        #expect(scripted.writes.isEmpty)
        #expect(settings.enforcementDraft?.revision == "r2")
        #expect(settings.enforcementDraft?.levers.strictMode == ["user.theirs"])
    }

    @Test func theRulesKeptAfterAConflictSaveOverTheCurrentRevision() async throws {
        let calls = ConfigReads()
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/config/settings"): return .ok(listing)
            case ("GET", "/config"): return .ok(calls.next())
            case ("PATCH", "/config"):
                return request.json?["enforcement_revision"] as? String == "r9"
                    ? .ok(configJSON(revision: "r10", strict: ["user.mine"]))
                    : .refusal(409, "version_conflict", "changed", details: "{\"revision\":\"r9\"}")
            default: return .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let settings = try model(scripted)
        await settings.reload()
        var draft = try #require(settings.enforcementDraft)
        draft.levers.strictMode = ["user.mine"]
        settings.enforcementDraft = draft
        #expect(await settings.saveEnforcement(confirmingWith: nil) == false)

        settings.keepMine()
        let saved = await settings.saveEnforcement(confirmingWith: nil)

        #expect(saved)
        #expect(scripted.writes.last?.json?["enforcement_revision"] as? String == "r9")
        #expect(settings.enforcementDraft?.revision == "r10")
        #expect(settings.conflict == nil)
    }

    @Test func aSecretSettingIsToldAsSetAndNeverReadBack() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/config/settings"):
                .ok(
                    "{\"data\":[{\"key\":\"object_store_secret_access_key\",\"description\":\"d\",\"value\":null,\"default\":null,\"stored\":null,\"rule\":\"none\",\"together\":[],\"secret\":true,\"set\":true}],\"rules\":[],\"start_only\":[]}"
                )
            case ("GET", "/config"): .ok(configJSON(revision: "r1"))
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let settings = try model(scripted)
        await settings.reload()

        #expect(settings.isSet(ConfigKey<String>.objectStoreSecretAccessKey))
        #expect(settings.value(ConfigKey<String>.objectStoreSecretAccessKey) == nil)
    }

    @Test func aSettingLeftAtItsDefaultShowsTheValueTheMarfaRunsOn() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/config/settings"):
                .ok(
                    "{\"data\":[{\"key\":\"rate_limit_requests\",\"description\":\"d\",\"value\":300,\"default\":300,\"stored\":null,\"rule\":\"none\",\"together\":[],\"secret\":false},{\"key\":\"rate_limit_enabled\",\"description\":\"d\",\"value\":true,\"default\":true,\"stored\":null,\"rule\":\"none\",\"together\":[],\"secret\":false}],\"rules\":[],\"start_only\":[]}"
                )
            case ("GET", "/config"): .ok(configJSON(revision: "r1"))
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let settings = try model(scripted)
        await settings.reload()

        #expect(settings.value(ConfigKey<Int>.rateLimitRequests) == 300)
        #expect(settings.value(ConfigKey<Bool>.rateLimitEnabled) == true)
        #expect(settings.shownText("rate_limit_requests") == "300")
    }

    @Test func aMissingPermissionHidesTheChangeWithoutACall() async throws {
        let scripted = try await ScriptedMarfa.start { _ in .refusal(403, "forbidden") }
        defer { scripted.stop() }
        let settings = try model(scripted, grants: FixedGrants([.instanceRead]))

        #expect(!settings.canChange)
        let changed = await settings.set(.allowPrivateAddresses, to: true, confirmingWith: nil)

        #expect(!changed)
        #expect(scripted.writes.isEmpty)
    }

    @Test func aRefusedSettingSaysWhyAndKeepsNothingHalfDone() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/config/settings"): .ok(listing)
            case ("GET", "/config"): .ok(configJSON(revision: "r1"))
            case ("PATCH", "/config"): .refusal(400, "invalid_config", "heartbeat_url must be https")
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let settings = try model(scripted)
        await settings.reload()

        let changed = await settings.set(.heartbeatUrl, to: "http://x", confirmingWith: nil)

        #expect(!changed)
        #expect(settings.problem != nil)
        #expect(settings.config?.enforcementRevision == "r1")
    }

    @Test func offlineSaysTheTaskNeedsAConnection() async throws {
        let url = try ScriptedMarfa.gone()
        let settings = SettingsModel(
            context: OwnerContext(
                server: try Server(url: url, key: "mk_test"), grants: FixedGrants.everything, instanceID: instance))
        await settings.reload()

        let failure = try #require(settings.load.failure)
        #expect(failure == .offline)
        #expect(failure.message.localizedCaseInsensitiveContains("connect"))
    }
}

private final class ConfigReads: @unchecked Sendable {
    private let lock = NSLock()
    private var reads = 0
    func next() -> String {
        lock.lock()
        defer { lock.unlock() }
        reads += 1
        return reads == 1 ? configJSON(revision: "r1") : configJSON(revision: "r9", strict: ["user.theirs"])
    }
}
