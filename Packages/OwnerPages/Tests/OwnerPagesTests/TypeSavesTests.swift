import Foundation
import Marfa
import TestSupport
import Testing

@testable import OwnerPages

/// Saves against a Marfa that keeps what it is sent, with a copy on this Mac that is behind it.
@Suite(.timeLimit(.minutes(1)))
@MainActor
struct TypeSavesTests {
    private static let ripe = NewTypeField(
        name: "ripe_on", label: "Ripe on", kind: "date", choices: [], isRequired: false, isSearchable: false)

    private let types = HeldTypes([
        ItemType(id: "user.note", label: "Note", plural: "Notes", revision: "r1", origin: .registered)
    ])

    private func model(_ scripted: ScriptedMarfa) throws -> TypesModel {
        TypesModel(
            context: OwnerContext(server: try scripted.server(), grants: FixedGrants.everything), source: types)
    }

    private func start(
        answering other: @escaping @Sendable (ScriptedMarfa.Request, HeldTypes) -> ScriptedMarfa.Reply? = { _, _ in
            nil
        }
    ) async throws -> ScriptedMarfa {
        try await ScriptedMarfa.start { [types] in other($0, types) ?? types.answer($0) }
    }

    private func type(_ label: String, plural: String? = nil, in model: TypesModel) throws {
        var draft = try #require(model.draft(for: "user.note"))
        draft.label = label
        if let plural { draft.plural = plural }
        model.drafts["user.note"] = draft
    }

    // MARK: What the page shows

    @Test func aSavedChangeStaysOnThePageAndTheNextOneIsTaken() async throws {
        let scripted = try await start()
        defer { scripted.stop() }
        let model = try model(scripted)
        await model.reload()

        #expect(await model.change("user.note", [.label("Jotting")]) == nil)
        #expect(model.row("user.note")?.title == "Jotting")
        #expect(await model.change("user.note", [.feedDays(7)]) == nil)
        #expect(model.row("user.note")?.type.feedDays == 7)
    }

    @Test func aChangeShowsFromItsOwnAnswerWhenTheTypesCannotBeReadAfterIt() async throws {
        let scripted = try await start()
        defer { scripted.stop() }
        let model = try model(scripted)
        await model.reload()
        types.setAway(true)

        #expect(await model.change("user.note", [.label("Jotting"), .plural("")]) == nil)
        #expect(await model.change("user.note", [.feedDays(7), .addField(Self.ripe)]) == nil)

        let shown = try #require(model.row("user.note")).type
        #expect(shown.label == "Jotting")
        #expect(shown.plural == "Jottings", "The Marfa makes the plural that was taken away.")
        #expect(shown.feedDays == 7)
        #expect(shown.fields.map(\.name) == ["ripe_on"])
    }

    @Test func thePageShowsTheCopysTypesOnlyWhereTheMarfaCannotBeReached() async throws {
        let scripted = try await start()
        defer { scripted.stop() }
        let model = try model(scripted)
        types.replace([ItemType(id: "user.note", label: "Jotting", revision: "r2", origin: .registered)])
        types.setAway(true)
        await model.reload()
        #expect(model.row("user.note")?.title == "Note")
        #expect(model.load == .loaded)

        types.setAway(false)
        await model.reload()
        #expect(model.row("user.note")?.title == "Jotting")

        types.setAway(true)
        await model.reload()
        #expect(model.row("user.note")?.title == "Jotting", "The copy may be behind what the page already read.")
    }

    @Test func aDeletedTypeGoesFromThePageWithItsUnsavedWords() async throws {
        let scripted = try await start()
        defer { scripted.stop() }
        let model = try model(scripted)
        await model.reload()
        try type("Jotting", in: model)
        types.setAway(true)

        #expect(await model.delete("user.note") == nil)

        #expect(model.rows.isEmpty)
        #expect(!model.hasUnsavedDraft)
    }

    // MARK: One save after another

    @Test func anIconChosenWhileWordsAreTypedLeavesThemToSave() async throws {
        let scripted = try await start()
        defer { scripted.stop() }
        let model = try model(scripted)
        await model.reload()
        try type("Jotting", in: model)

        #expect(await model.setIcon("lucide:leaf", of: "user.note") == nil)
        #expect(await model.saveWords(of: "user.note") == nil)

        #expect(model.row("user.note")?.type.icon == "lucide:leaf")
        #expect(model.row("user.note")?.title == "Jotting")
    }

