import BrowserCore
import Foundation
import Marfa
import Testing

@testable import MarfaConnection

/// What a card reads beyond its item: a table's rows, a conversation's messages, which collections count members, and
/// where an item is or which file it holds.
@MainActor
struct CardRowsTests {
    @Test func whatACardReadsMoreOfFollowsItsTypesLineage() {
        #expect(RowDetails.more(of: ["user.trip", RowDetails.collectionType]) == .member)
        #expect(RowDetails.more(of: ["core.conversation"]) == .messages)
        #expect(RowDetails.more(of: ["user.budget", "core.table"]) == .table)
        #expect(RowDetails.more(of: ["core.note"]) == nil)
    }

    @Test func aCollectionOfAnyKindCountsTheItemsLinkedToItAndAnythingElseItsChildren() {
        let counted = RowDetails.counted(
            ["n", "c", "t"],
            [
                nil, RowDetails.more(of: [RowDetails.collectionType]),
                RowDetails.more(of: ["user.trip", RowDetails.collectionType]),
            ])
        #expect(counted.children == ["n"])
        #expect(counted.members == ["c", "t"])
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

    @Test func aFileNotOnThisMacIsDownloadedForItsPictureOnlyWhenKnownToBeSmall() {
        #expect(CardFile(hash: "a", size: CardFile.downloadLimit).isSmallEnoughToDownload)
        #expect(!CardFile(hash: "a", size: CardFile.downloadLimit + 1).isSmallEnoughToDownload)
        #expect(!CardFile(hash: "a", size: nil).isSmallEnoughToDownload)
    }
}
