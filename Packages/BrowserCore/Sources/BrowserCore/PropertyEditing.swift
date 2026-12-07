import Foundation
import Marfa

/// One word a choice field takes: an `enum` value or a `status` word.
public struct PropertyChoice: Hashable, Sendable, Identifiable {
    /// The value Marfa stores.
    public var value: String
    public var id: String { value }

    public init(value: String) {
        self.value = value
    }
}

/// What a field's own kind makes of the control that changes it.
public enum PropertyKind: Hashable, Sendable {
    /// Words, by a text field.
    case text
    /// A number, by a text field that takes digits. `isWhole` is an `integer` field.
    case number(isWhole: Bool)
    /// A day, by the Mac's date field.
    case date
    /// A day and a time, by the Mac's date field with its time. A value that is a day stays a day until a time is added.
    case dateTime
    /// One of the field's words, by a pop-up.
    case choice([PropertyChoice])
    /// Yes or no, by a switch.
    case boolean
    /// An address on the web, by a text field.
    case url
    /// An email address, by a text field.
    case email

    /// Whether the control is a text field, whose typing is kept until it is saved.
    public var isTyped: Bool {
        switch self {
        case .text, .number, .url, .email: true
        case .date, .dateTime, .choice, .boolean: false
        }
    }

    /// The kind that changes a field of the type catalogue, or `nil` for a field the panel does not change: a list, an
    /// object, a thumbnail or a kind this app does not know.
    public init?(_ field: TypeField) {
        let format = field.definition["format"]?.string
        switch field.type {
        case "string":
            switch format {
            case "url": self = .url
            case "email": self = .email
            case "date": self = .date
            case "currency", nil, "bcp47", "iso3166", "phone": self = .text
            default: return nil
            }
        case "number": self = .number(isWhole: false)
        case "integer": self = .number(isWhole: true)
        case "boolean": self = .boolean
        case "url": self = .url
        case "email": self = .email
        case "date": self = .date
        case "datetime": self = .dateTime
        case "enum":
            let words = (field.definition["enum_values"]?.array ?? []).compactMap(\.string)
            guard !words.isEmpty else { return nil }
            self = .choice(words.map(PropertyChoice.init))
        case "status":
            let words = (field.definition["status_values"]?.array ?? []).compactMap { $0.object?["value"]?.string }
            guard !words.isEmpty else { return nil }
            self = .choice(words.map(PropertyChoice.init))
        default: return nil
        }
    }
}

/// A property of an item's type that the panel can change.
public struct PropertyField: Hashable, Sendable {
    public var name: String
    public var kind: PropertyKind
    /// Whether every item of the type must hold a value, so the value cannot be cleared.
    public var required: Bool

    public init(name: String, kind: PropertyKind, required: Bool = false) {
        self.name = name
        self.kind = kind
        self.required = required
    }

    /// The property the panel can change for a field of the type catalogue, or `nil` where it cannot.
    public init?(_ field: TypeField) {
        guard let kind = PropertyKind(field) else { return nil }
        self.init(name: field.name, kind: kind, required: field.required)
    }
}

/// What a person has typed or chosen in a property's control.
public enum PropertyEntry: Hashable, Sendable {
    case text(String)
    /// A date with its time.
    case date(Date)
    /// A day, with no time.
    case day(Date)
    case flag(Bool)

    /// Whether the entry is a date that carries its time, or `nil` where it is not a date.
    public var hasTime: Bool? {
        switch self {
        case .date: true
        case .day: false
        case .text, .flag: nil
        }
    }

    /// The same date with its time, or as a day with none; any other entry as it is.
    public func withTime(_ on: Bool) -> PropertyEntry {
        switch self {
        case .date(let date), .day(let date): on ? .date(date) : .day(date)
        case .text, .flag: self
        }
    }
}

/// Why what was typed cannot be a value of the field.
public enum PropertyEntryProblem: Error, Hashable, Sendable {
    case notANumber
    case notWhole
    case notAnAddress
    case notAnEmail
}

