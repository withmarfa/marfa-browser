import Foundation
import Marfa
import Testing

@testable import BrowserCore

struct PropertyEditingTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        return calendar
    }
    private let locale = Locale(identifier: "en_GB")

    private func field(_ type: String, format: String? = nil, required: Bool = false, extra: JSONObject = [:])
        -> TypeField
    {
        var definition = extra
        if let format { definition["format"] = .string(format) }
        return TypeField(name: "f", type: type, required: required, declaredBy: "core.item", definition: definition)
    }

    private func value(_ kind: PropertyKind, _ entry: PropertyEntry) throws(PropertyEntryProblem) -> JSONValue? {
        try kind.value(for: entry, calendar: calendar, locale: locale)
    }

    // MARK: Links

    @Test func onlyOneAddressMakesAMailLink() {
        #expect(PropertyLink.email.url(for: "ana@example.com")?.absoluteString == "mailto:ana@example.com")
        let notOne = [
            "foo", "javascript:alert(1)", "a@b.co,c@d.e", "a@b.co;c@d.e", "a b@c.d", "a@@b.co", "@b.co", "a@b",
        ]
        for text in notOne { #expect(PropertyLink.email.url(for: text) == nil, "\(text)") }
    }

    // MARK: Which control

    @Test func eachFieldTypeGetsItsControl() {
        #expect(PropertyKind(field("string")) == .text)
        #expect(PropertyKind(field("string", format: "url")) == .url)
        #expect(PropertyKind(field("string", format: "email")) == .email)
        #expect(PropertyKind(field("string", format: "date")) == .date)
        #expect(PropertyKind(field("number")) == .number(isWhole: false))
        #expect(PropertyKind(field("integer")) == .number(isWhole: true))
        #expect(PropertyKind(field("boolean")) == .boolean)
        #expect(PropertyKind(field("url")) == .url)
        #expect(PropertyKind(field("email")) == .email)
        #expect(PropertyKind(field("date")) == .date)
        #expect(PropertyKind(field("datetime")) == .dateTime)
    }

    @Test func aChoiceFieldOffersItsWords() {
        let words: JSONValue = .array([.string("low"), .string("high")])
        #expect(
            PropertyKind(field("enum", extra: ["enum_values": words]))
                == .choice([PropertyChoice(value: "low"), PropertyChoice(value: "high")]))
        let status: JSONValue = .array([.object(["value": .string("open")]), .object(["value": .string("done")])])
        #expect(
            PropertyKind(field("status", extra: ["status_values": status]))
                == .choice([PropertyChoice(value: "open"), PropertyChoice(value: "done")]))
    }

    @Test func aFieldThePanelCannotChangeHasNoControl() {
        #expect(PropertyKind(field("array")) == nil)
        #expect(PropertyKind(field("object")) == nil)
        #expect(PropertyKind(field("thumbnail")) == nil)
        #expect(PropertyKind(field("enum")) == nil)
    }

    @Test func aRequiredFieldIsMarkedRequired() {
        #expect(PropertyField(field("string", required: true))?.required == true)
        #expect(PropertyField(field("string"))?.required == false)
    }

    // MARK: Value of what was entered

    @Test func anEmptyTimeStartsAtTheMinuteItIsSet() {
        let now = Date(timeIntervalSince1970: 1_796_896_812.858)
        let entry = PropertyKind.dateTime.entry(for: nil, now: now, calendar: Calendar(identifier: .gregorian))
        #expect(entry == .date(Date(timeIntervalSince1970: 1_796_896_800)), "No seconds the control cannot show.")
    }

    @Test func textIsKeptAsTyped() throws {
        #expect(try value(.text, .text("  Monstera  ")) == .string("  Monstera  "))
    }

    @Test func blankTextClearsTheProperty() throws {
        #expect(try value(.text, .text("   ")) == nil)
        #expect(try value(.number(isWhole: false), .text("")) == nil)
        #expect(try value(.choice([]), .text("")) == nil)
    }

    @Test func aWholeNumberIsAnInteger() throws {
        #expect(try value(.number(isWhole: true), .text("24")) == .integer(24))
        #expect(try value(.number(isWhole: false), .text("24")) == .integer(24))
    }

    @Test func aFractionIsRefusedForAWholeFieldAndKeptForAnother() throws {
        #expect(try value(.number(isWhole: false), .text("2.5")) == .number(2.5))
        #expect(throws: PropertyEntryProblem.notWhole) { try value(.number(isWhole: true), .text("2.5")) }
    }

    @Test func wordsAreNotANumber() {
        #expect(throws: PropertyEntryProblem.notANumber) { try value(.number(isWhole: false), .text("many")) }
    }

    @Test func anAddressNeedsASchemeAndAHost() throws {
        #expect(try value(.url, .text("https://example.com/a")) == .string("https://example.com/a"))
        #expect(throws: PropertyEntryProblem.notAnAddress) { try value(.url, .text("example")) }
    }

    @Test func anEmailNeedsAnAtAndADot() throws {
        #expect(try value(.email, .text("a@b.co")) == .string("a@b.co"))
        #expect(throws: PropertyEntryProblem.notAnEmail) { try value(.email, .text("a@b")) }
        #expect(throws: PropertyEntryProblem.notAnEmail) { try value(.email, .text("a b@c.de")) }
    }

    @Test func aDateIsADayAndADateTimeIsAnInstant() throws {
        let date = Date(timeIntervalSince1970: 1_780_000_000)
        let day = try value(.date, .day(date))
        #expect(day?.string?.count == 10)
        #expect(try value(.dateTime, .day(date))?.string?.count == 10)
        let instant = try value(.dateTime, .date(date))
        #expect(instant?.string?.hasSuffix("Z") == true)
    }

    /// A date-and-time field holding a day stays a day: moving it a day writes the next day, not an instant.
    @Test func aDayInADateTimeFieldIsWrittenAsADay() throws {
        var newYork = Calendar(identifier: .gregorian)
        newYork.timeZone = TimeZone(identifier: "America/New_York") ?? .gmt
        let start = PropertyKind.dateTime.entry(for: .string("2026-12-10"), calendar: newYork, locale: locale)
        guard case .day(let day) = start else {
            Issue.record("A day did not open as a day: \(start)")
            return
        }
        let next = try #require(newYork.date(byAdding: .day, value: 1, to: day))
        let written = try PropertyKind.dateTime.value(for: .day(next), calendar: newYork, locale: locale)
        #expect(written == .string("2026-12-11"))
    }

    @Test func aSwitchIsABoolean() throws {
        #expect(try value(.boolean, .flag(true)) == .bool(true))
        #expect(try value(.boolean, .flag(false)) == .bool(false))
    }

    // MARK: Starting value

    @Test func theControlStartsWithWhatTheItemHolds() {
        func entry(_ kind: PropertyKind, _ value: JSONValue?) -> PropertyEntry {
            kind.entry(for: value, calendar: calendar, locale: locale)
        }
        #expect(entry(.text, .string("Lisbon")) == .text("Lisbon"))
        #expect(entry(.text, nil) == .text(""))
        #expect(entry(.number(isWhole: true), .integer(1200)) == .text("1200"))
        #expect(entry(.boolean, .bool(true)) == .flag(true))
        #expect(entry(.boolean, nil) == .flag(false))
        #expect(entry(.choice([]), .string("high")) == .text("high"))
        #expect(entry(.dateTime, .string("2026-12-10T09:30:00Z")).hasTime == true)
        #expect(entry(.dateTime, .string("2026-12-10")).hasTime == false)
        #expect(entry(.date, .string("2026-12-10")).hasTime == false)
        #expect(entry(.dateTime, .string("2026-12-10")).withTime(true).hasTime == true)
    }
}
