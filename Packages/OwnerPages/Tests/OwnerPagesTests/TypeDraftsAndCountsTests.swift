import BrowserCore
import Foundation
import Marfa
import MarfaAPI
import MarfaTypes
import Synchronization
import Testing

@testable import OwnerPages

private let instance = "01a1011b-b5e5-7be6-8f3b-77492475b5a4"

private func note(revision: String = "rev-1", label: String = "Note") -> ItemType {
    ItemType(id: "user.note", label: label, plural: "Notes", revision: revision, origin: .registered)
}

/// A type source that holds its types, and a definition reader that answers the held type.
private final class HeldTypes: OwnerTypeSource, TypeDefinitionSource {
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

/// The Marfa's answer to a check: the definition it was sent, as the Marfa would store it.
private func echo(_ request: ScriptedMarfa.Request) -> ScriptedMarfa.Reply {
    var object = request.json ?? [:]
    object["version"] = 1
    object["revision"] = nil
    let stored = (try? JSONSerialization.data(withJSONObject: object)) ?? Data()
    return .ok("{\"type\":\(String(decoding: stored, as: UTF8.self)),\"registered_type\":null,\"resolved_type\":null}")
}

@MainActor
private func typesModel(_ scripted: ScriptedMarfa, _ source: HeldTypes) throws -> TypesModel {
    TypesModel(
        context: OwnerContext(server: try scripted.server(), grants: FixedGrants.everything, instanceID: instance),
        source: source, definitions: source)
}

/// A copy whose connection the test sets, so a surface can be shown before, and after, it connects.
@MainActor
private final class ConnectingSync: OwnerSync {
    var state: OwnerConnection = .opening
    var lastCaughtUp: Date?
    var unsentCount = 0

    func catchUpNow() async {}
}

@Suite(.timeLimit(.minutes(1)))
@MainActor
struct TypeDraftsTests {
    /// A refused word save that is not a conflict keeps the words as typed, with the reason on the draft's type.
    @Test func aRefusedWordSaveKeepsWhatWasTyped() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("POST", "/types/normalize"): echo(request)
            case ("PUT", "/types/user.note"): .refusal(400, "validation_error", "the label is refused")
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let model = try typesModel(scripted, HeldTypes([note()]))
        await model.reload()
        var draft = try #require(model.draft(for: "user.note"))
        draft.label = "Mine"
        model.drafts["user.note"] = draft

        let failure = await model.saveWords(of: "user.note")

        #expect(failure != nil)
        #expect(failure?.isConflict == false)
        #expect(model.drafts["user.note"]?.label == "Mine")
        #expect(model.problems["user.note"] != nil)
        #expect(model.conflicts["user.note"] == nil)
        #expect(model.hasUnsavedDraft)
    }

    /// Use Current puts the Marfa's type in the draft and clears the conflict and its reason.
    @Test func useCurrentClearsTheConflict() async throws {
        let scripted = try await conflictingMarfa()
        defer { scripted.stop() }
        let source = HeldTypes([note(revision: "rev-1")])
        let model = try typesModel(scripted, source)
        await model.reload()
        var draft = try #require(model.draft(for: "user.note"))
        draft.label = "Mine"
        model.drafts["user.note"] = draft
        source.replace([note(revision: "rev-2", label: "Theirs")])
        #expect(await model.saveWords(of: "user.note")?.isConflict == true)

        model.useCurrent("user.note")

        #expect(model.conflicts["user.note"] == nil)
        #expect(model.problems["user.note"] == nil)
        #expect(model.drafts["user.note"]?.label == "Theirs")
    }

    /// Keep Mine keeps the owner's word over the current type and clears the conflict, so the next save can go.
    @Test func keepMineClearsTheConflictAndKeepsTheTypedWord() async throws {
        let scripted = try await conflictingMarfa()
        defer { scripted.stop() }
        let source = HeldTypes([note(revision: "rev-1")])
        let model = try typesModel(scripted, source)
        await model.reload()
        var draft = try #require(model.draft(for: "user.note"))
        draft.label = "Mine"
        model.drafts["user.note"] = draft
        source.replace([note(revision: "rev-2", label: "Theirs")])
        #expect(await model.saveWords(of: "user.note")?.isConflict == true)

        model.keepMine("user.note")

        #expect(model.conflicts["user.note"] == nil)
        #expect(model.problems["user.note"] == nil)
        #expect(model.drafts["user.note"]?.label == "Mine")
    }

