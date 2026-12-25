import Foundation
import Marfa
import MarfaAPI
import Testing

@testable import OwnerPages

private let instance = "01a1011b-b5e5-7be6-8f3b-77492475b5a4"

/// Writes from a page whose address another Marfa now answers at: each is refused, and the page stays as it was.
@Suite(.timeLimit(.minutes(1)))
@MainActor
struct AnotherMarfaTests {
    /// The other Marfa: it answers `reads`, refuses a write meant for the Marfa the page shows, and takes any other.
    private func start(reads: [String: String] = [:]) async throws -> ScriptedMarfa {
        try await ScriptedMarfa.start { request in
            if request.method == "GET" { return reads[request.path].map { .ok($0) } ?? .refusal(404, "not_found") }
            return request.headers["x-marfa-instance-id"] == instance
                ? .refusal(409, "instance_changed") : .refusal(404, "not_found")
        }
    }

    private func context(_ scripted: ScriptedMarfa) throws -> OwnerContext {
        OwnerContext(
            server: try scripted.server(), grants: FixedGrants.everything, instanceID: instance, clientID: "browser")
    }

    /// The Types page of the Marfa it was read from, with the other one's types to read next.
    private func types(_ scripted: ScriptedMarfa) async throws -> TypesModel {
        let held = HeldTypes([ItemType(id: "user.note", label: "Note", revision: "r1", origin: .registered)])
        let model = TypesModel(context: try context(scripted), source: held)
        await model.reload()
        held.replace([ItemType(id: "user.other", label: "Other", revision: "r1", origin: .registered)])
        return model
    }

    @Test func itMakesNoType() async throws {
        let scripted = try await start()
        defer { scripted.stop() }
        let model = try await types(scripted)
        model.newType = NewTypeDraft(name: "recipe", label: "Recipe")

        #expect(await model.makeNewType() == .instanceChanged)

        #expect(model.newType.name == "recipe")
        #expect(model.rows.map(\.id) == ["user.note"])
    }

    @Test func itDeletesNoType() async throws {
        let scripted = try await start()
        defer { scripted.stop() }
        let model = try await types(scripted)

        #expect(await model.delete("user.note") == .instanceChanged)

        #expect(scripted.writes.map(\.path) == ["/types/user.note"])
        #expect(model.problems["user.note"]?.failure == .instanceChanged)
        #expect(model.rows.map(\.id) == ["user.note"])
    }

    @Test func itRenamesNoSource() async throws {
        let scripted = try await start(reads: [
            "/sources": #"{"data":[{"source":"reader","name":"Reader","name_from":"set","mark":null}]}"#
        ])
        defer { scripted.stop() }
        let model = SourcesModel(context: try context(scripted))
        await model.reload()
        model.beginRenaming(try #require(model.sources.first))
        model.nameDraft = "Feed reader"

        #expect(await model.saveDraft() == .instanceChanged)

        #expect(model.nameDraft == "Feed reader")
        #expect(model.sources.first?.name == "Reader")
    }

    @Test func itsAppsKeepTheirAccess() async throws {
        let grants =
            #"{"data":[{"id":"g-1","kind":"app","client_id":"client-9","client_name":"Notes","origins":[],"scopes":["user.note:read","user.note:write"],"vendors":[],"status":"active","granted_at":"2026-12-01T10:00:00.000Z","last_used_at":null}]}"#
        let scripted = try await start(reads: ["/grants": grants])
        defer { scripted.stop() }
        let model = AppsModel(context: try context(scripted))
        await model.reload()
        let shown = model.grants

        await model.narrow(try #require(shown.first), to: ["user.note:read"])

        #expect(model.problem == .instanceChanged && model.problemRow == "g-1")
        #expect(model.grants == shown)
        #expect(scripted.requests(to: "/grants").count == 1)
    }

    @Test func itsPasswordStays() async throws {
        let scripted = try await start(reads: ["/owner/sign-ins": #"{"data":[]}"#])
        defer { scripted.stop() }
        let model = AccountModel(context: try context(scripted))
        model.currentPasswordDraft = "old-secret-1"
        model.newPasswordDraft = "new-secret-2"

        #expect(await model.changePassword() == false)

        #expect(model.problem == .instanceChanged)
    }
}