extension PropertyKind {
    /// What the control starts with for the value the item holds now.
    public func entry(
        for value: JSONValue?, now: Date = .now, calendar: Calendar = .current, locale: Locale = .current
    ) -> PropertyEntry {
        switch self {
        case .text, .url, .email: return .text(value?.string ?? "")
        case .number:
            switch value {
            case .integer(let whole)?: return .text(whole.formatted(.number.locale(locale).grouping(.never)))
            case .number(let number)?: return .text(number.formatted(.number.locale(locale).grouping(.never)))
            default: return .text("")
            }
        case .date:
            return .day(value?.string.flatMap { ItemDate.parse($0, calendar: calendar)?.date } ?? now)
        case .dateTime:
            // A date-and-time field can hold a day, which stays a day until the person adds a time.
            guard let read = value?.string.flatMap({ ItemDate.parse($0, calendar: calendar) }) else {
                return .date(now)
            }
            return read.hasTime ? .date(read.date) : .day(read.date)
        case .choice: return .text(value?.string ?? "")
        case .boolean: return .flag(value?.bool ?? false)
        }
    }

    /// The value Marfa stores for what was entered, or `nil` where it clears the property.
    ///
    /// Text is kept as it was typed, so a value is never trimmed or changed into another. An entry of only spaces or
    /// nothing clears the property.
    public func value(
        for entry: PropertyEntry, calendar: Calendar = .current, locale: Locale = .current
    ) throws(PropertyEntryProblem) -> JSONValue? {
        switch (self, entry) {
        case (.text, .text(let text)): return Self.isBlank(text) ? nil : .string(text)
        case (.url, .text(let text)):
            guard !Self.isBlank(text) else { return nil }
            let address = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let url = URL(string: address), url.scheme?.isEmpty == false, url.host()?.isEmpty == false else {
                throw .notAnAddress
            }
            return .string(address)
        case (.email, .text(let text)):
            guard !Self.isBlank(text) else { return nil }
            let address = text.trimmingCharacters(in: .whitespacesAndNewlines)
            let parts = address.split(separator: "@", omittingEmptySubsequences: false)
            guard parts.count == 2, !parts[0].isEmpty, parts[1].contains("."), !address.contains(" ") else {
                throw .notAnEmail
            }
            return .string(address)
        case (.number(let isWhole), .text(let text)):
            guard !Self.isBlank(text) else { return nil }
            let style = FloatingPointFormatStyle<Double>.number.locale(locale)
            guard let number = try? style.parseStrategy.parse(text.trimmingCharacters(in: .whitespaces)),
                number.isFinite
            else { throw .notANumber }
            if number.rounded() == number, abs(number) <= 9_007_199_254_740_991 { return .integer(Int64(number)) }
            if isWhole { throw .notWhole }
            return .number(number)
        case (.date, .date(let date)), (.date, .day(let date)), (.dateTime, .day(let date)):
            return .string(ItemDate.day(date, calendar: calendar))
        case (.dateTime, .date(let date)): return .string(ItemDate.instant(date))
        case (.choice, .text(let word)): return word.isEmpty ? nil : .string(word)
        case (.boolean, .flag(let flag)): return .bool(flag)
        default: return nil
        }
    }

    private static func isBlank(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

/// What became of a change to one property.
public enum PropertyWrite: Hashable, Sendable {
    /// The change is saved, or queued with the others to be sent.
    case saved
    /// The item has moved on since the property was opened, so nothing was written.
    ///
    /// `value` is what the item holds now, `nil` where the property has none, and `version` is the version to write at
    /// to replace it.
    case newer(value: JSONValue?, version: Int64)
    /// Marfa or the copy refused the change. `reason` is in words to show the person, and nothing was written.
    case refused(reason: String)
}

/// Changes one property of an item.
///
/// It writes the one property, at the version the person read, and never the item whole, so the item's other
/// properties and its text are left as they are.
@MainActor
public protocol ItemPropertyEditing: AnyObject, Sendable {
    /// Sets the property `name` of an item to `value`, or clears it where `value` is `nil`.
    ///
    /// - Parameter version: The version of the item the person read the property at. A later version is not written
    ///   over: the answer is ``PropertyWrite/newer(value:version:)``.
    func setProperty(_ name: String, to value: JSONValue?, of itemID: String, readAt version: Int64) async
        -> PropertyWrite
}
