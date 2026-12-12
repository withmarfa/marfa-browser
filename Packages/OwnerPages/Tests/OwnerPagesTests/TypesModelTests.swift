import Foundation
import Marfa
import MarfaAPI
import MarfaTypes
import Synchronization
import Testing

@testable import OwnerPages

private let instance = "01a1011b-b5e5-7be6-8f3b-77492475b5a4"

private final class Types: OwnerTypeSource, TypeDefinitionSource {
    private let held: Mutex<[ItemType]>

    init(_ types: [ItemType]) { held = Mutex(types) }

    func replace(_ types: [ItemType]) { held.withLock { $0 = types } }

    func itemTypes() async throws -> [ItemType] { held.withLock { $0 } }

    func definition(of id: String, on server: Server) async throws -> Components.Schemas.TypeDefinitionUpdate {
        let type = try #require(held.withLock { $0.first { $0.id == id } })
        let object: [String: Any] = [
            "id": id, "label": type.label ?? "", "plural": type.plural, "description": type.description ?? "",
            "fields": [String: Any](), "revision": "stale-in-definition",
        ]
        return try JSONDecoder().decode(
            Components.Schemas.TypeDefinitionUpdate.self, from: JSONSerialization.data(withJSONObject: object))
    }
}

private func note(revision: String = "rev-1", label: String = "Note", plural: String = "Notes") -> ItemType {
    ItemType(id: "user.note", label: label, plural: plural, revision: revision, origin: .registered)
}

private let plugin = ItemType(
    id: "github.issue", label: "Issue", revision: "rev-p", origin: .plugin,
    plugin: TypePlugin(name: "github", version: "1.0.0"))

@MainActor
private func model(
    _ scripted: ScriptedMarfa, types: Types, grants: any OwnerGrants = FixedGrants.everything,
    withDefinitions: Bool = true
) throws -> TypesModel {
    TypesModel(
        context: OwnerContext(server: try scripted.server(), grants: grants, instanceID: instance), source: types,
        definitions: withDefinitions ? types : nil)
}

/// The Marfa's answer to a check: the definition it was sent, as the Marfa would store it.
private func echo(_ request: ScriptedMarfa.Request) -> ScriptedMarfa.Reply {
    .ok("{\"type\":\(stored(request)),\"registered_type\":null,\"resolved_type\":null}")
}

/// The Marfa's answer to a registration or a replacement.
private func registered(_ request: ScriptedMarfa.Request, status: Int = 200) -> ScriptedMarfa.Reply {
    var object = request.json ?? [:]
    object["version"] = 1
    object["plural"] = object["plural"] ?? "Things"
    object["provenance"] = ["origin": "registered"]
    object["revision"] = "rev-2"
    object["creatable"] = true
    let data = (try? JSONSerialization.data(withJSONObject: object)) ?? Data()
    return .status(status, String(decoding: data, as: UTF8.self))
}

private func stored(_ request: ScriptedMarfa.Request) -> String {
    var object = request.json ?? [:]
    object["version"] = 1
    object["revision"] = nil
    let data = (try? JSONSerialization.data(withJSONObject: object)) ?? Data()
    return String(decoding: data, as: UTF8.self)
}

@Suite(.timeLimit(.minutes(1)))
@MainActor
struct TypesModelTests {
    @Test func theListGroupsTypesByWhoMadeThemAndLeavesMachineryOff() async throws {
        let scripted = try await ScriptedMarfa.start { _ in .refusal(404, "not_found") }
        defer { scripted.stop() }
        let types = Types([
            note(), plugin, ItemType(id: "system.audit", origin: .platform),
            ItemType(id: "core.page", origin: .platform),
        ])
        let model = try model(scripted, types: types)
        await model.reload()

        #expect(model.rows(in: .yours).map(\.id) == ["user.note"])
        #expect(model.rows(in: .fromPlugins).map(\.id) == ["github.issue"])
        #expect(model.rows(in: .builtIn).map(\.id) == ["core.page"])
        #expect(model.row("system.audit") == nil)
        #expect(model.fixedLine(of: try #require(model.row("github.issue"))) != nil)
    }

    @Test func aChangeSendsTheRevisionThePageReadAndNotTheOneInTheDefinition() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("POST", "/types/normalize"): echo(request)
            case ("PUT", "/types/user.note"): registered(request)
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let types = Types([note(revision: "rev-1")])
        let model = try model(scripted, types: types)
        await model.reload()

        let failure = await model.change("user.note", [.label("Notes and lists")])

