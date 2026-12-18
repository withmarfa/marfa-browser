import BrowserCore
import Foundation
import Marfa
import Testing

@testable import MarfaConnection

struct CardTextTests {
    @Test func headingsParagraphsAndListItemsKeepTheirOrderAndLineBreaks() {
        let text = """
            # Weekend in Porto

            Flights booked for Friday.
            Hotel near the river.

            ## Packing
            - [ ] Passport
            - [x] Charger
            1. Book the tram
            """
        #expect(
            CardText.blocks(of: text) == [
                CardBlock(.heading, "Weekend in Porto"),
                CardBlock(.paragraph, "Flights booked for Friday.\nHotel near the river."),
                CardBlock(.heading, "Packing"),
                CardBlock(.listItem, "Passport"),
                CardBlock(.listItem, "Charger"),
                CardBlock(.listItem, "Book the tram"),
            ])
    }

    @Test func characterReferencesShowAsTheirCharacters() {
        let text = """
            # &#x20;Tiles next week
            Fish &amp; chips &lt;3, caf&#233; at 9&nbsp;am; &unknown; and &#0; stay
            """
        #expect(
            CardText.blocks(of: text) == [
                CardBlock(.heading, "Tiles next week"),
                CardBlock(.paragraph, "Fish & chips <3, caf\u{E9} at 9 am; &unknown; and &#0; stay"),
            ])
    }

    @Test func linksPicturesTagsAndMarkupLeaveOnlyTheirWords() {
        let text =
            "**Read** [the guide](https://example.com/guide) and [[Trip plan|the plan]], ![map](map.png) "
            + "with `code`, _care_ and ~~haste~~ #travel <b>now</b> https://example.com \\*kept\\*"
        #expect(
            CardText.blocks(of: text) == [
                CardBlock(.paragraph, "Read the guide and the plan, with code, care and haste travel now *kept*")
            ])
    }

    @Test func quotesFencesRulesAndTablesShowTheirWordsWithoutTheirMarks() {
        let text = """
            > Said in a meeting
            ---
            ```swift
            let a = 1
            ```
            | Day | Plan |
            | --- | :---: |
            | Fri | Fly |
            """
        #expect(
            CardText.blocks(of: text) == [
                CardBlock(.paragraph, "Said in a meeting"),
                CardBlock(.paragraph, "let a = 1"),
                CardBlock(.paragraph, "Day  Plan\nFri  Fly"),
            ])
    }

    @Test func anUnderlinedLineIsAHeadingAndCarriageReturnsEndLines() {
        #expect(
            CardText.blocks(of: "Title\r\n===\r\nBody") == [
                CardBlock(.heading, "Title"), CardBlock(.paragraph, "Body"),
            ])
    }

    @Test func aLineOfDashesUnderAParagraphMakesItAHeading() {
        #expect(
            CardText.blocks(of: "Title\n---\nBody") == [CardBlock(.heading, "Title"), CardBlock(.paragraph, "Body")])
        #expect(
            CardText.blocks(of: "Text\n\n---\nMore\n- - -\nEnd") == [
                CardBlock(.paragraph, "Text"), CardBlock(.paragraph, "More"), CardBlock(.paragraph, "End"),
            ])
        #expect(CardText.blocks(of: "> Said\n> ---") == [CardBlock(.heading, "Said")])
        #expect(CardText.blocks(of: "Said\n> ---") == [CardBlock(.paragraph, "Said")])
    }

    @Test func aLongTextIsReadOnlyFromItsStartAndHeldShort() {
        let line = String(repeating: "word ", count: 30)
        let text = Array(repeating: line, count: 1_000).joined(separator: "\n\n")
        let blocks = CardText.blocks(of: text)
        #expect(blocks.count <= CardText.blockLimit)
        #expect(blocks.map(\.text.count).reduce(0, +) <= CardText.shownLimit + line.count)
        #expect(!blocks.isEmpty)
    }

    @Test func textOfOnlyMarksShowsNothing() {
        #expect(CardText.blocks(of: "---\n\n![](a.png)\n").isEmpty)
        #expect(CardText.blocks(of: "").isEmpty)
    }
}

struct CardContentTests {
    private static let task = ItemType(
        id: "core.task",
        fields: [
            TypeField(
                name: "status", type: "status", declaredBy: "core.task",
                definition: [
                    "status_values": [
                        ["value": "todo", "group": "not_started"], ["value": "doing", "group": "in_progress"],
                        ["value": "done", "group": "completed"],
                    ]
                ])
        ])

    private static func item(_ type: String, _ properties: JSONObject, body: String? = nil) -> Item {
        Item(
            id: "a", type: type, properties: properties, state: .active, tier: .library, version: 1,
            schemaVersion: 1, source: "marfa", sourceId: nil, occurredAt: "2026-01-01T00:00:00Z",
            createdAt: "2026-01-01T00:00:00Z", updatedAt: "2026-01-01T00:00:00Z", tags: [], body: body)
    }

