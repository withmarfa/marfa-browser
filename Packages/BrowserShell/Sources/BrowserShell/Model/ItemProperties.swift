import BrowserCore
import BrowserDesign
import Foundation
import Marfa

/// The properties of an item that the panel shows: every field its type declares, in the catalog's order.
enum ItemProperties {
    /// Fields the panel leaves out: where the file is kept, and the text the server read from it.
    private static let hidden: Set<String> = ["blob_ref", "extracted_text"]

    /// The type's fields that the panel lists, without those a file's facts already show.
    private static func listed(_ properties: [TypeProperty], lineage: [String]) -> [TypeProperty] {
        let facts = ItemFileFacts.names(for: lineage)
        return properties.filter { !hidden.contains($0.name) && !facts.contains($0.name) }
    }

    /// The names of the fields to read for an item of `type`.
    static func names(for type: String, lineage: [String], in types: TypeNames) -> [String] {
        listed(types.entry(type)?.properties ?? [], lineage: lineage).map(\.name)
    }

    /// One row of the panel's properties: a property of the item's type, and what the item holds in it.
    struct Row: Identifiable, Hashable {
        /// The property's name, or its name and the entry's place for a list of entries.
        var id: String
        var property: TypeProperty
        /// The value in words, or `nil` where the item holds none.
        var text: String?
        /// A quiet word after the value, such as an email's label.
        var note: String?
        /// The value the item holds, or `nil` where it holds none.
        var value: JSONValue?
        /// What the value opens or composes, or `nil` where it is not an address.
        var link: URL?

        var name: String { property.name }
        var label: String { property.label }
        /// How the property is changed, or `nil` where the panel only shows it.
        var field: PropertyField? { property.change }
    }

    /// The panel's rows, in the order the type lists its fields.
    ///
    /// A field with no value has one row with no text, which the caller leaves out until the person asks for empty
    /// properties. A list of entries, such as emails, has a row for each entry and is only shown.
    static func rows(
        of properties: [TypeProperty], lineage: [String], values: JSONObject, now: Date = .now,
        calendar: Calendar = .current, locale: Locale = .current
    ) -> [Row] {
        var rows: [Row] = []
        for property in listed(properties, lineage: lineage) {
            let value = values[property.name]
            var found: [Row] = []
            switch value {
            case .array(let items)?:
                let entries = items.compactMap(\.object)
                if entries.isEmpty {
                    let words = items.compactMap {
                        text(of: $0, in: property, now: now, calendar: calendar, locale: locale)
                    }
                    if !words.isEmpty {
                        let joined = words.joined(separator: ", ")
                        found.append(Row(id: property.name, property: property, text: joined, value: value))
                    }
                }
                for (place, entry) in entries.enumerated() {
                    guard let row = entryRow(entry, of: property, place: place, value: value) else { continue }
                    found.append(row)
                }
            case .object(let entry)?:
                if let row = entryRow(entry, of: property, place: 0, value: value) { found.append(row) }
            case let value?:
                if let words = text(of: value, in: property, now: now, calendar: calendar, locale: locale) {
                    let link = value.string.flatMap { property.link?.url(for: $0) }
                    found.append(Row(id: property.name, property: property, text: words, value: value, link: link))
                }
            case nil:
                break
            }
            rows += found.isEmpty ? [Row(id: property.name, property: property)] : found
        }
        return rows
    }

    /// The row for one entry of a list, such as one email address, or `nil` where it holds nothing to read.
    private static func entryRow(
        _ entry: JSONObject, of property: TypeProperty, place: Int, value: JSONValue?
    ) -> Row? {
        let parts = entry.members.filter { $0.key != "label" }.compactMap { nonEmpty($0.value.string) }
        guard !parts.isEmpty else { return nil }
        let link = entry.members.lazy
            .compactMap { member in
                member.value.string.flatMap { address in property.entryLinks[member.key]?.url(for: address) }
            }
            .first
        return Row(
            id: "\(property.name)#\(place)", property: property, text: parts.joined(separator: ", "),
            note: nonEmpty(entry["label"]?.string), value: value, link: link)
    }

    /// The words for a value of `property`, such as the status word a status field holds.
    static func display(
        _ value: JSONValue?, of property: TypeProperty?, now: Date = .now, calendar: Calendar = .current,
        locale: Locale = .current
    ) -> String? {
        guard let value else { return nil }
        let words = property.flatMap { text(of: value, in: $0, now: now, calendar: calendar, locale: locale) }
        return words ?? nonEmpty(value.string) ?? (value.string == nil ? value.description : nil)
    }

    /// The words of one choice of the property `name`: a status word, a priority, or the choice made readable.
    static func choiceWords(_ choice: String, of name: String) -> String {
        switch name {
        case "status": statusWords(choice)
        case "priority": priorityWords(choice)
        default: choice.replacing("_", with: " ").localizedCapitalized
        }
    }

    private static func nonEmpty(_ text: String?) -> String? {
        guard let text, !text.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        return text
    }

    /// A single value in words, by the kind of the field that holds it.
    private static func text(
        of value: JSONValue, in property: TypeProperty, now: Date, calendar: Calendar, locale: Locale
    ) -> String? {
        switch value {
        case .string(let string):
            guard let raw = nonEmpty(string) else { return nil }
            switch property.change?.kind {
            case .date?, .dateTime?:
                guard let date = ItemDate.parse(raw, calendar: calendar) else { return raw }
                return date.hasTime
                    ? ItemFacts.when(date.date, now, calendar, locale) : ItemFacts.day(date.date, now, calendar, locale)
            case .url?: return raw.replacing(/^https?:\/\//, with: "").replacing(/\/$/, with: "")
            case .choice?: return choiceWords(raw, of: property.name)
            default:
                return property.name == "language"
                    ? locale.localizedString(forIdentifier: raw)?.localizedCapitalized ?? raw : raw
            }
        case .integer(let number): return number.formatted(.number.locale(locale).grouping(.never))
        case .number(let number): return number.formatted(.number.locale(locale).grouping(.never))
        case .bool(let flag): return flag ? Words.yes : Words.no
        case .null, .array, .object: return nil
        }
    }

    private static func statusWords(_ value: String) -> String {
        switch value {
        case "not_started": DesignWords.statusNotStarted.string
        case "in_progress": DesignWords.statusInProgress.string
        case "completed": DesignWords.statusCompleted.string
        case "canceled": DesignWords.statusCancelled.string
        default: value.replacing("_", with: " ").localizedCapitalized
        }
    }

    private static func priorityWords(_ value: String) -> String {
        switch value {
        case "low": ItemWords.low
        case "medium": ItemWords.medium
        case "high": ItemWords.high
        case "urgent": ItemWords.urgent
        default: value.localizedCapitalized
        }
    }
}