        let sent = try #require(scripted.writes.first { $0.method == "PUT" })
        #expect(failure == nil)
        #expect(sent.json?["revision"] as? String == "rev-1")
        #expect(sent.json?["label"] as? String == "Notes and lists")
    }

    @Test func aTypeChangedMeanwhileKeepsTheDraftAndShowsWhatTheMarfaHolds() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("POST", "/types/normalize"): echo(request)
            case ("PUT", "/types/user.note"):
                .refusal(409, "version_conflict", "changed", details: "{\"revision\":\"rev-9\"}")
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let types = Types([note(revision: "rev-1")])
        let model = try model(scripted, types: types)
        await model.reload()
        var draft = try #require(model.draft(for: "user.note"))
        draft.label = "Mine"
        model.drafts["user.note"] = draft
        types.replace([note(revision: "rev-9", label: "Theirs")])

        let failure = await model.saveWords(of: "user.note")

        #expect(failure?.isConflict == true)
        #expect(failure?.currentRevision == "rev-9")
        #expect(model.drafts["user.note"]?.label == "Mine")
        #expect(model.hasUnsavedDraft)
        #expect(model.conflicts["user.note"]?.revision == "rev-9")
        #expect(model.conflicts["user.note"]?.current?.label == "Theirs")

        model.useCurrent("user.note")
        #expect(model.drafts["user.note"]?.label == "Theirs")
        #expect(model.conflicts["user.note"] == nil)
    }

    @Test func aDraftKeepsTheRevisionItStartedWithAfterAReload() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("POST", "/types/normalize"): echo(request)
            case ("PUT", "/types/user.note"):
                request.json?["revision"] as? String == "rev-1"
                    ? .refusal(409, "version_conflict", "changed", details: "{\"revision\":\"rev-2\"}")
                    : registered(request)
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let types = Types([note(revision: "rev-1")])
        let model = try model(scripted, types: types)
        await model.reload()
        var draft = try #require(model.draft(for: "user.note"))
        draft.label = "Mine"
        model.drafts["user.note"] = draft
        types.replace([note(revision: "rev-2", label: "Theirs")])
        await model.reload()

        let failure = await model.saveWords(of: "user.note")

        let sent = try #require(scripted.writes.first { $0.method == "PUT" })
        #expect(sent.json?["revision"] as? String == "rev-1")
        #expect(failure?.isConflict == true)
        #expect(model.drafts["user.note"]?.label == "Mine")
    }

    @Test func onlyTheWordsTheOwnerChangedAreSentSoAnotherSignInsChangeIsNotReverted() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("POST", "/types/normalize"): echo(request)
            case ("PUT", "/types/user.note"): registered(request)
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let types = Types([note(revision: "rev-1")])
        let model = try model(scripted, types: types)
        await model.reload()
        var draft = try #require(model.draft(for: "user.note"))
        draft.label = "Mine"
        model.drafts["user.note"] = draft
        types.replace([note(revision: "rev-1", plural: "Jottings")])
        await model.reload()

        _ = await model.saveWords(of: "user.note")

        let sent = try #require(scripted.writes.first { $0.method == "PUT" })
        #expect(sent.json?["label"] as? String == "Mine")
        #expect(sent.json?["plural"] as? String == "Jottings")
    }

    @Test func aDraftTheOwnerNeverTouchedIsNeverSavedAndFollowsTheMarfa() async throws {
        let scripted = try await ScriptedMarfa.start { _ in .refusal(404, "not_found") }
        defer { scripted.stop() }
        let types = Types([note(revision: "rev-1")])
        let model = try model(scripted, types: types)
        await model.reload()
        _ = model.draft(for: "user.note")
        types.replace([note(revision: "rev-2", label: "Theirs")])
        await model.reload()
        let before = scripted.requests.count

        let failure = await model.saveDraft()

        #expect(failure == nil)
        #expect(!model.hasUnsavedDraft)
        #expect(scripted.requests.count == before)
        #expect(model.draft(for: "user.note")?.label == "Theirs")
    }

    @Test func theDraftKeptAfterAConflictSavesOverTheCurrentRevision() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("POST", "/types/normalize"): echo(request)
            case ("PUT", "/types/user.note"):
                request.json?["revision"] as? String == "rev-2"
                    ? registered(request)
                    : .refusal(409, "version_conflict", "changed", details: "{\"revision\":\"rev-2\"}")
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let types = Types([note(revision: "rev-1")])
        let model = try model(scripted, types: types)
        await model.reload()
        var draft = try #require(model.draft(for: "user.note"))
        draft.label = "Mine"
        model.drafts["user.note"] = draft
        types.replace([note(revision: "rev-2", plural: "Jottings")])
        #expect(await model.saveWords(of: "user.note")?.isConflict == true)

        model.keepMine("user.note")
        let failure = await model.saveWords(of: "user.note")

        #expect(failure == nil)
        let sent = try #require(scripted.writes.last { $0.method == "PUT" })
        #expect(sent.json?["revision"] as? String == "rev-2")
        #expect(sent.json?["label"] as? String == "Mine")
        #expect(sent.json?["plural"] as? String == "Jottings")
        #expect(model.conflicts["user.note"] == nil)
    }

    @Test func aGuidanceChangeShowsNoSheetUpFrontAndAFlushNeverAsksToSignIn() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("POST", "/types/normalize"): echo(request)
            case ("PUT", "/types/user.note"):
                .refusal(403, "forbidden", "needs more", details: #"{"required_scope":"schema.write"}"#)
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let confirmed = Mutex(0)
        let asked = Mutex(0)
        let types = Types([note(revision: "rev-1")])
        let model = TypesModel(
            context: OwnerContext(
                server: try scripted.server(), grants: UnknownGrants(), instanceID: instance,
                allowMore: { _ in asked.withLock { $0 += 1 } },
                confirm: { _ throws(MarfaError) in confirmed.withLock { $0 += 1 } }),
            source: types, definitions: types)
        await model.reload()

        _ = await model.change("user.note", [.guidance("Write it short.")])
        #expect(confirmed.withLock { $0 } == 0)
        #expect(scripted.writes.contains { $0.method == "PUT" })
        #expect(asked.withLock { $0 } == 1)

        var draft = try #require(model.draft(for: "user.note"))
        draft.label = "Mine"
        model.drafts["user.note"] = draft
        #expect(await model.saveDraft() != nil)
        #expect(asked.withLock { $0 } == 1)
    }

    @Test func aRefusedCheckSavesNothingAndKeepsTheDraft() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            request.path == "/types/normalize"
                ? .refusal(400, "invalid_schema", "the label is too long") : .refusal(404, "not_found")
        }
        defer { scripted.stop() }
        let model = try model(scripted, types: Types([note()]))
        await model.reload()
        var draft = try #require(model.draft(for: "user.note"))
        draft.description = "x"
        model.drafts["user.note"] = draft

        let failure = await model.saveWords(of: "user.note")

        #expect(failure != nil)
        #expect(scripted.writes.allSatisfy { $0.path == "/types/normalize" })
        #expect(model.drafts["user.note"]?.description == "x")
        #expect(model.hasUnsavedDraft)
    }

    @Test func aPluginsTypeTakesNoChangeAndMakesNoCall() async throws {
        let scripted = try await ScriptedMarfa.start { _ in .refusal(404, "not_found") }
        defer { scripted.stop() }
        let model = try model(scripted, types: Types([plugin]))
        await model.reload()
        let before = scripted.requests.count

        let failure = await model.change("github.issue", [.label("x")])

        #expect(failure != nil)
        #expect(scripted.requests.count == before)
    }

    @Test func withoutThePermissionOrADefinitionReaderNoChangeIsOffered() async throws {
        let scripted = try await ScriptedMarfa.start { _ in .refusal(404, "not_found") }
        defer { scripted.stop() }
        let denied = try model(scripted, types: Types([note()]), grants: FixedGrants([.instanceRead]))
        let unread = try model(scripted, types: Types([note()]), withDefinitions: false)
        await denied.reload()
        await unread.reload()
        let before = scripted.requests.count

        _ = await denied.change("user.note", [.label("x")])
        _ = await unread.change("user.note", [.label("x")])

        #expect(!denied.canChange)
        #expect(!unread.canChangeDefinitions)
        #expect(scripted.requests.count == before)
    }

    @Test func deletingSendsTheRevisionAndAnInUseTypeStaysListed() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            request.method == "DELETE" ? .refusal(409, "type_in_use", "items use it") : .refusal(404, "not_found")
        }
        defer { scripted.stop() }
        let model = try model(scripted, types: Types([note(revision: "rev-1")]))
        await model.reload()

        let failure = await model.delete("user.note")

        let sent = try #require(scripted.writes.first)
        #expect(sent.query.contains("revision=rev-1"))
        #expect(failure != nil)
        #expect(model.row("user.note") != nil)
    }

    @Test func offlineSaysTheListNeedsAConnection() async throws {
        let url = try ScriptedMarfa.gone()
        let model = TypesModel(
            context: OwnerContext(
                server: try Server(url: url, key: "mk_test"), grants: FixedGrants.everything, instanceID: instance),
            source: OfflineTypes())
        await model.reload()

        #expect(model.load.failure == .offline)
    }

    @Test func makingATypeChecksItThenRegistersItUnderUser() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("POST", "/types/normalize"): echo(request)
            case ("POST", "/types"): registered(request, status: 201)
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let model = try model(scripted, types: Types([]))

        let failure = await model.make(NewType(name: "recipe", label: "Recipe", icon: "lucide:book-open"))

        let register = try #require(scripted.writes.last)
        #expect(failure == nil)
        #expect(register.path == "/types")
        #expect(register.json?["id"] as? String == "user.recipe")
        #expect((register.json?["display_hints"] as? [String: Any])?["icon"] as? String == "lucide:book-open")
        let bad = await model.make(NewType(name: "Bad Name", label: "x"))
        #expect(bad != nil)
    }
}

private struct OfflineTypes: OwnerTypeSource {
    func itemTypes() async throws -> [ItemType] { throw MarfaError.network(message: "down") }
}