    /// Cancel in the New Type sheet empties the draft, and a quit then makes no call and registers no type.
    @Test func aCancelledNewTypeIsNeverMade() async throws {
        let scripted = try await ScriptedMarfa.start { _ in .refusal(404, "not_found") }
        defer { scripted.stop() }
        let model = try typesModel(scripted, HeldTypes([]))
        model.newType = NewTypeDraft(name: "recipe", label: "Recipe")
        #expect(model.hasUnsavedDraft == false, "A new type is not a draft the quit saves.")
        let before = scripted.requests.count

        model.cancelNewType()
        let failure = await model.saveDraft()

        #expect(failure == nil)
        #expect(model.newType == NewTypeDraft())
        #expect(scripted.requests.count == before)
    }

    /// A quit does not make a type the owner has typed but not created.
    @Test func aStartedNewTypeIsNotMadeByAQuit() async throws {
        let scripted = try await ScriptedMarfa.start { _ in .refusal(404, "not_found") }
        defer { scripted.stop() }
        let model = try typesModel(scripted, HeldTypes([]))
        model.newType = NewTypeDraft(name: "recipe", label: "Recipe")
        let before = scripted.requests.count

        _ = await model.saveDraft()

        #expect(scripted.requests.count == before)
        #expect(model.newType.isStarted)
    }

    /// A conflict the Marfa reports in a replacement, with the Marfa's current type as the answer.
    private func conflictingMarfa() async throws -> ScriptedMarfa {
        try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("POST", "/types/normalize"): echo(request)
            case ("PUT", "/types/user.note"):
                .refusal(409, "version_conflict", "changed", details: "{\"revision\":\"rev-2\"}")
            default: .refusal(404, "not_found")
            }
        }
    }
}

@Suite(.timeLimit(.minutes(1)))
@MainActor
struct SectionCountsTests {
    private func surface(
        _ scripted: ScriptedMarfa, sync: ConnectingSync, tags: TagReading
    ) throws -> OwnerSurface {
        OwnerSurface(
            server: try scripted.server(), held: [], scopes: nil, instanceID: instance, clientID: nil,
            instanceHost: "marfa.test", unsaved: nil, navigation: NavigationHub(), sync: sync,
            types: { [ItemType(id: "user.note", label: "Note", revision: "r1", origin: .registered)] },
            typeCounts: { [:] }, tags: { tags }, signOut: {}, signInAgain: { _ in })
    }

    /// The section list counts the types and tags once the copy connects, without any page being opened.
    @Test func theCountsAreReadWhenTheCopyConnects() async throws {
        let scripted = try await ScriptedMarfa.start { _ in .refusal(404, "not_found") }
        defer { scripted.stop() }
        let sync = ConnectingSync()
        let surface = try surface(
            scripted, sync: sync, tags: TagReading(tags: [TagUse(name: "plan", count: 1)], isWhole: true))

        await surface.readSectionCounts()
        #expect(surface.sectionCounts.isEmpty, "Nothing is read while the copy has not connected.")

        sync.state = .connected
        await surface.readSectionCounts()
        #expect(surface.sectionCounts[.types] == 1)
        #expect(surface.sectionCounts[.tags] == 1)
    }

    /// While the copy is still filling, a tag count is left off the section list, and the Tags page says why.
    @Test func aTagCountIsLeftOffWhileTheCopyIsStillFilling() async throws {
        let scripted = try await ScriptedMarfa.start { _ in .refusal(404, "not_found") }
        defer { scripted.stop() }
        let sync = ConnectingSync()
        sync.state = .connected
        let surface = try surface(
            scripted, sync: sync, tags: TagReading(tags: [TagUse(name: "plan", count: 1)], isWhole: false))

        await surface.readSectionCounts()

        #expect(surface.models.tags.isPartial)
        #expect(surface.sectionCounts[.types] == 1)
        #expect(surface.sectionCounts[.tags] == nil)
    }
}
