import BrowserCore
import Foundation
import Marfa
import MarfaAPI
import Synchronization
import TestSupport
import Testing

@testable import OwnerPages

private let instance = "01a1011b-b5e5-7be6-8f3b-77492475b5a4"

private func keyJSON(
    id: String = "k-1", label: String = "Reader", source: String = "reader", types: String = "{}"
) -> String {
    """
    {"id":"\(id)","label":"\(label)","source":"\(source)","sources":["\(source)"],"permissions":["instance.read"],
     "oauth_client_id":null,"default_tier":"library","type_permissions":\(types),"extension_permissions":{},
     "edge_permissions":{},"metadata_permissions":{},"profile_permissions":{},"enforcement_override":null,
     "created_at":"2026-12-01T10:00:00.000Z","expires_at":null,"last_used_at":null}
    """
}

@MainActor
private func model(_ scripted: ScriptedMarfa, grants: any OwnerGrants = FixedGrants.everything) throws -> KeysModel {
    KeysModel(
        context: OwnerContext(server: try scripted.server(), grants: grants, instanceID: instance, clientID: "browser"))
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
        let shown = try #require(await keys.make())

        #expect(shown.value == value)
        #expect(keys.draft.isEmpty)
        var dumped = ""
        dump(shown, to: &dumped)
        #expect(!dumped.contains(value))
        #expect(!"\(String(describing: shown))\(String(reflecting: shown))".contains(value))

        await keys.reload()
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
        #expect(await keys.make() == nil)

        #expect(keys.draft.label == "Reader" && keys.draft.source == "reader")
        #expect(keys.draft.permissions == [.instanceRead])
        #expect(keys.hasUnsavedDraft)
        #expect(keys.problem?.message.isEmpty == false)
    }

    @Test func whatTheOwnerChangesWhileAKeyIsMadeStays() async throws {
        let gate = BlockingGate()
        let scripted = try await ScriptedMarfa.start { request in
            guard request.method == "POST" else { return .ok("{\"data\":[]}") }
            gate.hold()
            return .ok(String(keyJSON().dropLast()) + ",\"key\":\"mk_x\"}")
        }
        defer { scripted.stop() }
        let keys = try model(scripted)
        keys.draft.label = "Reader"
        keys.draft.source = "reader"
        keys.draft.permissions = [.instanceRead]
        let making = Task { await keys.make() }
        try await reach { gate.arrivals > 0 }
        keys.draft.label = "Writer"
        gate.open()

        #expect(await making.value != nil)
        #expect(keys.draft.label == "Writer")
        #expect(keys.draft.source.isEmpty)
        #expect(keys.draft.permissions.isEmpty)
        #expect(keys.hasUnsavedDraft)
    }

    @Test func aKeyThatReachesNothingIsNotOffered() async throws {
        let scripted = try await ScriptedMarfa.start { _ in .ok("{\"data\":[]}") }
        defer { scripted.stop() }
        let keys = try model(scripted)
        keys.draft.label = "Nothing"
        keys.draft.source = "nothing"
        keys.draft.reach.types = ["user.note": .none]
        keys.draft.reach.edges = ["*": .none]

        #expect(!keys.canSubmitDraft)
        #expect(await keys.make() == nil)
        #expect(scripted.writes.isEmpty)

        keys.draft.reach.metadata = ["types": .read]
        #expect(keys.canSubmitDraft)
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
        #expect(await keys.make() == nil)
        #expect(scripted.requests.isEmpty)
    }

    @Test func aNewKeyReachesWhatTheOwnerChose() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            request.method == "POST"
                ? .ok(String(keyJSON(types: #"{"user.note":"write"}"#).dropLast()) + ",\"key\":\"mk_x\"}")
                : .ok("{\"data\":[]}")
        }
        defer { scripted.stop() }
        let keys = try model(scripted)
        keys.draft.label = "Notes"
        keys.draft.source = "notes"
        keys.draft.reach.types = ["user.note": .write]
        keys.draft.reach.edges = ["*": .read]
        #expect(keys.canSubmitDraft)

        #expect(await keys.make() != nil)

        let sent = try #require(scripted.writes.first?.json)
        #expect(sent["type_permissions"] as? [String: String] == ["user.note": "write"])
        #expect(sent["edge_permissions"] as? [String: String] == ["*": "read"])
        #expect(sent["metadata_permissions"] as? [String: String] == [:])
        #expect(sent["permissions"] as? [String] == [])
    }

    @Test func aKeyThatWouldReachAndHoldNothingIsNotOffered() async throws {
        let scripted = try await ScriptedMarfa.start { _ in .ok("{\"data\":[]}") }
        defer { scripted.stop() }
        let keys = try model(scripted)
        keys.draft.label = "Nothing"
        keys.draft.source = "nothing"
        #expect(!keys.canSubmitDraft)
        #expect(await keys.make() == nil)
        #expect(scripted.writes.isEmpty)
    }

    @Test func aKeyIsNarrowedByWhatItReaches() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch request.method {
            case "PATCH": .ok(keyJSON(types: #"{"user.note":"read"}"#))
            default: .ok("{\"data\":[\(keyJSON(types: #"{"*":"write"}"#))]}")
            }
        }
        defer { scripted.stop() }
        let keys = try model(scripted)
        await keys.reload()
        let key = try #require(keys.keys.first)
        var reach = KeyReach(key)
        #expect(reach.types == ["*": .write])
        reach.types = ["user.note": .read]

        await keys.narrow(key, reach: reach)

        let sent = try #require(scripted.writes.first?.json)
        #expect(sent["narrow_only"] as? Bool == true)
        #expect(sent["type_permissions"] as? [String: String] == ["user.note": "read"])
        #expect(keys.keys.first?.typePermissions == ["user.note": .read])
    }

    @Test(arguments: [
        ("config.manage", FixedGrants.everything as any OwnerGrants),
        ("audit.read", UnknownGrants() as any OwnerGrants),
        ("user.note:write", UnknownGrants() as any OwnerGrants),
    ])
    func aNarrowingRefusedAsAWideningReadsTheKeysAgain(scope: String, grants: any OwnerGrants) async throws {
        let changedElsewhere = Mutex(false)
        let scripted = try await ScriptedMarfa.start { request in
            switch request.method {
            case "PATCH":
                changedElsewhere.withLock { $0 = true }
                return .refusal(403, "forbidden", "refused", details: "{\"required_scope\":\"\(scope)\"}")
            default:
                let types = changedElsewhere.withLock { $0 } ? #"{"user.note":"read"}"# : #"{"*":"write"}"#
                return .ok("{\"data\":[\(keyJSON(types: types))]}")
            }
        }
        defer { scripted.stop() }
        let keys = try model(scripted, grants: grants)
        await keys.reload()
        let key = try #require(keys.keys.first)
        var reach = KeyReach(key)
        reach.types = ["user.note": .write]

        await keys.narrow(key, reach: reach)

        #expect(keys.keys.first?.typePermissions == ["user.note": .read])
        let problem = try #require(keys.problem)
        #expect(!problem.offersSignIn)
        #expect(problem.message.contains("changed somewhere else"))
    }

    @Test func aNarrowingRefusedForWantOfKeyPermissionsStillOffersTheSheet() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            request.method == "PATCH"
                ? .refusal(403, "forbidden", "refused", details: #"{"required_scope":"keys.manage"}"#)
                : .ok("{\"data\":[\(keyJSON())]}")
        }
        defer { scripted.stop() }
        let keys = try model(scripted, grants: UnknownGrants())
        await keys.reload()

        await keys.narrow(try #require(keys.keys.first), permissions: [])

        #expect(keys.problem == .notPermitted("keys.manage"))
    }

    @Test func aKeyTheOwnerIsChoosingStopsAQuitAndIsNotMadeBehindTheirBack() async throws {
        let scripted = try await ScriptedMarfa.start { _ in .ok("{\"data\":[]}") }
        defer { scripted.stop() }
        let unsaved = UnsavedText()
        let keys = KeysModel(
            context: OwnerContext(server: try scripted.server(), grants: FixedGrants.everything, unsaved: unsaved))
        keys.registerDrafts()
        keys.draft.label = "Half made"

        let report = await unsaved.flushAll(reportShown: true)

        #expect(!report.canProceed)
        #expect(scripted.writes.isEmpty)
        #expect(keys.draft.label == "Half made")
    }

    @Test func aNewKeyCanHoldOnlyWhatTheSignInHolds() async throws {
        let scripted = try await ScriptedMarfa.start { _ in .ok("{\"data\":[]}") }
        defer { scripted.stop() }
        let keys = try model(scripted, grants: FixedGrants([.keysMint, .instanceRead]))
        #expect(Set(keys.grantablePermissions) == [.keysMint, .instanceRead])
    }
}
