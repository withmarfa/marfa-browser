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
    private static let trip = ItemType(id: "user.trip", label: "Trip", parent: RowDetails.collectionType)

    private static func link(
        _ member: String, to collection: String = "c", position: Double? = nil, added: String = "2026-01-01T00:00:00Z"
    ) -> Edge {
        var edge = ReadFixtures.edge("l-\(member)-\(collection)", member, collection, MarfaShellBackend.inCollection)
        edge.properties = position.map { ["position": .number($0)] } ?? [:]
        edge.createdAt = added
        return edge
    }

    private static func collection(_ id: String, type: String = RowDetails.collectionType) -> Item {
        var item = Fixtures.item(id, title: id)
        item.type = type
        return item
    }

    private static func details(_ items: [Item], _ edges: [Edge]) -> RowDetails {
        let fake = WorkingCopy.fake(items: items, edges: edges, itemTypes: [Fixtures.note, collection, trip])
        return RowDetails(copy: fake.copy, sources: SourceNames(load: nil))
    }

    private static func member(of row: ItemRow) -> String? {
        if case .first(let member) = row.card?.member { member.id } else { nil }
    }

    @Test func whatACardReadsMoreOfFollowsItsTypesLineage() {
        #expect(RowDetails.more(of: ["user.trip", RowDetails.collectionType]) == .member)
        #expect(RowDetails.more(of: ["core.conversation"]) == .messages)
        #expect(RowDetails.more(of: ["user.budget", "core.table"]) == .table)
        #expect(RowDetails.more(of: ["core.note"]) == nil)
    }

    @Test func membersGoInTheOrderOfTheirPositionThenTheMostRecentlyAdded() {
        let links = [
            Self.link("late", added: "2026-03-01T00:00:00Z"),
            Self.link("second", position: 2, added: "2026-01-01T00:00:00Z"),
            Self.link("early", added: "2026-02-01T00:00:00Z"),
            Self.link("first", position: 1, added: "2026-01-02T00:00:00Z"),
        ]
        #expect(RowDetails.memberOrder(links) == ["first", "second", "late", "early"])
    }

    @Test func aCollectionsCardShowsItsFirstMemberThatIsNotACollectionOfAnyKind() async throws {
        let trip = Self.collection("c")
        let details = Self.details(
            [trip, Self.collection("n"), Self.collection("t", type: "user.trip"), Fixtures.item("p", title: "Photo")],
            [Self.link("n", position: 1), Self.link("t", position: 2), Self.link("p", position: 3)])
        #expect(await eventually { Self.member(of: details.row(for: trip)) == "p" })
    }

    @Test func aCollectionInItselfIsNotItsOwnMember() async throws {
        let trip = Self.collection("c", type: "user.trip")
        let details = Self.details(
            [trip, Fixtures.item("p", title: "Photo")], [Self.link("c", position: 1), Self.link("p", position: 2)])
        #expect(await eventually { Self.member(of: details.row(for: trip)) == "p" })
    }

    @Test func twoCollectionsInEachOtherHaveNoMember() async throws {
        let one = Self.collection("c", type: "user.trip")
        let other = Self.collection("d", type: "user.trip")
        let details = Self.details([one, other], [Self.link("d", to: "c"), Self.link("c", to: "d")])
        #expect(
            await eventually {
                details.row(for: one).card?.member == CardMember.none
                    && details.row(for: other).card?.member == CardMember.none
            })
    }

    @Test func aMembersOwnMemberIsNeverFollowed() async throws {
        let trip = Self.collection("c")
        let details = Self.details([trip, Fixtures.item("p", title: "Photo")], [Self.link("p")])
        #expect(await eventually { Self.member(of: details.row(for: trip)) == "p" })
        #expect(details.row(for: trip, isMember: true).card?.member == nil)
    }

    @Test func aCollectionWithNoMembersReadsAsHavingNone() async throws {
        let trip = Self.collection("c")
        let details = Self.details([trip], [])
        #expect(await eventually { details.row(for: trip).card?.member == CardMember.none })
    }

    @Test func anEmptyCollectionKeepsShowingItHasNoneWhileItsLinksAreReadAgain() async throws {
        let trip = Self.collection("c")
        let details = Self.details([trip], [])
        #expect(await eventually { details.row(for: trip).card?.member == CardMember.none })
        let readBefore = details.itemsRead
        details.edgesChanged()
        var shown: [CardMember?] = []
        var looksAfterReading = 0
        #expect(
            await eventually {
                shown.append(details.row(for: trip).card?.member)
                if details.itemsRead > readBefore { looksAfterReading += 1 }
                return looksAfterReading >= 10
            })
        #expect(!shown.contains(.unread))
        #expect(shown.last == CardMember.none)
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
