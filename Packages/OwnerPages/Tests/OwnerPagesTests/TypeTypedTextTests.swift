import BrowserCore
import Foundation
import Marfa
import TestSupport
import Testing

@testable import OwnerPages

/// What the owner has typed for a new field or a new type, while it is made, cancelled or quit from.
@Suite(.timeLimit(.minutes(1)))
@MainActor
struct TypeTypedTextTests {
    private let types = HeldTypes([
        ItemType(id: "user.note", label: "Note", plural: "Notes", revision: "r1", origin: .registered)
    ])

    private func start(
        answering other: @escaping @Sendable (ScriptedMarfa.Request, HeldTypes) -> ScriptedMarfa.Reply? = { _, _ in
            nil
        }
    ) async throws -> ScriptedMarfa {
        try await ScriptedMarfa.start { [types] in other($0, types) ?? types.answer($0) }
    }

    /// A model that has read the types, registered with `unsaved` as the app registers it.
    private func model(_ scripted: ScriptedMarfa, unsaved: UnsavedText? = nil) async throws -> TypesModel {
        let model = TypesModel(
            context: OwnerContext(server: try scripted.server(), grants: FixedGrants.everything, unsaved: unsaved),
            source: types)
        await model.reload()
        model.registerDrafts()
        return model
    }

    // MARK: A new field

    @Test func aQuitReportsAFieldThatIsNotAddedAndKeepsIt() async throws {
        let scripted = try await start()
        defer { scripted.stop() }
        let unsaved = UnsavedText()
        let model = try await model(scripted, unsaved: unsaved)
        model.newFields["user.note"] = NewFieldDraft()
        #expect(!model.hasUnsavedDraft, "An empty row holds nothing.")
        let typed = NewFieldDraft(name: "light", kind: "enum", choices: "shade, sun")
        model.newFields["user.note"] = typed

        let report = await unsaved.flushAll(reportShown: true)

        #expect(report.failures.map(\.reason) == [Words.typeAddFieldFirst("Note")])
        #expect(model.newFields["user.note"] == typed)
        #expect(scripted.writes.isEmpty)
    }

    @Test func anAddedFieldEmptiesItsRowAndCancelWaitsForIt() async throws {
        let gate = BlockingGate()
        let scripted = try await start { request, _ in
            if request.method == "PUT" { gate.hold() }
            return nil
        }
        defer {
            gate.open()
            scripted.stop()
        }
        let model = try await model(scripted)
        model.newFields["user.note"] = NewFieldDraft(name: "light")

        let adding = Task { await model.addNewField(to: "user.note") }
        #expect(await eventually { gate.arrivals == 1 })
        model.cancelNewField(of: "user.note")
        #expect(model.newFields["user.note"]?.name == "light", "The field is already being added.")
        gate.open()

        #expect(await adding.value == nil)
        #expect(model.newFields.isEmpty)
        #expect(model.row("user.note")?.type.fields.map(\.name) == ["light"])
    }

    @Test func aNameTypedWhileAFieldIsAddedStays() async throws {
        let gate = BlockingGate()
        let scripted = try await start { request, _ in
            if request.method == "PUT" { gate.hold() }
            return nil
        }
        defer {
            gate.open()
            scripted.stop()
        }
        let model = try await model(scripted)
        model.newFields["user.note"] = NewFieldDraft(name: "light")

        let adding = Task { await model.addNewField(to: "user.note") }
        #expect(await eventually { gate.arrivals == 1 })
        model.newFields["user.note"]?.name = "lighting"
        gate.open()

        #expect(await adding.value == nil)
        #expect(model.newFields["user.note"]?.name == "lighting")
        #expect(model.hasUnsavedDraft)
    }

    @Test func aFieldTheMarfaTurnsOutToHoldEmptiesItsRow() async throws {
        let scripted = try await start { request, types in
            guard request.method == "PUT" else { return nil }
            _ = types.answer(request)
            types.setAway(true)
            return .lost
        }
        defer { scripted.stop() }
        let model = try await model(scripted)
        model.newFields["user.note"] = NewFieldDraft(name: "light")
        #expect(await model.addNewField(to: "user.note") == .offline)
        #expect(model.newFields["user.note"]?.name == "light")

        types.setAway(false)
        await model.reload()

        #expect(model.newFields.isEmpty)
        #expect(model.problems.isEmpty)
    }

    // MARK: A new type

    @Test func aTypeBeingMadeIsNotCancelledAndWhatIsTypedSinceStays() async throws {
        let gate = BlockingGate()
        let scripted = try await start { request, _ in
            if request.path == "/types", request.method == "POST" { gate.hold() }
            return nil
        }
        defer {
            gate.open()
            scripted.stop()
        }
        let model = try await model(scripted)
        model.newType = NewTypeDraft(name: "recipe", label: "Recipe")

        let making = Task { await model.makeNewType() }
        #expect(await eventually { gate.arrivals == 1 })
        model.cancelNewType()
        #expect(model.newType.name == "recipe", "The type is already being made.")
        model.newType.plural = "Cookbook"
        gate.open()

        #expect(await making.value == nil)
        #expect(model.row("user.recipe")?.title == "Recipe")
        #expect(model.newType.plural == "Cookbook")
    }

    // MARK: A quit

    @Test func aQuitReportsAChangeThatIsNotMade() async throws {
        let gate = BlockingGate()
        let scripted = try await start { request, _ in
            guard request.method == "PUT" else { return nil }
            gate.hold()
            return .refusal(400, "validation_error", "the days are refused")
        }
        defer {
            gate.open()
            scripted.stop()
        }
        let unsaved = UnsavedText()
        let model = try await model(scripted, unsaved: unsaved)

        let feed = Task { await model.change("user.note", [.feedDays(7)]) }
        #expect(await eventually { gate.arrivals == 1 })
        let finishing = Task.immediate { await unsaved.finishWork() }
        gate.open()

        let failure = try #require(await feed.value)
        #expect(await finishing.value == [.init(name: Words.typeWork.string, reason: failure.message)])
        #expect(!unsaved.hasWork)
    }
}
