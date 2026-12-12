import Foundation
import Marfa
import MarfaAPI
import Synchronization
import Testing

@testable import OwnerPages

private let keyRow = """
    {"id":"k-1","label":"Reader","source":"reader","sources":["reader"],"permissions":["audit.read"],
     "oauth_client_id":null,"default_tier":"library","type_permissions":{},"extension_permissions":{},
     "edge_permissions":{},"metadata_permissions":{},"profile_permissions":{},"enforcement_override":null,
     "created_at":"2026-12-01T10:00:00.000Z","expires_at":null,"last_used_at":null}
    """

private final class Asked: Sendable {
    private let held = Mutex<[Set<InstancePermission>]>([])
    var all: [Set<InstancePermission>] { held.withLock { $0 } }
    func add(_ permissions: Set<InstancePermission>) { held.withLock { $0.append(permissions) } }
}

/// A refusal is offered a sign-in only where signing in again could give what was missing.
@Suite(.timeLimit(.minutes(1)))
@MainActor
struct SignInSheetTests {
    private func keys(
        refusingWith scope: String, grants: any OwnerGrants, asked: Asked
    ) async throws -> (KeysModel, ScriptedMarfa) {
        let scripted = try await ScriptedMarfa.start { request in
            request.method == "GET"
                ? .ok("{\"data\":[\(keyRow)]}")
                : .refusal(403, "forbidden", "refused", details: "{\"required_scope\":\"\(scope)\"}")
        }
        let model = KeysModel(
            context: OwnerContext(
                server: try scripted.server(), grants: grants, clientID: "browser",
                allowMore: { asked.add($0) }))
        await model.reload()
        return (model, scripted)
    }

    @Test func aScopeNoOwnerSignInGivesOffersNoSheetAndSaysWhatIsRefused() async throws {
        let asked = Asked()
        let ownerSignIn = FixedGrants(Set(OwnerAccess.permissions), scopes: Set(OwnerAccess.scopes))
        let (keys, scripted) = try await keys(refusingWith: "user.note:write", grants: ownerSignIn, asked: asked)
        defer { scripted.stop() }

        await keys.revoke(try #require(keys.keys.first))

        #expect(asked.all.isEmpty)
        let failure = try #require(keys.problem)
        #expect(!failure.offersSignIn)
        #expect(failure.message.contains("user.note:write"))
    }

    @Test func aScopeTheSignInLeftOutOffersTheSheet() async throws {
        let asked = Asked()
        let withoutContentWrite = FixedGrants(
            Set(OwnerAccess.permissions), scopes: Set(OwnerAccess.scopes).subtracting(["content:write"]))
        let (keys, scripted) = try await keys(
            refusingWith: "common.ticket:write", grants: withoutContentWrite, asked: asked)
        defer { scripted.stop() }

        await keys.revoke(try #require(keys.keys.first))

        #expect(asked.all == [[]])
        #expect(keys.problem == .notPermitted("common.ticket:write"))
        #expect(keys.problem?.offersSignIn == true)
    }

    @Test func aScopeRefusedToACredentialThatDoesNotSayWhatItHoldsOffersTheSheet() async throws {
        let asked = Asked()
        let (keys, scripted) = try await keys(
            refusingWith: "common.ticket:write", grants: UnknownGrants(), asked: asked)
        defer { scripted.stop() }

        await keys.revoke(try #require(keys.keys.first))

        #expect(asked.all == [[]])
        #expect(keys.problem?.offersSignIn == true)
    }

    @Test func aNarrowingTheMarfaCountsAsAWideningOffersNoSheetForAPermissionAlreadyHeld() async throws {
        let asked = Asked()
        let (keys, scripted) = try await keys(
            refusingWith: "instance.read", grants: FixedGrants.everything, asked: asked)
        defer { scripted.stop() }

        await keys.narrow(try #require(keys.keys.first), permissions: [KeyPermission.instanceRead])

        #expect(asked.all.isEmpty)
        let failure = try #require(keys.problem)
        #expect(!failure.offersSignIn)
        #expect(failure.message != OwnerFailure.notPermitted("instance.read").message)
    }

    @Test func aPermissionTheSignInLacksStillOffersTheSheet() async throws {
        let asked = Asked()
        let (keys, scripted) = try await keys(
            refusingWith: "keys.manage", grants: FixedGrants([.keysMint, .instanceRead]), asked: asked)
        defer { scripted.stop() }

        await keys.revoke(try #require(keys.keys.first))

        #expect(asked.all == [[.keysManage]])
        #expect(keys.problem?.offersSignIn == true)
    }
}
