import Foundation
import Marfa
import MarfaAPI
import Testing

@testable import OwnerPages

private let keyRow = """
    {"id":"k-1","label":"Reader","source":"reader","sources":["reader"],"permissions":["audit.read"],
     "oauth_client_id":null,"default_tier":"library","type_permissions":{},"extension_permissions":{},
     "edge_permissions":{},"metadata_permissions":{},"profile_permissions":{},"enforcement_override":null,
     "created_at":"2026-12-01T10:00:00.000Z","expires_at":null,"last_used_at":null}
    """

@MainActor private final class Asked {
    var times = 0
}

private let extensionScopes: Set<String> = ["extension.*:read", "extension.*:write"]

/// A refusal is offered a sign-in only where signing in again could give what was missing.
@Suite(.timeLimit(.minutes(1)))
@MainActor
struct SignInSheetTests {
    private let asked = Asked()

    private func keys(
        refusingWith details: String, grants: any OwnerGrants, clientID: String? = "browser"
    ) async throws -> (KeysModel, ScriptedMarfa) {
        let scripted = try await ScriptedMarfa.start { request in
            request.method == "GET"
                ? .ok("{\"data\":[\(keyRow)]}") : .refusal(403, "forbidden", "refused", details: details)
        }
        let model = KeysModel(
            context: OwnerContext(
                server: try scripted.server(), grants: grants, clientID: clientID,
                allowMore: { _ in asked.times += 1 }))
        await model.reload()
        return (model, scripted)
    }

    /// Why a new key was refused to a sign-in that holds all an owner's app asks for but `lacked`.
    private func refusal(
        with details: String, lacking lacked: Set<String> = [], clientID: String? = "browser"
    ) async throws -> OwnerFailure {
        let grants = FixedGrants(
            Set(OwnerAccess.permissions), scopes: Set(OwnerAccess.scopes).subtracting(lacked))
        let (keys, scripted) = try await keys(refusingWith: details, grants: grants, clientID: clientID)
        defer { scripted.stop() }
        keys.choices.label = "Reader"
        #expect(await keys.create() == nil)
        return try #require(keys.problem)
    }

    @Test(arguments: [
        ("type", "*", "Your items"), ("type", "user.*", "Your custom types"), ("type", "core.*", "Built-in types"),
        ("type", "common.*", "Shared types"), ("type", "app.*", "Every app’s own data"),
        ("type", "app.cursor.*", "cursor’s own data"), ("type", "system.*", "All types under system"),
        ("type", "core.note", "core.note"), ("edge_type", "*", "Links between items"),
        ("edge_type", "app.*", "Links under app"), ("edge_type", "about", "edge.about"),
        ("extension", "*", "Details apps keep on your items"),
        ("extension", "app.cursor", "Details kept under app.cursor"), ("metadata", "*", "Definitions on your server"),
        ("metadata", "types", "Custom data types"), ("metadata", "edge_types", "Custom relationship types"),
        ("profile", "*", "Your profile"), ("profile", "name", "Name"), ("profile", "username", "Username"),
        ("profile", "email", "Email address"), ("profile", "avatar", "Avatar"),
    ])
    func aRefusalNamesTheAccessAsTheApprovalPageDoes(kind: String, name: String, title: String) async throws {
        let failure = try await refusal(
            with: #"{"grant":{"kind":"\#(kind)","name":"\#(name)","level":"write"}}"#)
        #expect(failure.message.contains("“\(title): Read and Edit”"))
    }

    @Test(arguments: [
        (#"{"required_scope":"extension.app.cursor:write"}"#, "“extension.app.cursor:write”"),
        (
            #"{"required_scope":"planet.mars:write","grant":{"kind":"planet","name":"mars","level":"write"}}"#,
            "“planet.mars:write”"
        ),
        (
            #"{"required_scope":"user.note:admin","grant":{"kind":"type","name":"user.note","level":"admin"}}"#,
            "“user.note:admin”"
        ),
        (#"{"grant":{"kind":"planet","name":"mars","level":"write"}}"#, Words.permissionNotAllowed.string),
    ])
    func aRefusalWithNoGrantThisBuildKnowsKeepsTheScopesOwnText(details: String, words: String) async throws {
        #expect(try await refusal(with: details).message.contains(words))
    }

    @Test(
        arguments: [
            ("extension.app.cursor:write", extensionScopes, true), ("extension.app.cursor:write", [], false),
            ("user.note:write", extensionScopes, false), ("system.*:read", extensionScopes, false),
            ("common.ticket:write", ["content:write"], true), ("app.cursor.run:write", ["content:write"], false),
            ("metadata.types:read", ["metadata:write"], true), ("profile.email:write", ["profile:write"], true),
            ("profile.username:write", ["profile:write"], false), ("*:write", ["content:write"], true),
            ("*:read", ["content:read", "content:write"], true),
        ] as [(String, Set<String>, Bool)])
    func aSignInIsOfferedOnlyWhereItGivesTheAccessThatWasRefused(
        refused: String, lacked: Set<String>, offered: Bool
    ) async throws {
        let failure = try await refusal(with: #"{"required_scope":"\#(refused)"}"#, lacking: lacked)
        #expect(asked.times == (offered ? 1 : 0))
        #expect(failure.offersSignIn == offered)
        #expect(failure.message.contains(refused))
    }

    @Test func aKeyIsNotOfferedASignInForAccess() async throws {
        _ = try await refusal(
            with: #"{"required_scope":"extension.app.cursor:write"}"#, lacking: extensionScopes, clientID: nil)
        #expect(asked.times == 0)
    }

    @Test func aScopeRefusedToACredentialThatDoesNotSayWhatItHoldsOffersTheSheet() async throws {
        let (keys, scripted) = try await keys(
            refusingWith: #"{"required_scope":"common.ticket:write"}"#, grants: UnknownGrants())
        defer { scripted.stop() }

        await keys.revoke(try #require(keys.keys.first))

        #expect(asked.times == 1)
        #expect(keys.problem?.offersSignIn == true)
    }

    @Test func aNarrowingTheMarfaCountsAsAWideningOffersNoSheetForAPermissionAlreadyHeld() async throws {
        let (keys, scripted) = try await keys(
            refusingWith: #"{"required_scope":"instance.read"}"#, grants: FixedGrants.everything)
        defer { scripted.stop() }

        await keys.narrow(try #require(keys.keys.first), permissions: [KeyPermission.instanceRead])

        #expect(asked.times == 0)
        let failure = try #require(keys.problem)
        #expect(!failure.offersSignIn)
        #expect(failure.message != OwnerFailure.notPermitted("instance.read").message)
    }

    @Test func aPermissionTheSignInLacksStillOffersTheSheet() async throws {
        let (keys, scripted) = try await keys(
            refusingWith: #"{"required_scope":"keys.manage"}"#, grants: FixedGrants([.keysMint, .instanceRead]))
        defer { scripted.stop() }

        await keys.revoke(try #require(keys.keys.first))

        #expect(asked.times == 1)
        #expect(keys.problem == .notPermitted("keys.manage"))
    }
}