    private static var london: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London") ?? .gmt
        return calendar
    }

    private static var newYork: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York") ?? .gmt
        return calendar
    }

    @Test func aTaskCarriesItsWordGroupAndDays() throws {
        let card = RowDetails.card(
            of: Self.item("core.task", ["status": "doing", "due_at": "2027-01-09"], body: "Pack"), type: Self.task,
            calendar: Self.london)
        let status = try #require(card.status)
        #expect(status.word == "doing")
        #expect(status.group == .inProgress)
        #expect(
            status.due == CardDue(date: try #require(ItemDate.parse("2027-01-09T00:00:00Z")?.date), precision: .day))
        #expect(status.completed == nil)
        // The text is cleaned apart, after the rest of the card.
        #expect(card.text == nil)
        #expect(RowDetails.card(of: Self.item("core.task", ["status": "doing"]), type: Self.task).text == [])
    }

    private static func due(_ properties: JSONObject, in calendar: Calendar) -> CardDue? {
        RowDetails.due(of: item("core.task", properties), calendar: calendar)
    }

    private static func startOfDay(_ text: String, in calendar: Calendar) throws -> Date {
        try #require(ItemDate.parse(text, calendar: calendar)?.date)
    }

    @Test func aDueDateKnownToTheDayIsThatDayWhereTheTaskIs() throws {
        let midnight = Self.due(["due_at": "2027-01-06T00:00:00Z", "precision": "day"], in: Self.newYork)
        #expect(midnight == CardDue(date: try Self.startOfDay("2027-01-06", in: Self.newYork), precision: .day))
        let tokyo = Self.due(
            ["due_at": "2027-01-06T20:00:00Z", "precision": "day", "timezone": "Asia/Tokyo"], in: Self.newYork)
        #expect(tokyo == CardDue(date: try Self.startOfDay("2027-01-07", in: Self.newYork), precision: .day))
        #expect(Self.due(["due_at": "2027-01-06T10:00:00Z"], in: Self.newYork)?.precision == .time)
    }

    @Test func aDueDateKnownToTheMonthOrYearStartsThatMonthOrYear() throws {
        let month = Self.due(["due_at": "2027-03-15", "precision": "month"], in: Self.newYork)
        #expect(month == CardDue(date: try Self.startOfDay("2027-03-01", in: Self.newYork), precision: .month))
        let year = Self.due(["due_at": "2027-03-15T12:00:00Z", "precision": "year"], in: Self.newYork)
        #expect(year == CardDue(date: try Self.startOfDay("2027-01-01", in: Self.newYork), precision: .year))
    }

    @Test func aWordTheTypeDoesNotDeclareGivesNoStatus() {
        let card = RowDetails.card(of: Self.item("core.task", ["status": "someday"]), type: Self.task)
        #expect(card.status == nil)
        #expect(RowDetails.card(of: Self.item("core.task", ["status": "todo"]), type: nil).status == nil)
    }

    @Test func anEventStartsAtItsTimeOrOnItsDay() throws {
        let timed = RowDetails.card(
            of: Self.item("core.event", ["starts_at": "2027-01-06T10:30:00Z"]), type: nil, calendar: Self.london)
        #expect(try #require(timed.start).hasTime)
        #expect(timed.start?.date == ItemDate.parse("2027-01-06T10:30:00Z")?.date)

        let wholeDay = RowDetails.card(
            of: Self.item("core.event", ["starts_at": "2027-01-06T10:30:00Z", "all_day": true]), type: nil,
            calendar: Self.london)
        #expect(try #require(wholeDay.start).hasTime == false)

        let dayOnly = RowDetails.card(
            of: Self.item("core.event", ["starts_at": "2027-01-06T10:30:00Z", "precision": "day"]), type: nil,
            calendar: Self.london)
        #expect(try #require(dayOnly.start).hasTime == false)
    }

    @Test func anEventKnownToTheDayStartsOnThatDayInItsZone() throws {
        func start(_ properties: JSONObject) -> CardStart? {
            RowDetails.card(of: Self.item("core.event", properties), type: nil, calendar: Self.newYork).start
        }
        let utc = start(["starts_at": "2027-01-06T00:00:00Z", "precision": "day"])
        #expect(utc == CardStart(date: try Self.startOfDay("2027-01-06", in: Self.newYork), hasTime: false))
        let tokyo = start(["starts_at": "2027-01-06T20:00:00Z", "precision": "day", "timezone": "Asia/Tokyo"])
        #expect(tokyo == CardStart(date: try Self.startOfDay("2027-01-07", in: Self.newYork), hasTime: false))
    }

    @Test func anEventKnownOnlyToItsMonthHasNoDay() {
        let card = RowDetails.card(
            of: Self.item("core.event", ["starts_at": "2027-01-01", "precision": "month"]), type: nil)
        #expect(card.start == nil)
    }

    @Test func durationAndFileKindAreRead() {
        let card = RowDetails.card(
            of: Self.item("core.audio", ["duration": 192, "mime_type": "audio/mpeg"]), type: nil)
        #expect(card.duration == 192)
        #expect(card.mimeType == "audio/mpeg")
    }
}
