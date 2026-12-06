import Foundation
import Marfa
import MarfaAPI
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

    @Test func aWrongCurrentPasswordKeepsBothDraftsAndSaysWhy() async throws {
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
        #expect(account.currentPasswordDraft == "old-secret-1" && account.newPasswordDraft == "new-secret-2")
        #expect(account.passwordProblem != nil || account.problem != nil)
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
        await account.end(signIn: "s-1")
        await account.endAll(of: .browser)

        #expect(account.profile?.name == "Ada")
        #expect(scripted.requests.map(\.path) == ["/profile"])
    }

    @Test func aRefusalForMissingPermissionAsksToSignInAgain() async throws {
        let scripted = try await ScriptedMarfa.start { _ in
            .refusal(403, "forbidden", "needs more", details: #"{"required_scope":"sign_ins.manage"}"#)
        }
        defer { scripted.stop() }
        let asked = Asked()
        let account = AccountModel(
            context: OwnerContext(
                server: try scripted.server(), grants: UnknownGrants(), instanceID: instance,
                allowMore: { await asked.add($0) }))
        await account.reload()

        #expect(account.load.failure?.offersSignIn == true)
        #expect(await asked.all == [[.signInsManage]])
    }

    @Test func offlineSaysTheTaskNeedsAConnectionAndKeepsTheDrafts() async throws {
        let live = try await ScriptedMarfa.start { request in
            request.path == "/profile" ? .ok(profile) : .ok("{\"data\":[]}")
        }
        let account = try model(live)
        await account.reload()
        live.stop()
        account.nameDraft = "Ada L"
        #expect(await account.saveProfile() == false)

        #expect(account.problem == .offline)
        #expect(account.nameDraft == "Ada L")
        #expect(account.problem?.message.contains("connection") == true)
    }
}

private actor Asked {
    private(set) var all: [Set<InstancePermission>] = []
    func add(_ permissions: Set<InstancePermission>) { all.append(permissions) }
}
