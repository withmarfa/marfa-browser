import BrowserCore
import Foundation
import Marfa
import MarfaTesting
import TestSupport
import Testing

@testable import MarfaConnection

/// What a card reads beyond its item: a table's rows, a conversation's messages, a collection's first member, and
/// where an item is or which file it holds.
@MainActor
struct CardRowsTests {
    private static let collection = ItemType(id: RowDetails.collectionType, label: "Collection")

    private static func link(_ member: String, position: Double?, added: String) -> Edge {
        var edge = ReadFixtures.edge("l-\(member)", member, "c", MarfaShellBackend.inCollection)
        edge.properties = position.map { ["position": .number($0)] } ?? [:]
        edge.createdAt = added
        return edge
    }

    @Test func whatACardReadsMoreOfFollowsItsTypesLineage() {
        #expect(RowDetails.more(of: ["user.trip", RowDetails.collectionType]) == .member)
        #expect(RowDetails.more(of: ["core.conversation"]) == .messages)
        #expect(RowDetails.more(of: ["user.budget", "core.table"]) == .table)
        #expect(RowDetails.more(of: ["core.note"]) == nil)
    }

    @Test func membersGoInTheOrderOfTheirPositionThenTheMostRecentlyAdded() {
        let links = [
            Self.link("late", position: nil, added: "2026-03-01T00:00:00Z"),
            Self.link("second", position: 2, added: "2026-01-01T00:00:00Z"),
            Self.link("early", position: nil, added: "2026-02-01T00:00:00Z"),
            Self.link("first", position: 1, added: "2026-01-02T00:00:00Z"),
        ]
        #expect(RowDetails.memberOrder(links) == ["first", "second", "late", "early"])
    }

    @Test func aCollectionsCardShowsItsFirstMemberThatIsNotACollection() async throws {
        var trip = Fixtures.item("c", title: "Trip")
        trip.type = RowDetails.collectionType
        var nested = Fixtures.item("n", title: "Nested")
        nested.type = RowDetails.collectionType
        let photo = Fixtures.item("p", title: "Photo")
        let fake = WorkingCopy.fake(
            items: [trip, nested, photo],
            edges: [
                Self.link("n", position: 1, added: "2026-01-01T00:00:00Z"),
                Self.link("p", position: 2, added: "2026-01-01T00:00:00Z"),
            ],
            itemTypes: [Fixtures.note, Self.collection])
        let details = RowDetails(copy: fake.copy, sources: SourceNames(load: nil))
        #expect(
            await eventually {
                if case .first(let member) = details.row(for: trip).card?.member { member.id == "p" } else { false }
            })
    }

    @Test func aCollectionWithNoMembersReadsAsHavingNone() async throws {
        var trip = Fixtures.item("c", title: "Trip")
        trip.type = RowDetails.collectionType
        let fake = WorkingCopy.fake(items: [trip], itemTypes: [Fixtures.note, Self.collection])
        let details = RowDetails(copy: fake.copy, sources: SourceNames(load: nil))
        #expect(await eventually { details.row(for: trip).card?.member == CardMember.none })
    }

    @Test func aTablesCellsReadByTheirColumnsKind() throws {
        let columns = try JSONObject(
            json: """
                {"item": {"type": "string"}, "amount": {"type": "number", "label": "Cost"},
                 "paid": {"type": "boolean"}, "due_at": {"type": "date"}, "who": {"type": "item"}}
                """
        ).members
        let row = TableRow(
            id: "r1",
            values: ["item": "Rent", "amount": 1450, "paid": true, "due_at": "2026-12-01", "who": "ana"],
            updatedAt: "2026-12-01T00:00:00Z")
        let blank = TableRow(id: "r2", values: ["item": "", "who": "gone"], updatedAt: "2026-12-01T00:00:00Z")
        let table = RowDetails.table(columns: columns, rows: [row, blank], titles: ["ana": "Ana"])

        #expect(table.columns.map(\.name) == ["Item", "Cost", "Paid", "Due At", "Who"])
        #expect(table.columns.map(\.isNumber) == [false, true, false, false, false])
        let due = try #require(ItemDate.parse("2026-12-01"))
        #expect(table.rows[0] == [.text("Rent"), .number(1450), .flag(true), .date(due), .text("Ana")])
        #expect(table.rows[1] == [.empty, .empty, .empty, .empty, .empty])
    }

    @Test func aColumnsNameIsMadeReadable() {
        #expect(RowDetails.label(of: "due_at") == "Due At")
        #expect(RowDetails.label(of: "first-name") == "First Name")
    }

    @Test func messagesReadNewestFirstShowOldestFirstOnOneLineEach() {
        let newestFirst = [
            TableRow(id: "3", values: ["author": "Ana", "text": "Booked.\nMeet at **9**."], updatedAt: "x"),
            TableRow(id: "2", values: ["author": "Ben", "text": ""], updatedAt: "x"),
            TableRow(id: "1", values: ["text": "Shall we?"], updatedAt: "x"),
        ]
        #expect(
            RowDetails.messages(newestFirst, patterns: CardText.Patterns()) == [
                CardMessage(author: "", text: "Shall we?"), CardMessage(author: "Ana", text: "Booked. Meet at 9."),
            ])
    }

    @Test func anItemsPlaceAndFileAreRead() {
        var place = Fixtures.item("p")
        place.properties = ["latitude": 38.7, "longitude": -9.1]
        #expect(RowDetails.card(of: place, type: nil).place == CardPlace(latitude: 38.7, longitude: -9.1))

        var nowhere = Fixtures.item("n")
        nowhere.properties = ["latitude": 91, "longitude": 0]
        #expect(RowDetails.card(of: nowhere, type: nil).place == nil)

        var file = Fixtures.item("f")
        file.properties = [MarfaShellBackend.fileField: "abc", "size_bytes": 2048]
        #expect(RowDetails.card(of: file, type: nil).file == CardFile(hash: "abc", size: 2048))
    }

    @Test func aFileNotOnThisMacIsReadForItsPictureOnlyWhenSmall() {
        #expect(CardFile(hash: "a", size: CardFile.fetchLimit).isWorthReading(held: false))
        #expect(!CardFile(hash: "a", size: CardFile.fetchLimit + 1).isWorthReading(held: false))
        #expect(!CardFile(hash: "a", size: nil).isWorthReading(held: false))
        #expect(CardFile(hash: "a", size: nil).isWorthReading(held: true))
    }
}
