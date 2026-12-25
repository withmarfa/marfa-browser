import BrowserCore
import Foundation
import Marfa
import Synchronization
import Testing

@testable import OwnerPages

private let instance = "01a1011b-b5e5-7be6-8f3b-77492475b5a4"

private final class TypeList: OwnerTypeSource, OwnerCountSource {
    private let held: Mutex<[ItemType]>
    private let counts: [String: Int]
    private let listed: [String: Int]

    init(_ types: [ItemType], counts: [String: Int] = [:], listed: [String: Int] = [:]) {
        held = Mutex(types)
        self.counts = counts
        self.listed = listed
    }

    func itemTypes() async throws -> [ItemType] { held.withLock { $0 } }
    func heldItemTypes() async throws -> [ItemType] { [] }

    func typeCounts(everyState: Bool) async throws -> [String: Int] { everyState ? counts : listed }
}

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct TypePagesLogicTests {
    @Test func subtypesSitOneStepInUnderTheirParentAndCanBeClosed() {
        let rows = [
            TypeRow(type: ItemType(id: "core.file", origin: .platform), group: .builtIn),
            TypeRow(
                type: ItemType(id: "core.file.image", parent: "core.file", origin: .platform), group: .builtIn),
            TypeRow(type: ItemType(id: "core.note", origin: .platform), group: .builtIn),
        ]
        let open = TypesModel.lines(of: rows)
        #expect(open.map(\.id) == ["core.file", "core.file.image", "core.note"])
        #expect(open.map(\.depth) == [0, 1, 0])

        let closed = TypesModel.lines(of: rows, collapsed: ["core.file"])
        #expect(closed.map(\.id) == ["core.file", "core.note"])
        #expect(TypesModel.hasSubtypes("core.file", in: rows))
        #expect(!TypesModel.hasSubtypes("core.note", in: rows))
        #expect(TypesModel.subtypeCount("core.file", in: rows) == 1)
        #expect(TypesModel.subtypeCount("core.note", in: rows) == 0)
    }

    @Test func aSubtypeWhoseParentIsElsewhereIsListedAtTheTopOfItsOwnGroup() {
        let rows = [
            TypeRow(type: ItemType(id: "user.plant.fern", parent: "core.note", origin: .registered), group: .yours)
        ]
        let lines = TypesModel.lines(of: rows)
        #expect(lines.map(\.depth) == [0])
    }

    /// A type of the owner's with a subtype, and two of Marfa's, one with a subtype: the list shows the owner's first.
    private static let keyedRows = [
        TypeRow(type: ItemType(id: "core.file", origin: .platform), group: .builtIn),
        TypeRow(type: ItemType(id: "core.file.image", parent: "core.file", origin: .platform), group: .builtIn),
        TypeRow(type: ItemType(id: "core.note", origin: .platform), group: .builtIn),
        TypeRow(type: ItemType(id: "user.plant", origin: .registered), group: .yours),
        TypeRow(type: ItemType(id: "user.plant.fern", parent: "user.plant", origin: .registered), group: .yours),
    ]

    @Test func upAndDownMoveAcrossTheGroupsAndStopAtTheEnds() {
        var cursor = TypeListCursor(collapsed: [])
        #expect(
            cursor.lines(of: Self.keyedRows).map(\.id) == [
                "user.plant", "user.plant.fern", "core.file", "core.file.image", "core.note",
            ])
        cursor.press(.down, in: Self.keyedRows)
        #expect(cursor.current == "user.plant")
        cursor.press(.up, in: Self.keyedRows)
        #expect(cursor.current == "user.plant")
        cursor.press(.down, in: Self.keyedRows)
        cursor.press(.down, in: Self.keyedRows)
        #expect(cursor.current == "core.file")
        for _ in 0..<3 { cursor.press(.down, in: Self.keyedRows) }
        #expect(cursor.current == "core.note")

        var fresh = TypeListCursor(collapsed: [])
        fresh.press(.up, in: Self.keyedRows)
        #expect(fresh.current == "core.note")
    }

    @Test func rightAndLeftOpenAndCloseTheParentAndMoveBetweenParentAndSubtype() {
        var cursor = TypeListCursor(current: "core.file", collapsed: ["core.file"])
        cursor.press(.right, in: Self.keyedRows)
        #expect(cursor.collapsed.isEmpty)
        #expect(cursor.current == "core.file")
        cursor.press(.right, in: Self.keyedRows)
        #expect(cursor.current == "core.file.image")
        cursor.press(.right, in: Self.keyedRows)
        #expect(cursor.current == "core.file.image")
        cursor.press(.left, in: Self.keyedRows)
        #expect(cursor.current == "core.file")
        cursor.press(.left, in: Self.keyedRows)
        #expect(cursor.collapsed == ["core.file"])
        cursor.press(.down, in: Self.keyedRows)
        #expect(cursor.current == "core.note")
        cursor.press(.left, in: Self.keyedRows)
        cursor.press(.right, in: Self.keyedRows)
        #expect(cursor == TypeListCursor(current: "core.note", collapsed: ["core.file"]))
    }

    @Test func hidingTheSubtypesTheKeyboardIsOnMovesItToTheirParent() {
        var cursor = TypeListCursor(current: "user.plant.fern", collapsed: [])
        cursor.toggle("user.plant", in: Self.keyedRows)
        #expect(cursor == TypeListCursor(current: "user.plant", collapsed: ["user.plant"]))
        cursor.toggle("core.file", in: Self.keyedRows)
        #expect(cursor.current == "user.plant")
    }

    @Test func aNewTypeIsValidOnlyWithAMarfaAcceptedNameAndALabel() {
        #expect(NewTypeDraft(name: "plant", label: "Plant").isValid)
        #expect(NewTypeDraft(name: "plant.fern", label: "Fern").isValid)
        #expect(!NewTypeDraft(name: "", label: "Plant").isValid)
        #expect(!NewTypeDraft(name: "Plant", label: "Plant").isValid)
        #expect(!NewTypeDraft(name: "plant.", label: "Plant").isValid)
        #expect(!NewTypeDraft(name: "1plant", label: "Plant").isValid)
        #expect(!NewTypeDraft(name: "plant", label: "   ").isValid)
        #expect(NewTypeDraft(name: "plant", label: "").isStarted)
        #expect(NewTypeDraft().isStarted == false)
    }

    @Test func deleteIsBlockedWhileItemsHoldTheTypeOrSubtypesSitUnderIt() async throws {
        let server = try await ScriptedMarfa.start { _ in .refusal(404, "not_found") }
        defer { server.stop() }
        let list = TypeList(
            [
                ItemType(id: "user.note", label: "Note", revision: "r1", origin: .registered),
                ItemType(id: "user.plant", label: "Plant", revision: "r2", origin: .registered),
                ItemType(id: "user.plant.fern", parent: "user.plant", origin: .registered),
            ], counts: ["user.note": 3, "user.plant": 0, "user.plant.fern": 0])
        let model = TypesModel(
            context: OwnerContext(server: try server.server(), grants: FixedGrants.everything, instanceID: instance),
            source: list, itemCounts: list)
        await model.reload()

        let note = try #require(model.row("user.note"))
        let plant = try #require(model.row("user.plant"))
        #expect(TypePage.deleteBlock(of: note, in: model) == Words.refusalTypeInUse.string)
        #expect(TypePage.deleteBlock(of: plant, in: model) == Words.refusalTypeHasSubtypes.string)
        #expect(TypePage.deleteBlock(of: try #require(model.row("user.plant.fern")), in: model) == nil)
    }

    @Test func aTypesPageCountsWhatItsListShowsWithItsSubtypes() async throws {
        let server = try await ScriptedMarfa.start { _ in .refusal(404, "not_found") }
        defer { server.stop() }
        let list = TypeList(
            [
                ItemType(id: "core.task", label: "Task", origin: .platform),
                ItemType(id: "common.ticket.task", parent: "core.task", origin: .plugin),
                ItemType(id: "common.ticket.task.bug", parent: "common.ticket.task", origin: .plugin),
                ItemType(id: "core.note", label: "Note", origin: .platform),
            ],
            counts: ["core.task": 60, "common.ticket.task": 900, "common.ticket.task.bug": 4],
            listed: ["core.task": 50, "common.ticket.task": 845, "common.ticket.task.bug": 3])
        let model = TypesModel(
            context: OwnerContext(server: try server.server(), grants: FixedGrants.everything, instanceID: instance),
            source: list, itemCounts: list)
        await model.reload()

        #expect(model.listedCount(of: "core.task") == 898)
        #expect(model.listedCount(of: "common.ticket.task") == 848)
        #expect(model.listedCount(of: "core.note") == 0)
        #expect(model.count(of: "core.task") == 60)
    }

    @Test func tagsListMarfasOwnFirstThenTheOwnersByCount() {
        let tags = [
            TagUse(name: "travel", count: 126), TagUse(name: "favorite", count: 23),
            TagUse(name: "music", count: 22), TagUse(name: "house", count: 84),
            TagUse(name: "ideas", count: 84),
        ]
        let listing = TagsModel.listing(of: tags)
        #expect(listing.marfa.map(\.name) == ["favorite", "conflicted-copy"])
        #expect(listing.marfa.map { $0.count ?? -1 } == [23, 0])
        #expect(listing.yours.map(\.name) == ["travel", "house", "ideas", "music"])
    }

    @Test func aTagSearchKeepsWhatContainsItIgnoringCase() {
        let tags = [TagUse(name: "Travel", count: 2), TagUse(name: "music", count: 1)]
        #expect(TagsModel.listing(of: tags, matching: "trav").yours.map(\.name) == ["Travel"])
        #expect(TagsModel.listing(of: tags, matching: "trav").marfa.isEmpty)
    }
}
