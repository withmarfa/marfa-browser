import Foundation
import Marfa
import MarfaAPI
import Synchronization
import TestSupport
import Testing

@testable import OwnerPages

private let instance = "01a1011b-b5e5-7be6-8f3b-77492475b5a4"
private let profile = #"{"name":"Ada","username":"ada","email":"ada@example.com","avatar":null}"#

@MainActor
private func model(_ scripted: ScriptedMarfa, grants: any OwnerGrants = FixedGrants.everything) throws -> AccountModel {
    AccountModel(context: OwnerContext(server: try scripted.server(), grants: grants, instanceID: instance))
}

@Suite(.timeLimit(.minutes(1)))
@MainActor
struct AccountModelTests {
    @Test func aRefusedSaveKeepsEveryDraftAndSaysWhy() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch request.method {
            case "GET": request.path == "/profile" ? .ok(profile) : .ok("{\"data\":[]}")
            default: .refusal(409, "username_taken", "taken")
            }
        }
        defer { scripted.stop() }
        let account = try model(scripted)
        await account.reload()
        account.nameDraft = "Ada L"
        account.usernameDraft = "taken-name"
        account.emailDraft = ""
        #expect(await account.saveProfile() == false)

        #expect(account.nameDraft == "Ada L" && account.usernameDraft == "taken-name" && account.emailDraft == "")
        #expect(account.hasUnsavedDraft)
        #expect(account.problem?.message.isEmpty == false)
        let sent = try #require(scripted.writes.first?.json)
        #expect(sent["name"] as? String == "Ada L" && sent["username"] as? String == "taken-name")
        #expect(sent["email"] is NSNull)
    }

    @Test func aSavedProfileClearsTheDraftAndOnlyChangedFieldsAreSent() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            if request.method == "PATCH" {
                return .ok(#"{"name":"Ada L","username":"ada","email":"ada@example.com","avatar":null}"#)
            }
            return request.path == "/profile" ? .ok(profile) : .ok("{\"data\":[]}")
        }
        defer { scripted.stop() }
        let account = try model(scripted)
        await account.reload()
        account.nameDraft = "Ada L"
        #expect(await account.saveProfile())
        let sent = try #require(scripted.writes.first?.json)
        #expect(Set(sent.keys) == ["name"], "\(sent)")
        #expect(!account.hasUnsavedDraft)
        #expect(account.profile?.name == "Ada L")
    }

    @Test func textTypedWhileTheProfileSavesStays() async throws {
        let gate = BlockingGate()
        let scripted = try await ScriptedMarfa.start { request in
            if request.method == "PATCH" {
                gate.hold()
                return .ok(#"{"name":"Ada L","username":"ada","email":"ada@example.com","avatar":null}"#)
            }
            return request.path == "/profile" ? .ok(profile) : .ok("{\"data\":[]}")
        }
        defer { scripted.stop() }
        let account = try model(scripted)
        await account.reload()
        account.nameDraft = "Ada L"
        let saving = Task { await account.saveProfile() }
        try await reach { gate.arrivals > 0 }
        account.usernameDraft = "ada-typed"
        gate.open()

        #expect(await saving.value)
        #expect(account.nameDraft == "Ada L")
        #expect(account.usernameDraft == "ada-typed")
        #expect(account.hasUnsavedDraft)
    }

    @Test func aWrongCurrentPasswordSaysWhyAndBothPasswordsLeaveTheModelOnceSent() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            request.method == "POST"
                ? .refusal(400, "invalid_password", "The current password is wrong") : .ok(profile)
        }
        defer { scripted.stop() }
        let account = try model(scripted)
        account.currentPasswordDraft = "old-secret-1"
        account.newPasswordDraft = "new-secret-2"
        let changed = await account.changePassword()

        #expect(!changed)
        #expect(account.currentPasswordDraft.isEmpty && account.newPasswordDraft.isEmpty)
        #expect(account.passwordProblem != nil || account.problem != nil)
        var held = ""
        dump(account, to: &held)
        #expect(!held.contains("old-secret-1") && !held.contains("new-secret-2"))
    }

    @Test func withoutSignInPermissionNoPasskeyOrSignInIsReadOrChanged() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            request.path == "/profile" ? .ok(profile) : .refusal(403, "forbidden")
        }
        defer { scripted.stop() }
        let account = try model(scripted, grants: FixedGrants([.instanceRead]))
        #expect(!account.canManageSignIns)
        #expect(account.signInsAllowance.missing == .signInsManage)
        await account.reload()
        await account.remove(passkey: "p-1")
        await account.end(try await signIn("s-1", kind: "browser"))
        await account.endAll(of: .browser)

        #expect(account.profile?.name == "Ada")
        #expect(!account.signInsRead)
        #expect(scripted.requests.map(\.path) == ["/profile"])
    }

    /// The page counts the sign-ins only once the Marfa gave them: not while they are read, and not when the read failed.
    @Test func theSignInsAreReadOnlyOnceTheMarfaGaveThem() async throws {
        let refusing = Mutex(true)
        let gate = BlockingGate()
        let scripted = try await ScriptedMarfa.start { request in
            switch request.path {
            case "/profile": return .ok(profile)
            case "/owner/sign-ins":
                if refusing.withLock({ $0 }) { return .refusal(500, "internal_error") }
                gate.hold()
                return .ok("{\"data\":[]}")
            default: return .ok("{\"data\":[]}")
            }
        }
        defer { scripted.stop() }
        let account = try model(scripted)
        await account.reload()
        #expect(account.load == .loaded)
        #expect(account.signInsFailure != nil)
        #expect(!account.signInsRead)

        refusing.withLock { $0 = false }
        let reading = Task { await account.reload() }
        try await reach { gate.arrivals > 0 }
        #expect(!account.signInsRead)
        gate.open()
        await reading.value
        #expect(account.signInsRead)
        #expect(account.signIns.isEmpty)
    }

    @Test func aPageLoadNeverOffersASignInSheetButTheOwnersActionDoes() async throws {
        let scripted = try await ScriptedMarfa.start { _ in
            .refusal(403, "forbidden", "needs more", details: #"{"required_scope":"sign_ins.manage"}"#)
        }
        defer { scripted.stop() }
        let asked = Asked()
        let account = AccountModel(
            context: OwnerContext(
                server: try scripted.server(), grants: UnknownGrants(), instanceID: instance,
                clientID: "browser", allowMore: { await asked.add($0) }))
        await account.reload()

        #expect(account.load.failure?.offersSignIn == true)
        #expect(await asked.all.isEmpty)

        await account.remove(passkey: "p-1")
        #expect(await asked.all == [.notPermitted("sign_ins.manage")])
    }

    @Test func anotherSignInsChangeToAFieldTheOwnerLeftAloneIsNotReverted() async throws {
        let held = Mutex(profile)
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/profile"): .ok(held.withLock { $0 })
            case ("PATCH", "/profile"):
                .ok(#"{"name":"Ada Lovelace","username":"ada","email":"new@example.com","avatar":null}"#)
            default: .ok("{\"data\":[]}")
            }
        }
        defer { scripted.stop() }
        let account = try model(scripted)
        await account.reload()
        account.emailDraft = "new@example.com"
        held.withLock { $0 = #"{"name":"Ada Lovelace","username":"ada","email":"ada@example.com","avatar":null}"# }
        await account.reload()

        #expect(account.nameDraft == "Ada Lovelace")
        #expect(await account.saveProfile())
        let sent = try #require(scripted.writes.first?.json)
        #expect(sent["name"] == nil)
        #expect(sent["email"] as? String == "new@example.com")
    }

    @Test func offlineSaysTheTaskNeedsAConnectionAndKeepsTheDrafts() async throws {
        let live = try await ScriptedMarfa.start { request in
            request.path == "/profile" ? .ok(profile) : .ok("{\"data\":[]}")
        }
        let account = try model(live)
        await account.reload()
        await live.stopped()
        account.nameDraft = "Ada L"
        #expect(await account.saveProfile() == false)

        #expect(account.problem == .offline)
        #expect(account.nameDraft == "Ada L")
        #expect(account.problem?.message.contains("connection") == true)
    }
}

private actor Asked {
    private(set) var all: [OwnerFailure] = []
    func add(_ refusal: OwnerFailure) { all.append(refusal) }
}

/// A sign-in as the Marfa lists it.
private func signIn(_ id: String, kind: String) async throws -> SignIn {
    let json = """
        {"id":"\(id)","kind":"\(kind)","name":"\(id)","created_at":"2026-12-01T10:00:00.000Z","last_used_at":null,
         "expires_at":null,"minted_by":null}
        """
    let scripted = try await ScriptedMarfa.start { _ in .ok("{\"data\":[\(json)]}") }
    defer { scripted.stop() }
    return try #require(try await scripted.server().signIns().first)
}
