import Foundation
import Marfa
import MarfaAPI
import Testing

@testable import OwnerPages

private let instance = "01a1011b-b5e5-7be6-8f3b-77492475b5a4"

private func keyJSON(id: String, client: String? = nil, metadata: String = "{}", extensions: String = "{}") -> String {
    let client = client.map { "\"\($0)\"" } ?? "null"
    return """
        {"id":"\(id)","label":"\(id)","source":"\(id)","sources":["\(id)"],"permissions":["instance.read"],
         "oauth_client_id":\(client),"default_tier":"library","type_permissions":{"*":"write"},
         "extension_permissions":\(extensions),"edge_permissions":{"*":"read"},"metadata_permissions":\(metadata),
         "profile_permissions":{"name":"read"},"enforcement_override":null,"created_at":"2026-12-01T10:00:00.000Z",
         "expires_at":null,"last_used_at":null}
        """
}

private func signInJSON(_ id: String, kind: String = "key", mintedBy: String? = nil) -> String {
    let minted = mintedBy.map { "\"\($0)\"" } ?? "null"
    return """
        {"id":"\(id)","kind":"\(kind)","name":"\(id)","created_at":"2026-12-01T10:00:00.000Z","last_used_at":null,
         "expires_at":null,"minted_by":\(minted)}
        """
}

private func grantJSON(_ id: String, client: String) -> String {
    #"{"id":"\#(id)","kind":"app","client_id":"\#(client)","client_name":"\#(client)","origins":[],"scopes":["user.note:read","user.note:write"],"vendors":[],"status":"active","granted_at":"2026-12-01T10:00:00.000Z","last_used_at":null}"#
}

