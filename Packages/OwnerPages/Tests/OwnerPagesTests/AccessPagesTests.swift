import AppKit
import BrowserDesign
import Foundation
import Marfa
import MarfaAPI
import Synchronization
import TestSupport
import Testing

@testable import OwnerPages

private let instance = "01a1011b-b5e5-7be6-8f3b-77492475b5a4"
private let profile = #"{"name":"Ada","username":"ada","email":"ada@example.com","avatar":null}"#

private func keyJSON(id: String, label: String = "Reader", types: String = "{}", metadata: String = "{}") -> String {
    """
    {"id":"\(id)","label":"\(label)","source":"reader","sources":["reader"],"permissions":["instance.read"],
     "oauth_client_id":null,"default_tier":"library","type_permissions":\(types),"extension_permissions":{},
     "edge_permissions":{},"metadata_permissions":\(metadata),"profile_permissions":{},"enforcement_override":null,
     "created_at":"2026-12-01T10:00:00.000Z","expires_at":null,"last_used_at":null}
    """
}

private func signInJSON(_ id: String, kind: String = "key", mintedBy: String? = nil) -> String {
    let minted = mintedBy.map { "\"\($0)\"" } ?? "null"
    return """
        {"id":"\(id)","kind":"\(kind)","name":"\(id)","created_at":"2026-12-01T10:00:00.000Z","last_used_at":null,
         "expires_at":null,"minted_by":\(minted)}
        """
}

/// A Marfa whose own key is `k-own`, holding the sign-ins `signIns`, that ends any sign-in it is asked to, and with
/// `revoke_keys` the keys it made.
private func signInsMarfa(_ signIns: [String]) async throws -> ScriptedMarfa {
    let held = Mutex(
        signIns.map { json -> (id: String, mintedBy: String?, json: String) in
            let object = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any] ?? [:]
            return (object["id"] as? String ?? "", object["minted_by"] as? String, json)
        })
    return try await ScriptedMarfa.start { request in
        switch (request.method, request.path) {
        case ("GET", "/profile"): return .ok(profile)
        case ("GET", "/owner/sign-ins"):
            return .ok("{\"data\":[\(held.withLock { $0.map(\.json) }.joined(separator: ","))]}")
        case ("GET", "/keys/current"): return .ok(keyJSON(id: "k-own"))
        case ("DELETE", let path):
            let id = String(path.split(separator: "/").last ?? "")
            let revoking = request.query.contains("revoke_keys=true")
            held.withLock { $0.removeAll { $0.id == id || (revoking && $0.mintedBy == id) } }
            return .ok("{}")
        default: return .ok("{\"data\":[]}")
        }
    }
}

@MainActor
private final class Pasteboard {
    var written: [String] = []
}

@Suite(.timeLimit(.minutes(1)))
@MainActor
struct AccessPagesTests {
    // MARK: New Key

