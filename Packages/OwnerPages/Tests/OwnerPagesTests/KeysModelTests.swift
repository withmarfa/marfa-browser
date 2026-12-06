import Foundation
import Marfa
import MarfaAPI
import Testing

@testable import OwnerPages

private let instance = "01a1011b-b5e5-7be6-8f3b-77492475b5a4"

private func keyJSON(id: String = "k-1", label: String = "Reader", source: String = "reader") -> String {
    """
    {"id":"\(id)","label":"\(label)","source":"\(source)","sources":["\(source)"],"permissions":["instance.read"],
     "oauth_client_id":null,"default_tier":"library","type_permissions":{},"extension_permissions":{},
     "edge_permissions":{},"metadata_permissions":{},"profile_permissions":{},"enforcement_override":null,
     "created_at":"2026-12-01T10:00:00.000Z","expires_at":null,"last_used_at":null}
    """
}

@MainActor
private func model(_ scripted: ScriptedMarfa, grants: any OwnerGrants = FixedGrants.everything) throws -> KeysModel {
    KeysModel(context: OwnerContext(server: try scripted.server(), grants: grants, instanceID: instance))
}

@Suite(.timeLimit(.minutes(1)))
@MainActor
struct KeysModelTests {
    @Test func aKeysValueIsShownOnceAndNeverKept() async throws {
        let value = "mk_SENTINEL_0123456789abcdef0123456789abcdef"
        let scripted = try await ScriptedMarfa.start { request in
            if request.method == "POST" { return .ok(String(keyJSON().dropLast()) + ",\"key\":\"\(value)\"}") }
            return .ok("{\"data\":[\(keyJSON())]}")
        }
        defer { scripted.stop() }
        let keys = try model(scripted)
        keys.draft.label = "Reader"
        keys.draft.source = "reader"
        keys.draft.permissions = [.instanceRead]
        #expect(await keys.make())

        #expect(keys.shown?.value == value)
        #expect(keys.draft.isEmpty)
        var dumped = ""
        dump(keys.shown as Any, to: &dumped)
        #expect(!dumped.contains(value))
        #expect(!"\(String(describing: keys.shown))\(String(reflecting: keys.shown as Any))".contains(value))

        keys.finishShowing()
        #expect(keys.shown == nil)
        await keys.reload()
        #expect(keys.shown == nil)
        var model = ""
        dump(keys, to: &model)
        #expect(!model.contains(value))
    }

    @Test func aRefusedMakeKeepsWhatTheOwnerChoseAndSaysWhy() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            request.method == "POST"
                ? .refusal(409, "key_source_taken", "taken", details: "{\"source\":\"reader\"}") : .ok("{\"data\":[]}")
        }
        defer { scripted.stop() }
        let keys = try model(scripted)
        keys.draft.label = "Reader"
        keys.draft.source = "reader"
        keys.draft.permissions = [.instanceRead]
        #expect(await keys.make() == false)

        #expect(keys.draft.label == "Reader" && keys.draft.source == "reader")
        #expect(keys.draft.permissions == [.instanceRead])
        #expect(keys.hasUnsavedDraft)
        #expect(keys.shown == nil)
        #expect(keys.problem?.message.isEmpty == false)
    }

    @Test func aRevokeTheMarfaDoesNotKnowRemovesTheKeyFromThePage() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            request.method == "GET" ? .ok("{\"data\":[\(keyJSON())]}") : .refusal(404, "key_not_found")
        }
        defer { scripted.stop() }
        let keys = try model(scripted)
        await keys.reload()
        await keys.revoke(try #require(keys.keys.first))
        #expect(keys.keys.isEmpty)
        #expect(keys.problem?.isGone == true)
    }

    @Test func withoutKeyPermissionsNothingIsAskedOrChanged() async throws {
        let scripted = try await ScriptedMarfa.start { _ in .ok("{\"data\":[]}") }
        defer { scripted.stop() }
        let keys = try model(scripted, grants: FixedGrants([.webhooksManage]))
        #expect(!keys.canMake && !keys.canRevoke)
        #expect(keys.listAllowance.missing == .keysManage)
        keys.draft.label = "Reader"
        keys.draft.source = "reader"
        await keys.reload()
        #expect(await keys.make() == false)
        #expect(scripted.requests.isEmpty)
    }

    @Test func aNewKeyCanHoldOnlyWhatTheSignInHolds() async throws {
        let scripted = try await ScriptedMarfa.start { _ in .ok("{\"data\":[]}") }
        defer { scripted.stop() }
        let keys = try model(scripted, grants: FixedGrants([.keysMint, .instanceRead]))
        #expect(Set(keys.grantablePermissions) == [.keysMint, .instanceRead])
    }
}
