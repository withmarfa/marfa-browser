import BrowserCore
import Foundation
import Marfa
import Synchronization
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

    private func model(
        _ scripted: ScriptedMarfa, source: (any OwnerTypeSource)? = nil, unsaved: UnsavedText? = nil
    ) throws -> TypesModel {
        TypesModel(
            context: OwnerContext(server: try scripted.server(), grants: FixedGrants.everything, unsaved: unsaved),
            source: source ?? types)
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

    @Test func theCopysTypeNeverComesBackOverASavedChange() async throws {
        let scripted = try await start()
        defer { scripted.stop() }
        let model = try model(scripted)
        types.setAway(true)
        await model.reload()

        #expect(await model.change("user.note", [.label("Jotting")]) == nil)
        #expect(model.row("user.note")?.title == "Jotting")
    }

    @Test func theCopysTypeNeverComesBackAfterItIsDeleted() async throws {
        let scripted = try await start()
        defer { scripted.stop() }
        let model = try model(scripted)
        types.setAway(true)
        await model.reload()

        #expect(await model.delete("user.note") == nil)
        #expect(model.row("user.note") == nil)
    }

    @Test func aNewIconShowsAndTheNextChangeIsTakenWhenTheTypesCannotBeReadAfterIt() async throws {
        let scripted = try await start()
        defer { scripted.stop() }
        let model = try model(scripted)
        await model.reload()
        types.setAway(true)

        #expect(await model.setIcon("lucide:leaf", of: "user.note") == nil)
        #expect(model.row("user.note")?.type.icon == "lucide:leaf")
        #expect(await model.change("user.note", [.feedDays(7)]) == nil)
    }

    @Test func anIconTakenAwayGoesFromThePageAndTheNextChangeIsTaken() async throws {
        let scripted = try await start()
        defer { scripted.stop() }
        types.replace([
            ItemType(id: "user.note", label: "Note", revision: "r1", icon: "lucide:leaf", origin: .registered)
        ])
        let model = try model(scripted)
        await model.reload()
        types.setAway(true)

        #expect(await model.setIcon(nil, of: "user.note") == nil)
        #expect(try #require(model.row("user.note")).type.icon == nil)
        #expect(scripted.writes.last?.method == "DELETE")
        #expect(await model.change("user.note", [.feedDays(7)]) == nil)
    }

    /// The Marfa answers a change with what the type declares itself.
    @Test func aTypeKeepsTheIconItTakesFromItsParentWhenItIsChanged() async throws {
        let scripted = try await start { request, _ in
            guard request.method == "PUT" else { return nil }
            return .ok(
                #"{"id":"user.note","parent":"user.paper","label":"Jotting","plural":"Jottings","fields":{},"#
                    + #""own_roles":[],"version":2,"revision":"r2","creatable":true,"#
                    + #""provenance":{"origin":"registered"}}"#)
        }
        defer { scripted.stop() }
        types.replace([
            ItemType(
                id: "user.note", label: "Note", parent: "user.paper", revision: "r1", icon: "lucide:leaf",
                origin: .registered)
        ])
        let model = try model(scripted)
        await model.reload()
        types.setAway(true)

        #expect(await model.change("user.note", [.label("Jotting")]) == nil)

        #expect(model.row("user.note")?.title == "Jotting")
        #expect(model.row("user.note")?.type.icon == "lucide:leaf")
    }

    @Test func theCopyIsNotShownOverWhatTheMarfaAnsweredMeanwhile() async throws {
        let scripted = try await start()
        defer { scripted.stop() }
        let slow = SlowTypes(of: types)
        let model = try model(scripted, source: slow)
        types.setAway(true)
        slow.holdNextRead()
        let first = Task { await model.reload() }
        #expect(await eventually { slow.isHolding })

        types.setAway(false)
        types.replace([ItemType(id: "user.note", label: "Jotting", revision: "r2", origin: .registered)])
        await model.reload()
        slow.answer()
        await first.value

        #expect(model.row("user.note")?.title == "Jotting")
    }

    @Test func aReadFromBeforeAChangeIsNotShownOverIt() async throws {
        let scripted = try await start()
        defer { scripted.stop() }
        let slow = SlowTypes(of: types)
        let model = try model(scripted, source: slow)
        await model.reload()
        slow.holdNextRead()
        let read = Task { await model.reload() }
        #expect(await eventually { slow.isHolding })

        #expect(await model.change("user.note", [.label("Jotting")]) == nil)
        slow.answer()
        await read.value

        #expect(model.row("user.note")?.title == "Jotting")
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

    @Test func aReadThatAnswersAfterANewerOneIsNotShown() async throws {
        let scripted = try await start()
        defer { scripted.stop() }
        let slow = SlowTypes(of: types)
        let model = try model(scripted, source: slow)
        await model.reload()
        slow.holdNextRead()
        let first = Task { await model.reload() }
        #expect(await eventually { slow.isHolding })

        types.replace([ItemType(id: "user.note", label: "Theirs", revision: "r2", origin: .registered)])
        await model.reload()
        slow.answer()
        await first.value

        #expect(model.row("user.note")?.title == "Theirs")
    }

    /// The read answers what the Marfa held before the change, so it can't tell whether the change was made.
    @Test func aReadFromBeforeAChangeThatFailedShowsAndSettlesNoWords() async throws {
        let scripted = try await start { request, types in
            guard request.method == "PUT" else { return nil }
            _ = types.answer(request)
            types.setAway(true)
            return .lost
        }
        defer { scripted.stop() }
        let slow = SlowTypes(of: types)
        let model = try model(scripted, source: slow)
        await model.reload()
        types.replace([
            ItemType(id: "user.note", label: "Note", plural: "Notes", revision: "r1", origin: .registered),
            ItemType(id: "user.food", label: "Food", revision: "f1", origin: .registered),
        ])
        slow.holdNextRead()
        let read = Task { await model.reload() }
        #expect(await eventually { slow.isHolding })
        try type("Jotting", in: model)
        #expect(await model.saveWords(of: "user.note") == .offline)
        try type("Note", in: model)

        slow.answer()
        await read.value

        #expect(model.row("user.food") != nil)
        #expect(model.hasUnsavedDraft, "The Marfa may hold the word that was sent.")
    }

    @Test func aWordTypedBackWhileItsSaveIsUnderWayIsKept() async throws {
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
        let save = Task { await model.saveWords(of: "user.note") }
        #expect(await eventually { gate.arrivals == 1 })

        try type("Note", in: model)
        gate.open()
        #expect(await save.value == nil)

        #expect(model.draft(for: "user.note")?.label == "Note")
        #expect(await model.saveDraft() == nil)
        #expect(model.row("user.note")?.type.label == "Note")
    }

    @Test func aDeleteThatWaitedIsNotMadeOverAnotherSignInsChange() async throws {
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
        let feed = Task { await model.change("user.note", [.feedDays(7)]) }
        #expect(await eventually { gate.arrivals == 1 })
        let delete = Task { await model.delete("user.note") }
        #expect(await eventually { model.isUnderWay(.delete, of: "user.note") })

        types.replace([
            ItemType(id: "user.note", label: "Note", description: "Theirs", revision: "r9", origin: .registered)
        ])
        gate.open()

        #expect(await feed.value != nil)
        #expect(await delete.value != nil)
        #expect(!scripted.writes.contains { $0.method == "DELETE" })
    }

    @Test func aChangeIsNotReportedSavedWhenTheTypesCannotBeReadAfterItFails() async throws {
        let isAway = Mutex(false)
        let scripted = try await start { request, types in
            if isAway.withLock({ $0 }) { return .lost }
            guard request.method == "PUT" else { return nil }
            isAway.withLock { $0 = true }
            _ = types.answer(request)
            return .lost
        }
        defer { scripted.stop() }
        types.replace([ItemType(id: "user.note", label: "Note", revision: "r1", feedDays: 30, origin: .registered)])
        let model = try model(scripted)
        await model.reload()
        types.setAway(true)

        #expect(await model.change("user.note", [.feedDays(7)]) != nil)
        #expect(await model.change("user.note", [.feedDays(30)]) != nil, "The Marfa holds 7.")
    }

    @Test func anIconDoesNotLetTheNextChangeReplaceAnotherSignIns() async throws {
        let scripted = try await start { request, types in
            guard request.path.hasSuffix("/icon") else { return nil }
            let answer = types.answer(request)
            types.replace([
                ItemType(id: "user.note", label: "Note", revision: "r9", feedDays: 90, origin: .registered)
            ])
            return answer
        }
        defer { scripted.stop() }
        let model = try model(scripted)
        await model.reload()
        types.setAway(true)
        _ = await model.setIcon("lucide:leaf", of: "user.note")

        #expect(model.row("user.note")?.type.revision != "r9" || model.row("user.note")?.type.feedDays == 90)
        #expect(await model.change("user.note", [.feedDays(7)]) != nil)
    }

    /// The definition of a type does not say what it takes from its parent, which another sign-in changes with the icon.
    @Test func anIconDoesNotLetTheNextChangeReplaceWhatAParentNowGives() async throws {
        let isChanged = Mutex(false)
        let scripted = try await start { request, types in
            if request.path.hasSuffix("/icon") {
                isChanged.withLock { $0 = true }
                types.replace([
                    ItemType(id: "user.note", label: "Note", revision: "r9", icon: "lucide:leaf", origin: .registered)
                ])
                return .ok(#"{"id":"user.note","icon":"lucide:leaf"}"#)
            }
            guard request.method == "GET", request.path == "/types/user.note", isChanged.withLock({ $0 }) else {
                return nil
            }
            return HeldTypes([
                ItemType(
                    id: "user.note", label: "Note", revision: "r9", icon: "lucide:leaf", feedDays: 90,
                    origin: .registered)
            ]).answer(request)
        }
        defer { scripted.stop() }
        let model = try model(scripted)
        await model.reload()
        types.setAway(true)

        #expect(await model.setIcon("lucide:leaf", of: "user.note") == nil)
        #expect(await model.change("user.note", [.feedDays(7)])?.isConflict == true)
    }

    @Test func anIconTheMarfaTookIsSavedThoughTheTypeCannotBeReadAfterIt() async throws {
        let isTaken = Mutex(false)
        let scripted = try await start { request, _ in
            if request.path.hasSuffix("/icon") { isTaken.withLock { $0 = true } }
            return request.method == "GET" && isTaken.withLock { $0 } ? .lost : nil
        }
        defer { scripted.stop() }
        let model = try model(scripted)
        await model.reload()
        types.setAway(true)

        #expect(await model.setIcon("lucide:leaf", of: "user.note") == nil)

        #expect(model.row("user.note")?.type.icon == "lucide:leaf")
        #expect(model.problems.isEmpty)
    }

    @Test func aRequiredFieldIsNotTheOptionalOne() {
        let theirs = TypeField(
            name: "ripe_on", label: "Ripe on", type: "date", required: true, declaredBy: "user.note",
            definition: Self.ripe.definition)
        let type = ItemType(id: "user.note", label: "Note", revision: "r1", fields: [theirs], origin: .registered)
        #expect(!TypeEdit.addField(Self.ripe).isMade(on: type))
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

    @Test func changesToTwoTypesAtOnceAreAllMade() async throws {
        let scripted = try await start()
        defer { scripted.stop() }
        types.replace([
            ItemType(id: "user.note", label: "Note", plural: "Notes", revision: "r1", origin: .registered),
            ItemType(id: "user.food", label: "Food", plural: "Foods", revision: "f1", origin: .registered),
        ])
        let model = try model(scripted)
        await model.reload()
        try type("Jotting", in: model)

        async let words = model.saveWords(of: "user.note")
        async let label = model.change("user.food", [.label("Meal")])
        async let feed = model.change("user.food", [.feedDays(30)])

        #expect(await [words, label, feed] == [nil, nil, nil])
        #expect(model.rows.map(\.title) == ["Jotting", "Meal"])
        #expect(model.row("user.food")?.type.feedDays == 30)
        #expect(!model.hasUnsavedDraft)
    }

    @Test func aFieldAddedTwiceIsAddedOnce() async throws {
        let scripted = try await start()
        defer { scripted.stop() }
        let model = try model(scripted)
        await model.reload()

        async let first = model.change("user.note", [.addField(Self.ripe)])
        async let second = model.change("user.note", [.addField(Self.ripe)])

        #expect(await [first, second] == [nil, nil])
        #expect(scripted.writes.count == 1)
        #expect(model.row("user.note")?.type.fields.count == 1)
        #expect(model.problems.isEmpty)
    }

    @Test func aQuitWaitsForAChangeThatWaitsForAnother() async throws {
        let gate = BlockingGate()
        let scripted = try await start { request, _ in
            if request.path.hasSuffix("/icon") { gate.hold() }
            return nil
        }
        defer {
            gate.open()
            scripted.stop()
        }
        let unsaved = UnsavedText()
        let model = try model(scripted, unsaved: unsaved)
        await model.reload()

        let icon = Task { await model.setIcon("lucide:leaf", of: "user.note") }
        #expect(await eventually { gate.arrivals == 1 })
        let feed = Task { await model.change("user.note", [.feedDays(7)]) }
        #expect(await eventually { model.isUnderWay(.feed, of: "user.note") })
        let finishing = Task.immediate { await unsaved.finishWork() }
        gate.open()

        #expect(await finishing.value.isEmpty)
        #expect(scripted.writes.count == 2, "The quit goes on before the feed days are sent.")
        _ = await [icon.value, feed.value]
        #expect(!unsaved.hasWork)
    }

    // MARK: Another sign-in's words

    /// The feed days another sign-in set are the ones asked for, whether the change was lost on its way back or never
    /// made, and the label it changed is the one the owner is typing.
    @Test(arguments: [true, false])
    func aWordAnotherSignInChangedIsAskedAboutThoughTheChangeIsThere(isLost: Bool) async throws {
        let theirs = ItemType(id: "user.note", label: "Theirs", revision: "r3", feedDays: 7, origin: .registered)
        let sent = Mutex(false)
        let scripted = try await start { request, types in
            guard isLost, request.method == "PUT", !sent.withLock({ $0 }) else { return nil }
            sent.withLock { $0 = true }
            types.replace([theirs])
            return .lost
        }
        defer { scripted.stop() }
        let model = try model(scripted)
        await model.reload()
        try type("Mine", in: model)
        if !isLost { types.replace([theirs]) }

        #expect(await model.change("user.note", [.feedDays(7)]) == nil)
        #expect(await model.saveWords(of: "user.note")?.isConflict == true)

        #expect(try await types.itemTypes().first?.label == "Theirs")
        #expect(model.drafts["user.note"]?.label == "Mine")
    }

    /// The answer to a change of icon comes from a read of the type, which can hold more than the icon.
    @Test func aWordAnotherSignInChangedWithTheIconIsAskedAbout() async throws {
        let scripted = try await start { request, types in
            guard request.path.hasSuffix("/icon") else { return nil }
            types.replace([
                ItemType(id: "user.note", label: "Theirs", revision: "r9", icon: "lucide:leaf", origin: .registered)
            ])
            return .ok("{}")
        }
        defer { scripted.stop() }
        let model = try model(scripted)
        await model.reload()
        try type("Mine", in: model)

        _ = await model.setIcon("lucide:leaf", of: "user.note")

        #expect(model.isDisputed("user.note"))
        #expect(await model.saveWords(of: "user.note")?.isConflict == true)
        #expect(scripted.writes.count == 1, "Only the icon is sent.")
    }

    @Test func aWordTypedBackToWhatItWasTakesWhatTheMarfaHolds() async throws {
        let scripted = try await start()
        defer { scripted.stop() }
        let model = try model(scripted)
        await model.reload()
        try type("Mine", in: model)
        types.replace([ItemType(id: "user.note", label: "Theirs", revision: "r2", origin: .registered)])
        await model.reload()
        #expect(model.isDisputed("user.note"))

        try type("Note", in: model)
        #expect(!model.isDisputed("user.note"))
        #expect(await model.saveWords(of: "user.note") == nil)

        #expect(model.draft(for: "user.note")?.label == "Theirs")
        #expect(scripted.writes.isEmpty)
    }

    @Test func aConflictGoesOnceNothingIsDisputed() async throws {
        let scripted = try await start()
        defer { scripted.stop() }
        let model = try model(scripted)
        await model.reload()
        try type("Mine", in: model)
        types.replace([ItemType(id: "user.note", label: "Theirs", revision: "r2", origin: .registered)])
        #expect(await model.saveWords(of: "user.note")?.isConflict == true)

        types.replace([ItemType(id: "user.note", label: "Mine", revision: "r3", origin: .registered)])
        await model.reload()

        #expect(!model.hasUnsavedDraft)
        #expect(!model.isDisputed("user.note"))
        #expect(model.problems.isEmpty)
        model.useCurrent("user.note")
        #expect(model.draft(for: "user.note")?.label == "Mine")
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

    @Test func aWordTypedBackAfterItsSaveWasLostIsKept() async throws {
        let isLost = Mutex(true)
        let scripted = try await start { request, types in
            guard request.method == "PUT", isLost.withLock({ $0 }) else { return nil }
            isLost.withLock { $0 = false }
            _ = types.answer(request)
            types.setAway(true)
            return .lost
        }
        defer { scripted.stop() }
        let model = try model(scripted)
        await model.reload()
        try type("Jotting", in: model)
        #expect(await model.saveWords(of: "user.note") == .offline)
        try type("Note", in: model)
        #expect(model.hasUnsavedDraft)
        #expect(await model.saveDraft() == .offline)

        types.setAway(false)
        #expect(await model.saveDraft() == nil)

        #expect(try await types.itemTypes().first?.label == "Note")
        #expect(!model.hasUnsavedDraft)
    }

    @Test func wordsWhoseSaveWasLostAreNotTakenAsSavedByAnotherChange() async throws {
        let isLost = Mutex(true)
        let scripted = try await start { request, _ in
            guard request.method == "PUT", isLost.withLock({ $0 }) else { return nil }
            isLost.withLock { $0 = false }
            return .lost
        }
        defer { scripted.stop() }
        let model = try model(scripted)
        await model.reload()
        try type("Jotting", in: model)
        types.setAway(true)
        #expect(await model.saveWords(of: "user.note") == .offline)

        #expect(await model.change("user.note", [.feedDays(7)]) == nil)

        #expect(model.drafts["user.note"]?.label == "Jotting")
        #expect(model.hasUnsavedDraft)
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

    @Test func aDeleteTheMarfaMadeIsMadeThoughItsAnswerWasLost() async throws {
        let scripted = try await start { request, types in
            guard request.method == "DELETE" else { return nil }
            _ = types.answer(request)
            return .lost
        }
        defer { scripted.stop() }
        let model = try model(scripted)
        await model.reload()
        try type("Jotting", in: model)

        #expect(await model.delete("user.note") == nil)

        #expect(model.row("user.note") == nil)
        #expect(!model.hasUnsavedDraft)
        #expect(model.problems.isEmpty)
    }

    /// Nothing the page reads says which icon is the author's, so the page cannot tell that one was taken away.
    @Test func anIconTakenAwayIsReportedWhereItsAnswerWasLost() async throws {
        let scripted = try await start { request, types in
            guard request.method == "DELETE" else { return nil }
            _ = types.answer(request)
            return .lost
        }
        defer { scripted.stop() }
        types.replace([
            ItemType(id: "user.note", label: "Note", revision: "r1", icon: "lucide:leaf", origin: .registered)
        ])
        let model = try model(scripted)
        await model.reload()

        #expect(await model.setIcon(nil, of: "user.note") == .offline)

        #expect(try #require(model.row("user.note")).type.icon == nil, "The page shows what the Marfa holds.")
        #expect(model.problems["user.note"]?.change == .icon)
    }

    // MARK: Text for a type that is gone

    /// Quits as the app does, and answers whether it quits and what it asked about first.
    private func quit(_ unsaved: UnsavedText, anyway: Bool = false) async -> (goes: Bool, reasons: [String]) {
        var reasons: [String] = []
        let goes = await QuitDecision(
            text: unsaved, flush: { await unsaved.flushAll(reportShown: true) }, signOutIsRunning: { false },
            work: QuitDecision.Work(isUnderWay: { false }, askToStop: { true }, stop: {}),
            askQuitAnyway: { report in
                reasons = report.failures.map(\.reason)
                return anyway
            }
        ).decide()
        return (goes, reasons)
    }

    /// No page shows the type, so Quit Anyway is the way out.
    @Test(arguments: [true, false])
    func whatIsTypedForATypeAnotherSignInRemovedStopsAQuit(isField: Bool) async throws {
        let scripted = try await start()
        defer { scripted.stop() }
        let unsaved = UnsavedText()
        let model = try model(scripted, unsaved: unsaved)
        model.registerDrafts()
        await model.reload()
        if isField {
            model.newFields["user.note"] = NewFieldDraft(name: "ripe_on")
        } else {
            try type("Jotting", in: model)
        }
        types.replace([])
        await model.reload()

        #expect(await quit(unsaved) == (false, [OwnerFailure.notFound.message]))
        #expect(model.hasUnsavedDraft)
        #expect(await quit(unsaved, anyway: true).goes)
    }

    @Test func aQuitThatFindsTheTypeGoneKeepsWordsWhoseSaveFailedOffline() async throws {
        let isAway = Mutex(true)
        let scripted = try await start { _, _ in isAway.withLock { $0 } ? .lost : nil }
        defer { scripted.stop() }
        let unsaved = UnsavedText()
        let model = try model(scripted, unsaved: unsaved)
        model.registerDrafts()
        await model.reload()
        try type("Jotting", in: model)
        types.setAway(true)
        #expect(await model.saveWords(of: "user.note") == .offline)

        types.replace([])
        types.setAway(false)
        isAway.withLock { $0 = false }

        #expect(await quit(unsaved) == (false, [OwnerFailure.notFound.message]))
        #expect(model.drafts["user.note"]?.label == "Jotting")
    }

    @Test func aQuitWhoseSaveFindsAnotherTypeGoneKeepsTheWordsForIt() async throws {
        let scripted = try await start()
        defer { scripted.stop() }
        let food = ItemType(id: "user.food", label: "Food", revision: "f1", origin: .registered)
        types.replace([food, ItemType(id: "user.note", label: "Note", revision: "r1", origin: .registered)])
        let unsaved = UnsavedText()
        let model = try model(scripted, unsaved: unsaved)
        model.registerDrafts()
        await model.reload()
        var draft = try #require(model.draft(for: food.id))
        draft.label = "Meal"
        model.drafts[food.id] = draft
        try type("Jotting", in: model)
        types.replace([food])

        #expect(await quit(unsaved) == (false, [OwnerFailure.notFound.message]))
        #expect(model.row(food.id)?.title == "Meal")
        #expect(model.drafts["user.note"]?.label == "Jotting")
    }

    @Test func wordsTypedAfterADeleteWhoseAnswerWasLostAreKept() async throws {
        let scripted = try await start { request, types in
            guard request.method == "DELETE" else { return nil }
            _ = types.answer(request)
            types.setAway(true)
            return .lost
        }
        defer { scripted.stop() }
        let model = try model(scripted)
        await model.reload()
        #expect(await model.delete("user.note") == .offline)
        try type("Jotting", in: model)

        types.setAway(false)
        await model.reload()

        #expect(model.problems.isEmpty)
        #expect(await model.saveDraft() == .notFound)
        #expect(model.drafts["user.note"]?.label == "Jotting")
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
        #expect(model.row("user.note")?.title == "Memo")
        types.replace([
            ItemType(id: "user.note", label: "Memo", revision: "r3", icon: "lucide:car", origin: .registered)
        ])
        #expect(await model.setIcon("lucide:leaf", of: "user.note")?.isConflict == true)
        #expect(model.row("user.note")?.type.icon == "lucide:car")

        #expect(scripted.writes.isEmpty)
        #expect(model.problems["user.note"]?.change == .icon, "The reason shows under what was asked last.")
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

/// The types, with one read that answers with what it read only when the test says so.
private final class SlowTypes: OwnerTypeSource {
    private enum Hold { case none, next, now }

    private let types: HeldTypes
    private let hold = Mutex(Hold.none)
    private let (answers, continuation) = AsyncStream<Void>.makeStream()

    init(of types: HeldTypes) { self.types = types }

    var isHolding: Bool { hold.withLock { $0 == .now } }

    func holdNextRead() { hold.withLock { $0 = .next } }
    func answer() { continuation.finish() }

    func itemTypes() async throws -> [ItemType] { await late(try await types.itemTypes()) }
    func heldItemTypes() async throws -> [ItemType] { await late(try await types.heldItemTypes()) }

    private func late(_ read: [ItemType]) async -> [ItemType] {
        let waits = hold.withLock {
            guard $0 == .next else { return false }
            $0 = .now
            return true
        }
        if waits { for await _ in answers {} }
        return read
    }
}