    @Test func createIsOfferedOnlyOnceTheKeyHasALabel() async throws {
        let scripted = try await ScriptedMarfa.start { _ in .ok("{\"data\":[]}") }
        defer { scripted.stop() }
        let keys = KeysModel(context: OwnerContext(server: try scripted.server(), grants: FixedGrants.everything))

        #expect(!keys.canCreate)
        keys.choices.label = "   "
        #expect(!keys.canCreate)
        keys.choices.label = "Reader"
        #expect(keys.canCreate)
        #expect(
            await KeysModel(context: OwnerContext(server: try scripted.server(), grants: FixedGrants.everything))
                .create() == nil)
        #expect(scripted.writes.isEmpty)
    }

    @Test func theShownKeyIsNotKeptOnceTheSheetCloses() async throws {
        let value = "mk_SENTINEL_fedcba9876543210fedcba9876543210"
        let scripted = try await ScriptedMarfa.start { request in
            if request.method == "POST" {
                return .ok(String(keyJSON(id: "k-1").dropLast()) + ",\"key\":\"\(value)\"}")
            }
            return .ok("{\"data\":[\(keyJSON(id: "k-1"))]}")
        }
        defer { scripted.stop() }
        let keys = KeysModel(
            context: OwnerContext(server: try scripted.server(), grants: FixedGrants.everything, instanceID: instance))
        keys.choices.label = "Reader"
        // The sheet holds the value only while it shows; the model never has it.
        #expect(try #require(await keys.create()).value == value)
        #expect(keys.choices.isEmpty && keys.draft.isEmpty)

        keys.discardChoices()
        await keys.reload()
        var held = ""
        dump(keys, to: &held)
        #expect(!held.contains(value))
        #expect(!keys.hasUnsavedDraft)
    }

    @Test func theCopiedKeyIsMarkedForClipboardManagersToSkip() {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("marfa-browser-test-\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        KeyCopy.write("mk_value", to: pasteboard)

        #expect(pasteboard.string(forType: .string) == "mk_value")
        let types = Set(pasteboard.types ?? [])
        #expect(types.contains(NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")))
        #expect(types.contains(NSPasteboard.PasteboardType("org.nspasteboard.TransientType")))
    }

    @Test func copiedShowsForTwoSecondsAndThenResets() async throws {
        #expect(Motion.confirmationHold == .seconds(2))
        let pasteboard = Pasteboard()
        let copy = KeyCopy(hold: Motion.confirmationHold) { pasteboard.written.append($0) }
        copy.copy("mk_value")

        #expect(copy.copied)
        #expect(pasteboard.written == ["mk_value"])
        try await reach { !copy.copied }

        copy.copy("mk_value")
        #expect(copy.copied)
        #expect(pasteboard.written.count == 2)
    }

    // MARK: Sign-ins

    @Test(arguments: [false, true])
    func endingASignInSendsWhetherToRevokeItsKeys(revoking: Bool) async throws {
        let scripted = try await signInsMarfa([signInJSON("k-own"), signInJSON("g-1", kind: "app")])
        defer { scripted.stop() }
        let account = AccountModel(
            context: OwnerContext(server: try scripted.server(), grants: FixedGrants.everything, instanceID: instance))
        await account.reload()
        await account.end(try #require(account.signIns.first { $0.id == "g-1" }), revokingKeys: revoking)

        let ended = try #require(scripted.requests(to: "/owner/sign-ins/g-1").first)
        #expect(ended.method == "DELETE")
        #expect(ended.query.contains("revoke_keys=true") == revoking)
        #expect(account.signIns.map(\.id) == ["k-own"])
    }

    @Test func endAllKeepsThisAppsOwnSignIn() async throws {
        let scripted = try await signInsMarfa([signInJSON("k-own"), signInJSON("k-2"), signInJSON("k-3")])
        defer { scripted.stop() }
        let account = AccountModel(
            context: OwnerContext(server: try scripted.server(), grants: FixedGrants.everything, instanceID: instance))
        await account.reload()
        #expect(account.canEndAll(of: .key))
        await account.endAll(of: .key)

        let ended = scripted.requests.filter { $0.method == "DELETE" }.map(\.path)
        #expect(Set(ended) == ["/owner/sign-ins/k-2", "/owner/sign-ins/k-3"])
        #expect(account.signIns.map(\.id) == ["k-own"])
    }

    @Test func endAllOfThisAppsKindWaitsUntilItKnowsItsOwnSignIn() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            request.path == "/keys/current" ? .refusal(500, "internal") : .ok("{\"data\":[]}")
        }
        defer { scripted.stop() }
        let account = AccountModel(context: OwnerContext(server: try scripted.server(), grants: FixedGrants.everything))
        #expect(!account.canEndAll(of: .key))
        #expect(account.canEndAll(of: .browser))
        await account.endAll(of: .key)
        #expect(scripted.requests.allSatisfy { $0.method != "DELETE" })
    }

    @Test func noSignInOfThisAppsKindIsEndedWhileItsOwnIsUnknown() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/profile"): .ok(profile)
            case ("GET", "/owner/sign-ins"):
                .ok("{\"data\":[\(signInJSON("k-2")),\(signInJSON("b-1", kind: "browser"))]}")
            case ("GET", "/keys/current"): .refusal(500, "internal")
            default: .ok("{}")
            }
        }
        defer { scripted.stop() }
        let account = AccountModel(context: OwnerContext(server: try scripted.server(), grants: FixedGrants.everything))
        await account.reload()
        #expect(account.ownSignInID == nil)
        let key = try #require(account.signIns.first { $0.id == "k-2" })
        let browser = try #require(account.signIns.first { $0.id == "b-1" })
        #expect(!account.canEnd(key))
        #expect(account.canEnd(browser))

        await account.end(key)
        #expect(scripted.writes.isEmpty)
        await account.end(browser)
        #expect(scripted.writes.map(\.path) == ["/owner/sign-ins/b-1"])
    }

    @Test func aBrowserSignInIsNotRenamed() async throws {
        #expect(!AccountModel.canRename(try await APIKeyFixture.signIn(kind: "browser")))
        #expect(AccountModel.canRename(try await APIKeyFixture.signIn(kind: "app")))
        #expect(AccountModel.canRename(try await APIKeyFixture.signIn(kind: "key")))
    }

    @Test(arguments: [false, true])
    func endingWithRevokeKeysReadsTheSignInsAndKeysAgain(all: Bool) async throws {
        let scripted = try await signInsMarfa([
            signInJSON("k-own"), signInJSON("g-1", kind: "app"), signInJSON("k-9", mintedBy: "g-1"),
        ])
        defer { scripted.stop() }
        let context = OwnerContext(server: try scripted.server(), grants: FixedGrants.everything, instanceID: instance)
        let keys = KeysModel(context: context)
        let account = AccountModel(context: context, keys: keys)
        await account.reload()
        let app = try #require(account.signIns.first { $0.id == "g-1" })
        #expect(account.keysMade(by: app) == 1)

        if all {
            await account.endAll(of: .app, revokingKeys: true)
        } else {
            await account.end(app, revokingKeys: true)
        }

        #expect(account.signIns.map(\.id) == ["k-own"])
        let deleted = try #require(scripted.requests.lastIndex { $0.method == "DELETE" })
        #expect(scripted.requests[deleted...].contains { $0.method == "GET" && $0.path == "/keys" })
    }

    @Test func theEndMessageSaysWhatStaysAndWhatGoes() async throws {
        let app = try await APIKeyFixture.signIn(kind: "app")
        #expect(SignInsPage.endMessage(for: app, keysMade: 0) == Words.signInsEndAppMessage.string)
        #expect(SignInsPage.endMessage(for: app, keysMade: 3).hasSuffix(Words.keysMade(3)))
    }

    // MARK: Password

    @Test func bothPasswordsAreClearedOnceAChangeIsSent() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            request.path == "/owner/password" ? .ok("{\"ok\":true}") : .ok("{\"data\":[]}")
        }
        defer { scripted.stop() }
        let account = AccountModel(context: OwnerContext(server: try scripted.server(), grants: FixedGrants.everything))
        account.currentPasswordDraft = "old-secret-1"
        account.newPasswordDraft = "new-secret-2"

        #expect(await account.changePassword())
        #expect(account.currentPasswordDraft.isEmpty && account.newPasswordDraft.isEmpty)
        #expect(!account.canChangePassword)
    }

    @Test func bothPasswordsAreClearedWhenTheMarfaCannotBeReached() async throws {
        let server = try Server(url: try ScriptedMarfa.gone(), key: "mk_test")
        let account = AccountModel(context: OwnerContext(server: server, grants: FixedGrants.everything))
        account.currentPasswordDraft = "old-secret-1"
        account.newPasswordDraft = "new-secret-2"

        #expect(await account.changePassword() == false)
        #expect(account.currentPasswordDraft.isEmpty && account.newPasswordDraft.isEmpty)
        #expect(account.problem != nil)
    }

    // MARK: Write controls

    @Test(arguments: [
        InstancePermission.signInsManage, .grantsManage, .itemsPurge, .schemaWrite, .keysManage, .keysMint,
    ])
    func aWriteControlIsDimmedWithoutItsPermission(permission: InstancePermission) {
        #expect(OwnerWriteGate.blockedTip(for: .open, needs: [permission], grants: FixedGrants([])) != nil)
        #expect(OwnerWriteGate.blockedTip(for: .open, needs: [permission], grants: FixedGrants([permission])) == nil)
        #expect(
            OwnerWriteGate.blockedTip(for: .signedOut, needs: [permission], grants: FixedGrants([permission])) != nil)
    }

    @Test func theKeysPageHoldsItsControlsToThePermissionTheSignInHas() async throws {
        let scripted = try await ScriptedMarfa.start { _ in .ok("{\"data\":[]}") }
        defer { scripted.stop() }
        let server = try scripted.server()
        let manage = KeysModel(context: OwnerContext(server: server, grants: FixedGrants([.keysManage])))
        let mint = KeysModel(context: OwnerContext(server: server, grants: FixedGrants([.keysMint])))
        let neither = KeysModel(context: OwnerContext(server: server, grants: FixedGrants([.instanceRead])))

        #expect(manage.writeNeeds == .keysManage && manage.canMake)
        #expect(mint.writeNeeds == .keysMint && mint.canMake)
        #expect(!neither.canMake && !neither.canRevoke)
        neither.choices.label = "Reader"
        #expect(!neither.canCreate)
    }

    // MARK: Giving a key less access

    @Test func lessAccessCapsEachFamilyAndKeepsWhatTheKeyDenies() async throws {
        let key = try await APIKeyFixture.key(
            types: ["user.note": .write, "user.task": .none], metadata: ["types": .write], edges: ["*": .read])
        var narrowing = KeyNarrowing(key: key)
        #expect(narrowing.items == .write && narrowing.links == .read && narrowing.profile == .none)
        #expect(!narrowing.takesAway)

        narrowing.items = .read
        let reach = narrowing.reach
        #expect(reach.types == ["user.note": .read, "user.task": .none])
        #expect(reach.metadata == ["types": .write], "Metadata registers types; the sheet does not show it")
        #expect(reach.edges == ["*": .read])
        #expect(narrowing.takesAway)
        #expect(narrowing.permissions == nil)

        narrowing.items = .write
        narrowing.keepsTasks = false
        #expect(narrowing.permissions == [])
        #expect(narrowing.takesAway == !key.permissions.isEmpty)
        #expect(KeyNarrowing.levels(upTo: .read) == [.read, .none])
    }

    /// The Marfa takes "none" only for an item type; every other family leaves out what the key does not reach.
    @Test func noAccessIsNamedOnlyForItemTypes() async throws {
        let key = try await APIKeyFixture.key(types: ["*": .read], metadata: ["*": .read], edges: ["*": .read])
        let scripted = try await ScriptedMarfa.start { request in
            request.method == "POST"
                ? .ok(String(keyJSON(id: "k-1").dropLast()) + ",\"key\":\"mk_value\"}")
                : .ok(keyJSON(id: "k-1"))
        }
        defer { scripted.stop() }
        let keys = KeysModel(
            context: OwnerContext(server: try scripted.server(), grants: FixedGrants.everything, clientID: "browser"))
        keys.choices.label = "Reader"
        keys.choices.items = .none
        _ = try #require(await keys.create())
        let made = try #require(scripted.writes.first?.json)
        #expect((made["type_permissions"] as? [String: String])?.values.allSatisfy { $0 == "none" } == true)
        #expect(made["metadata_permissions"] as? [String: String] == [:])
        #expect(made["edge_permissions"] as? [String: String] == ["*": "read"])
        #expect(made["profile_permissions"] as? [String: String] == [:])

        var narrowing = KeyNarrowing(key: key)
        narrowing.items = .none
        narrowing.links = .none
        await keys.narrow(key, permissions: narrowing.permissions, reach: narrowing.reach)
        let narrowed = try #require(scripted.writes.last?.json)
        #expect(narrowed["type_permissions"] as? [String: String] == ["*": "none"])
        #expect(narrowed["metadata_permissions"] == nil, "Metadata the sheet does not change stays as stored")
        #expect(narrowed["edge_permissions"] as? [String: String] == [:])
    }

    /// Metadata is the right to register item and edge types: writing every item type does not give it.
    @Test func writingEveryItemTypeRegistersNoTypes() {
        var choices = NewKeyChoices()
        choices.label = "Writer"
        choices.items = .write
        let draft = choices.draft(now: Date(timeIntervalSince1970: 0), grantable: [])
        #expect(draft.reach.types["*"] == .write)
        #expect(draft.reach.metadata.isEmpty)
        #expect(draft.reach.asSent.metadata.isEmpty)
    }

    /// An app's sign-in never holds Marfa's own types, so the Marfa refuses a key that names every type and denies none.
    @Test func allTypesIsWhatAnAppsSignInCanGive() {
        var choices = NewKeyChoices()
        #expect(
            choices.draft(now: .now, grantable: []).reach.types
                == ["*": .read, "system.view": .read, "system.*": .none, "marfa.*": .none, "app.*": .none])
        choices.itemType = "core.note"
        #expect(choices.draft(now: .now, grantable: []).reach.types == ["core.note": .read])
    }

    @Test func aKeysAccessIsSaidInAFewWords() async throws {
        var choices = NewKeyChoices()
        choices.items = .write
        for types in [["*": .write], choices.draft(now: .now, grantable: []).reach.types] {
            let all = try await APIKeyFixture.key(types: types, permissions: [])
            #expect(KeysPage.access(of: all) { $0 } == Words.accessAll(Words.level(.write)))
        }
        let one = try await APIKeyFixture.key(
            types: ["user.note": .read, "user.task": .none], permissions: [.auditRead])
        #expect(
            KeysPage.access(of: one) { _ in "Notes" }
                == Words.accessWithTasks(Words.accessType("Notes", Words.level(.read)), Words.keysTaskOne.string))
        let none = try await APIKeyFixture.key(types: [:], permissions: [])
        #expect(KeysPage.access(of: none) { $0 } == Words.accessNone.string)
    }
}