    @Test func savesThatOverlapSendEachWordOnce() async throws {
        let gate = BlockingGate()
        let scripted = try await start { request, _ in
            if request.method == "PUT" { gate.hold() }
            return nil
        }
        defer {
            gate.open()
            scripted.stop()
        }
        let model = try model(scripted)
        await model.reload()
        try type("Jotting", in: model)

        async let first = model.saveWords(of: "user.note")
        #expect(await eventually { gate.arrivals == 1 })
        async let same = model.saveWords(of: "user.note")
        try type("Jotting", plural: "Scraps", in: model)
        async let more = model.saveWords(of: "user.note")
        gate.open()

        #expect(await [first, same, more] == [nil, nil, nil])
        #expect(scripted.writes.count == 2)
        #expect(model.row("user.note")?.type.plural == "Scraps")
        #expect(!model.hasUnsavedDraft)
    }

    // MARK: Lost answers

    @Test(arguments: [ScriptedMarfa.Reply.lost, .ok("{}")])
    func aChangeTheMarfaMadeIsSavedWhateverBecameOfItsAnswer(_ reply: ScriptedMarfa.Reply) async throws {
        let scripted = try await start { request, types in
            guard request.method == "PUT" else { return nil }
            _ = types.answer(request)
            return reply
        }
        defer { scripted.stop() }
        let model = try model(scripted)
        await model.reload()
        try type("Jotting", in: model)

        #expect(await model.saveWords(of: "user.note") == nil)
        #expect(await model.change("user.note", [.plural(""), .feedDays(7), .addField(Self.ripe)]) == nil)
        #expect(await model.setIcon("lucide:leaf", of: "user.note") == nil)

        #expect(model.row("user.note")?.title == "Jotting")
        #expect(!model.hasUnsavedDraft)
        #expect(model.problems.isEmpty)
    }

    @Test func aChangeThatNeverReachedTheMarfaIsNotSaved() async throws {
        let scripted = try await start { request, _ in request.method == "PUT" ? .lost : nil }
        defer { scripted.stop() }
        let model = try model(scripted)
        await model.reload()
        try type("Jotting", in: model)

        #expect(await model.saveWords(of: "user.note") == .offline)

        #expect(model.drafts["user.note"]?.label == "Jotting")
        #expect(model.hasUnsavedDraft)
    }

    /// The page learns that a change was made only when it can read the types again.
    @Test func wordsTheMarfaTurnsOutToHoldAreNoLongerUnsaved() async throws {
        let scripted = try await start { request, types in
            guard request.method == "PUT" else { return nil }
            _ = types.answer(request)
            types.setAway(true)
            return .lost
        }
        defer { scripted.stop() }
        let model = try model(scripted)
        await model.reload()
        try type("Jotting", in: model)
        #expect(await model.saveWords(of: "user.note") == .offline)
        #expect(model.hasUnsavedDraft)

        types.setAway(false)
        await model.reload()

        #expect(!model.hasUnsavedDraft)
        #expect(model.problems.isEmpty)
    }

    @Test func aNewTypeTheMarfaMadeIsMadeThoughItsAnswerWasLost() async throws {
        let scripted = try await start { request, types in
            guard request.path == "/types", request.method == "POST" else { return nil }
            _ = types.answer(request)
            return .lost
        }
        defer { scripted.stop() }
        let model = try model(scripted)
        await model.reload()

        #expect(await model.make(NewType(name: "recipe", label: "Recipe", icon: "lucide:book-open")) == nil)
        #expect(model.row("user.recipe")?.title == "Recipe")
        #expect(model.problems.isEmpty)
        #expect(await model.make(NewType(name: "note", label: "Memo")) != nil, "The ID is another type's.")
    }

    // MARK: Refused before it is sent

    /// Equal types have equal revisions, so a type changed and then changed back would be replaced with what was read
    /// between the two.
    @Test func aDefinitionOfAnotherRevisionIsNeverSent() async throws {
        let scripted = try await start()
        defer { scripted.stop() }
        let model = try model(scripted)
        await model.reload()
        types.replace([ItemType(id: "user.note", label: "Memo", revision: "r2", origin: .registered)])

        #expect(await model.change("user.note", [.feedDays(7)])?.isConflict == true)

        #expect(scripted.writes.isEmpty)
        #expect(model.conflicts["user.note"]?.current?.label == "Memo")
    }

    @Test func aNameWithAHyphenIsMade() async throws {
        let scripted = try await start()
        defer { scripted.stop() }
        let model = try model(scripted)
        model.newType = NewTypeDraft(name: "field-note", label: "Field Note")

        #expect(await model.makeNewType() == nil)
        #expect(scripted.writes.last?.json?["id"] as? String == "user.field-note")
    }
}
