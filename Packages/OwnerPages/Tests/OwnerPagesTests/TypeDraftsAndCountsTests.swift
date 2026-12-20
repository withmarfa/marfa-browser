import BrowserCore
import Foundation
import Marfa
import MarfaAPI
import MarfaTypes
import Synchronization
import TestSupport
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
        #expect(model.problems["user.note"]?.change == .words, "The refusal shows under the words, and no other row.")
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

    /// Cancel in the New Type sheet empties the draft, and a quit after it makes no call and reports nothing.
    @Test func aCancelledNewTypeIsNeverMade() async throws {
        let scripted = try await ScriptedMarfa.start { _ in .refusal(404, "not_found") }
        defer { scripted.stop() }
        let model = try typesModel(scripted, HeldTypes([]))
        model.newType = NewTypeDraft(name: "recipe", label: "Recipe")
        #expect(model.hasUnsavedDraft, "A started new type is text the quit must keep.")
        let before = scripted.requests.count

        model.cancelNewType()
        let failure = await model.saveDraft()

        #expect(failure == nil)
        #expect(model.newType == NewTypeDraft())
        #expect(model.hasUnsavedDraft == false)
        #expect(scripted.requests.count == before)
    }

    /// A quit with a type the owner has started makes no call, reports why it is not kept, and keeps the typed text.
    @Test func aStartedNewTypeIsNotMadeByAQuitAndIsReported() async throws {
        let scripted = try await ScriptedMarfa.start { _ in .refusal(404, "not_found") }
        defer { scripted.stop() }
        let model = try typesModel(scripted, HeldTypes([]))
        model.newType = NewTypeDraft(name: "recipe", label: "Recipe")
        let before = scripted.requests.count

        let failure = await model.saveDraft()

        #expect(failure == .rejected(Words.typeCreateFirst.string))
        #expect(scripted.requests.count == before)
        #expect(model.hasUnsavedDraft)
        #expect(model.newType == NewTypeDraft(name: "recipe", label: "Recipe"))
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
            typeCounts: { _ in [:] }, tags: { tags }, itemTitles: { _ in [:] }, folders: NoFolders(),
            thisMacHost: FakeThisMacHost(), bridge: FakeBridge(), signOut: {},
            signInAgain: { _ in })
    }

    /// The section list counts the types and tags when the copy connects, and reads them once: a connection that lands
    /// while the first read waits on the Marfa, and a later sync, read them no more.
    @Test func theCountsAreReadOnceWhenTheCopyConnects() async throws {
        let gate = BlockingGate()
        let scripted = try await ScriptedMarfa.start { _ in
            gate.hold()
            return .refusal(404, "not_found")
        }
        defer {
            gate.open()
            scripted.stop()
        }
        let sync = ObservedSync()
        let reads = Mutex(0)
        let surface = OwnerSurface(
            server: try scripted.server(), held: [], scopes: nil, instanceID: instance, clientID: nil,
            instanceHost: "marfa.test", unsaved: nil, navigation: NavigationHub(), sync: sync,
            types: {
                reads.withLock { $0 += 1 }
                return [ItemType(id: "user.note", label: "Note", revision: "r1", origin: .registered)]
            },
            typeCounts: { _ in [:] },
            tags: { TagReading(tags: [TagUse(name: "plan", count: 1)], completeness: .complete) },
            itemTitles: { _ in [:] }, folders: NoFolders(), thisMacHost: FakeThisMacHost(), bridge: FakeBridge(),
            signOut: {}, signInAgain: { _ in })
        #expect(await eventually { gate.arrivals > 0 }, "The first read waits on the Marfa.")
        #expect(reads.withLock { $0 } == 0, "Nothing is read while the copy has not connected.")

        sync.state = .connected
        gate.open()
        #expect(await eventually { reads.withLock { $0 } == 1 })
        await surface.readSectionCounts()
        #expect(reads.withLock { $0 } == 1, "The connection read the types and tags once.")
        #expect(surface.sectionCounts[.types] == 1)
        #expect(surface.sectionCounts[.tags] == 1)

        sync.lastCaughtUp = .now
        await surface.readSectionCounts()
        #expect(reads.withLock { $0 } == 1, "A later catch-up does not read the counts again.")
    }

    /// Plugin and host counts that could not be read while the Marfa was out of reach are read again when the copy connects.
    @Test func pluginAndHostCountsRecoverAfterAnOfflineStart() async throws {
        let online = Mutex(false)
        let scripted = try await ScriptedMarfa.start { request in
            guard online.withLock({ $0 }) else { return .refusal(404, "not_found") }
            switch (request.method, request.path) {
            case ("GET", "/plugins"):
                return .ok(PluginFixtures.list([PluginFixtures.plugin("raindrop", title: "Raindrop.io")]))
            case ("GET", "/connector-hosts"):
                return .ok(PluginFixtures.hosts([PluginFixtures.host("h1", name: "Atlas")]))
            default: return .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let sync = ObservedSync()
        let surface = OwnerSurface(
            server: try scripted.server(), held: nil, scopes: nil, instanceID: instance, clientID: nil,
            instanceHost: "marfa.test", unsaved: nil, navigation: NavigationHub(), sync: sync,
            types: { [ItemType(id: "user.note", label: "Note", revision: "r1", origin: .registered)] },
            typeCounts: { _ in [:] }, tags: { TagReading(tags: [], completeness: .complete) },
            itemTitles: { _ in [:] }, folders: NoFolders(), thisMacHost: FakeThisMacHost(), bridge: FakeBridge(),
            signOut: {},
            signInAgain: { _ in })
        #expect(await eventually { surface.models.connectors.load.failure != nil })
        #expect(surface.models.plugins.load.failure != nil)
        #expect(surface.sectionCounts[.plugins] == nil)
        #expect(surface.sectionCounts[.hosts] == nil)

        online.withLock { $0 = true }
        sync.state = .connected

        #expect(await eventually { surface.sectionCounts[.hosts] == 1 })
        #expect(surface.sectionCounts[.plugins] == 1)
        #expect(surface.sectionCounts[.types] == 1)
    }

    /// While the copy is still filling, a tag count is left off the section list, and the Tags page says why.
    @Test func aTagCountIsLeftOffWhileTheCopyIsStillFilling() async throws {
        let scripted = try await ScriptedMarfa.start { _ in .refusal(404, "not_found") }
        defer { scripted.stop() }
        let sync = ConnectingSync()
        sync.state = .connected
        let surface = try surface(
            scripted, sync: sync, tags: TagReading(tags: [TagUse(name: "plan", count: 1)], completeness: .partial))

        await surface.readSectionCounts()

        #expect(surface.models.tags.isPartial)
        #expect(surface.sectionCounts[.types] == 1)
        #expect(surface.sectionCounts[.tags] == nil)
    }

    /// A stale copy's tag count stays on the section list, and the Tags page says the counts may be out of date.
    @Test func aStaleTagCountStaysOnTheSectionList() async throws {
        let scripted = try await ScriptedMarfa.start { _ in .refusal(404, "not_found") }
        defer { scripted.stop() }
        let sync = ConnectingSync()
        sync.state = .connected
        let surface = try surface(
            scripted, sync: sync, tags: TagReading(tags: [TagUse(name: "plan", count: 1)], completeness: .stale))

        await surface.readSectionCounts()

        #expect(surface.models.tags.completeness == .stale)
        #expect(surface.models.tags.isFinal == false)
        #expect(surface.sectionCounts[.tags] == 1)
    }
}

/// A copy whose connection the test moves, observed as the app's copy is.
@MainActor @Observable
private final class ObservedSync: OwnerSync {
    var state: OwnerConnection = .opening
    var lastCaughtUp: Date?
    var unsentCount = 0

    func catchUpNow() async {}
}

/// A count source the test can make fail, as a Marfa that does not answer the count does.
private final class FlakyCounts: OwnerCountSource {
    private let answer = Mutex<(counts: [String: Int], fails: Bool)>(([:], false))

    func set(_ counts: [String: Int], fails: Bool = false) { answer.withLock { $0 = (counts, fails) } }

    func typeCounts(everyState: Bool) async throws -> [String: Int] {
        try answer.withLock { held in
            if held.fails { throw MarfaError.invalid(message: "the counts did not answer") }
            return held.counts
        }
    }
}

@Suite(.timeLimit(.minutes(1)))
@MainActor
struct DeleteCountTests {
    /// A count read that does not answer keeps the count last read, so a type that holds items is not taken for an empty one.
    @Test func aFailedCountReadKeepsTheLastCount() async throws {
        let scripted = try await ScriptedMarfa.start { _ in .refusal(404, "not_found") }
        defer { scripted.stop() }
        let counts = FlakyCounts()
        counts.set(["user.note": 2])
        let model = TypesModel(
            context: OwnerContext(server: try scripted.server(), grants: FixedGrants.everything, instanceID: instance),
            source: HeldTypes([note()]), itemCounts: counts)
        await model.reload()
        #expect(model.count(of: "user.note") == 2)

        counts.set([:], fails: true)
        await model.reload()

        #expect(model.count(of: "user.note") == 2)
    }

    /// Until the items of a type are counted, Delete Type waits, with the tip that says the count is being checked.
    @Test func deleteWaitsForACountThatIsNotKnown() async throws {
        let scripted = try await ScriptedMarfa.start { _ in .refusal(404, "not_found") }
        defer { scripted.stop() }
        let counts = FlakyCounts()
        counts.set([:], fails: true)
        let model = TypesModel(
            context: OwnerContext(server: try scripted.server(), grants: FixedGrants.everything, instanceID: instance),
            source: HeldTypes([note()]), itemCounts: counts)
        await model.reload()
        let row = try #require(model.row("user.note"))

        #expect(model.count(of: "user.note") == nil)
        #expect(TypePage.deleteBlock(of: row, in: model) == Words.typeChecking.string)

        counts.set(["user.note": 0])
        await model.reload()
        #expect(TypePage.deleteBlock(of: row, in: model) == nil)
    }
}