/// A Marfa reached with the key `k-own`, which the app `client-9` made through its grant `g-1`, beside a key `k-2` the
/// owner made and the app `client-2` with grant `g-2`. `currentKey` answers `nil` to refuse to say which key is the
/// app's own.
private func ownKeyMarfa(currentKey: String? = keyJSON(id: "k-own", client: "client-9")) async throws -> ScriptedMarfa {
    try await ScriptedMarfa.start { request in
        switch (request.method, request.path) {
        case ("GET", "/keys/current"):
            return currentKey.map { .ok($0) } ?? .refusal(500, "internal")
        case ("GET", "/keys"):
            return .ok("{\"data\":[\(keyJSON(id: "k-own", client: "client-9")),\(keyJSON(id: "k-2"))]}")
        case ("GET", "/grants"):
            return .ok("{\"data\":[\(grantJSON("g-1", client: "client-9")),\(grantJSON("g-2", client: "client-2"))]}")
        case ("GET", "/owner/sign-ins"):
            let rows = [
                signInJSON("k-own", mintedBy: "g-1"), signInJSON("k-2"), signInJSON("g-1", kind: "app"),
                signInJSON("g-2", kind: "app"), signInJSON("k-9", mintedBy: "g-2"),
            ]
            return .ok("{\"data\":[\(rows.joined(separator: ","))]}")
        case ("GET", "/profile"):
            return .ok(#"{"name":"Ada","username":"ada","email":null,"avatar":null}"#)
        case ("PATCH", let path) where path.hasPrefix("/keys/"):
            return .ok(keyJSON(id: String(path.dropFirst("/keys/".count))))
        case ("PATCH", "/grants/g-2"):
            return .ok(#"{"scopes":["user.note:read"],"revoked_keys":1}"#)
        case ("GET", _):
            return .ok("{\"data\":[]}")
        default:
            return .ok("{}")
        }
    }
}

@Suite(.timeLimit(.minutes(1)))
@MainActor
struct OwnKeyTests {
    // MARK: The owner's keys

    @Test func aNewKeyIsTheOwnersSoItOutlivesThisAppsAccess() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            request.method == "POST"
                ? .ok(String(keyJSON(id: "k-new").dropLast()) + ",\"key\":\"mk_x\"}") : .ok("{\"data\":[]}")
        }
        defer { scripted.stop() }
        let keys = KeysModel(
            context: OwnerContext(
                server: try scripted.server(), grants: FixedGrants.everything, instanceID: instance,
                clientID: "browser"))
        keys.choices.label = "Script"
        keys.choices.items = .read

        #expect(await keys.create() != nil)

        let sent = try #require(scripted.writes.first?.json)
        #expect(sent["owner_key"] as? Bool == true)
    }

    @Test func theSheetSaysWhenTheMarfaWouldRefuseAKeyThatIsTheOwners() async throws {
        let scripted = try await ownKeyMarfa()
        defer { scripted.stop() }
        let server = try scripted.server()
        let mintOnly = FixedGrants([.keysMint])

        let appWithoutManage = KeysModel(context: OwnerContext(server: server, grants: mintOnly, clientID: "browser"))
        #expect(appWithoutManage.ownerKeyRefused)
        let appWithManage = KeysModel(
            context: OwnerContext(server: server, grants: FixedGrants.everything, clientID: "browser"))
        #expect(!appWithManage.ownerKeyRefused)
        let unknown = KeysModel(context: OwnerContext(server: server, grants: UnknownGrants(), clientID: "browser"))
        #expect(!unknown.ownerKeyRefused)

        let appMadeKey = KeysModel(context: OwnerContext(server: server, grants: mintOnly))
        await appMadeKey.reload()
        #expect(appMadeKey.ownerKeyRefused)

        let owners = try await ownKeyMarfa(currentKey: keyJSON(id: "k-own"))
        defer { owners.stop() }
        let ownersKey = KeysModel(context: OwnerContext(server: try owners.server(), grants: mintOnly))
        await ownersKey.reload()
        #expect(!ownersKey.ownerKeyRefused)
    }

    // MARK: This app's own key

    @Test func theKeysPageNeitherRevokesNorNarrowsThisAppsOwnKey() async throws {
        let scripted = try await ownKeyMarfa()
        defer { scripted.stop() }
        let keys = KeysModel(
            context: OwnerContext(server: try scripted.server(), grants: FixedGrants.everything, instanceID: instance))
        await keys.reload()
        let own = try #require(keys.keys.first { $0.id == "k-own" })
        let other = try #require(keys.keys.first { $0.id == "k-2" })
        #expect(keys.isOwn(own) && !keys.isOwn(other))
        #expect(!keys.canChange(own) && keys.canChange(other))

        await keys.revoke(own)
        await keys.narrow(own, permissions: [])
        #expect(scripted.writes.isEmpty)

        await keys.narrow(other, permissions: [])
        await keys.revoke(other)
        #expect(scripted.writes.map(\.method) == ["PATCH", "DELETE"])
        #expect(scripted.writes.allSatisfy { $0.path == "/keys/k-2" })
    }

    @Test func theKeysPageChangesNoKeyWhileItCannotTellItsOwn() async throws {
        let scripted = try await ownKeyMarfa(currentKey: nil)
        defer { scripted.stop() }
        let keys = KeysModel(context: OwnerContext(server: try scripted.server(), grants: FixedGrants.everything))
        await keys.reload()
        let other = try #require(keys.keys.first { $0.id == "k-2" })
        #expect(!keys.canChange(other))

        await keys.revoke(other)
        #expect(scripted.writes.isEmpty)
    }

    @Test func theSignInsPageNeverRevokesTheKeysOfTheAppThatMadeThisAppsKey() async throws {
        let scripted = try await ownKeyMarfa()
        defer { scripted.stop() }
        let account = AccountModel(
            context: OwnerContext(server: try scripted.server(), grants: FixedGrants.everything, instanceID: instance))
        await account.reload()
        let maker = try #require(account.signIns.first { $0.id == "g-1" })
        let other = try #require(account.signIns.first { $0.id == "g-2" })
        #expect(!account.canRevokeKeys(of: maker) && account.canRevokeKeys(of: other))
        #expect(!account.canRevokeKeys(ofAll: .app))

        await account.end(maker, revokingKeys: true)
        await account.endAll(of: .app, revokingKeys: true)
        #expect(scripted.writes.isEmpty)

        await account.end(maker)
        let ended = try #require(scripted.writes.first)
        #expect(ended.path == "/owner/sign-ins/g-1")
        #expect(!ended.query.contains("revoke_keys=true"))
    }

    @Test func theSignInsPageRevokesNoAppsKeysWhileItCannotTellItsOwnKey() async throws {
        let scripted = try await ownKeyMarfa(currentKey: nil)
        defer { scripted.stop() }
        let account = AccountModel(context: OwnerContext(server: try scripted.server(), grants: FixedGrants.everything))
        await account.reload()
        let other = try #require(account.signIns.first { $0.id == "g-2" })
        #expect(!account.canRevokeKeys(of: other))
    }

    @Test func theAppsPageNeitherNarrowsNorRevokesTheKeysOfTheAppThatMadeThisAppsKey() async throws {
        let scripted = try await ownKeyMarfa()
        defer { scripted.stop() }
        let apps = AppsModel(context: OwnerContext(server: try scripted.server(), grants: FixedGrants.everything))
        await apps.reload()
        let maker = try #require(apps.grants.first { $0.id == "g-1" })
        let other = try #require(apps.grants.first { $0.id == "g-2" })
        #expect(apps.madeOwnKey(maker) && !apps.madeOwnKey(other))
        #expect(!apps.canNarrow(maker) && !apps.canRevokeKeys(of: maker))

        await apps.narrow(maker, to: ["user.note:read"])
        #expect(await apps.disconnect(maker, revokingKeys: true, removingData: false) == false)
        #expect(scripted.writes.isEmpty)

        #expect(await apps.disconnect(maker, revokingKeys: false, removingData: false))
        #expect(scripted.writes.map(\.path) == ["/grants/g-1"])
    }

    @Test func theAppsPageTreatsEveryAppAsTheMakerWhileItCannotTellItsOwnKey() async throws {
        let scripted = try await ownKeyMarfa(currentKey: nil)
        defer { scripted.stop() }
        let apps = AppsModel(context: OwnerContext(server: try scripted.server(), grants: FixedGrants.everything))
        await apps.reload()
        #expect(apps.grants.allSatisfy { !apps.canNarrow($0) && !apps.canRevokeKeys(of: $0) })
    }

    @Test func anOwnersKeyLeavesEveryAppFreeToNarrow() async throws {
        let scripted = try await ownKeyMarfa(currentKey: keyJSON(id: "k-own"))
        defer { scripted.stop() }
        let apps = AppsModel(context: OwnerContext(server: try scripted.server(), grants: FixedGrants.everything))
        await apps.reload()
        #expect(apps.grants.allSatisfy { apps.canNarrow($0) && apps.canRevokeKeys(of: $0) })
    }

    // MARK: Reading again

    @Test func givingAnAppLessAccessReadsTheKeysAndSignInsAgain() async throws {
        let scripted = try await ownKeyMarfa()
        defer { scripted.stop() }
        let context = OwnerContext(server: try scripted.server(), grants: FixedGrants.everything)
        let keys = KeysModel(context: context)
        let account = AccountModel(context: context, keys: keys)
        let apps = AppsModel(context: context, account: account)
        await apps.reload()

        await apps.narrow(try #require(apps.grants.first { $0.id == "g-2" }), to: ["user.note:read"])

        let narrowed = try #require(scripted.requests.firstIndex { $0.method == "PATCH" })
        let after = scripted.requests[narrowed...]
        #expect(after.contains { $0.method == "GET" && $0.path == "/owner/sign-ins" })
        #expect(after.contains { $0.method == "GET" && $0.path == "/keys" })
    }

    // MARK: Giving a key less access

    @Test func givingAKeyLessAccessSendsOnlyTheFamiliesItChanges() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/keys"):
                return .ok(
                    "{\"data\":[\(keyJSON(id: "k-2", metadata: #"{"types":"write"}"#, extensions: #"{"app.x":"read"}"#))]}"
                )
            case ("PATCH", _): return .ok(keyJSON(id: "k-2"))
            default: return .ok("{\"data\":[]}")
            }
        }
        defer { scripted.stop() }
        let keys = KeysModel(
            context: OwnerContext(server: try scripted.server(), grants: FixedGrants.everything, clientID: "browser"))
        await keys.reload()
        let key = try #require(keys.keys.first)

        var narrowing = KeyNarrowing(key: key)
        narrowing.items = .read
        await keys.narrow(key, permissions: narrowing.permissions, reach: narrowing.reach)

        let sent = try #require(scripted.writes.first?.json)
        #expect(sent["type_permissions"] as? [String: String] == ["*": "read"])
        #expect(sent["metadata_permissions"] == nil)
        #expect(sent["extension_permissions"] == nil)
        #expect(sent["edge_permissions"] == nil)
        #expect(sent["profile_permissions"] == nil)
        #expect(sent["permissions"] == nil)
        #expect(sent["narrow_only"] as? Bool == true)
    }
}