/// Keys made from the Marfa's own JSON, as the Keys page reads them.
private enum APIKeyFixture {
    static func key(
        types: [String: AccessLevel], metadata: [String: AccessLevel] = [:], edges: [String: AccessLevel] = [:],
        permissions: [KeyPermission] = [.instanceRead]
    ) async throws -> APIKey {
        func family(_ levels: [String: AccessLevel]) -> String {
            let entries = levels.map { name, level -> String in
                let raw: String =
                    switch level {
                    case .write: "write"
                    case .read: "read"
                    case .none: "none"
                    case .other(let raw): raw
                    }
                return "\"\(name)\":\"\(raw)\""
            }
            return "{" + entries.joined(separator: ",") + "}"
        }
        let held = permissions.map { "\"\($0.rawValue)\"" }.joined(separator: ",")
        let json = """
            {"id":"k-1","label":"Reader","source":"reader","sources":["reader"],"permissions":[\(held)],
             "oauth_client_id":null,"default_tier":"library","type_permissions":\(family(types)),
             "extension_permissions":{},"edge_permissions":\(family(edges)),"metadata_permissions":\(family(metadata)),
             "profile_permissions":{},"enforcement_override":null,"created_at":"2026-12-01T10:00:00.000Z",
             "expires_at":null,"last_used_at":null}
            """
        let scripted = try await ScriptedMarfa.start { _ in .ok("{\"data\":[\(json)]}") }
        defer { scripted.stop() }
        return try #require(try await scripted.server().apiKeys().first)
    }

    static func signIn(kind: String) async throws -> SignIn {
        let json = signInJSON("g-1", kind: kind)
        let scripted = try await ScriptedMarfa.start { _ in .ok("{\"data\":[\(json)]}") }
        defer { scripted.stop() }
        return try #require(try await scripted.server().signIns().first)
    }
}
