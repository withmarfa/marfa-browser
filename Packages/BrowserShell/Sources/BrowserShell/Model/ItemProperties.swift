import BrowserDesign
import Foundation
import Marfa

/// The properties of an item that the panel shows, by the item's type.
///
/// It reads only what the type's own fields hold, and shows a field only when the item has a value for it.
enum ItemProperties {
    /// How a field's value is written.
    private enum Form: Sendable {
        case text
        case date
        case status
        case priority
        case address
        case language
        case emails
        case phones
        case postalAddresses
    }

    private struct Field: Sendable {
        let name: String
        let label: @Sendable () -> String
        let form: Form
    }

    private static let task: [Field] = [
        Field(name: "status", label: { ItemWords.status }, form: .status),
        Field(name: "due_at", label: { ItemWords.due }, form: .date),
        Field(name: "priority", label: { ItemWords.priority }, form: .priority),
        Field(name: "starts_at", label: { ItemWords.starts }, form: .date),
        Field(name: "completed_at", label: { ItemWords.completed }, form: .date),
        Field(name: "place", label: { ItemWords.place }, form: .text),
    ]

    private static let bookmark: [Field] = [
        Field(name: "url", label: { ItemWords.address }, form: .address),
        Field(name: "description", label: { ItemWords.summary }, form: .text),
        Field(name: "author", label: { ItemWords.author }, form: .text),
        Field(name: "published_at", label: { ItemWords.published }, form: .date),
        Field(name: "language", label: { ItemWords.language }, form: .language),
    ]

    private static let person: [Field] = [
        Field(name: "given_name", label: { ItemWords.givenName }, form: .text),
        Field(name: "family_name", label: { ItemWords.familyName }, form: .text),
        Field(name: "nickname", label: { ItemWords.nickname }, form: .text),
        Field(name: "organization", label: { ItemWords.organization }, form: .text),
        Field(name: "job_title", label: { ItemWords.jobTitle }, form: .text),
        Field(name: "department", label: { ItemWords.department }, form: .text),
        Field(name: "birthday", label: { ItemWords.birthday }, form: .date),
        Field(name: "pronouns", label: { ItemWords.pronouns }, form: .text),
    ]

    private static let entity: [Field] = [
        Field(name: "url", label: { ItemWords.website }, form: .address),
        Field(name: "legal_name", label: { ItemWords.legalName }, form: .text),
        Field(name: "emails", label: { ItemWords.email }, form: .emails),
        Field(name: "phones", label: { ItemWords.phone }, form: .phones),
        Field(name: "addresses", label: { ItemWords.address }, form: .postalAddresses),
        Field(name: "founded", label: { ItemWords.founded }, form: .date),
    ]

    private static func fields(for lineage: [String]) -> [Field] {
        var fields: [Field] = []
        if lineage.contains("core.task") { fields += task }
        if lineage.contains("core.bookmark") { fields += bookmark }
        if lineage.contains("core.entity.person") { fields += person }
        if lineage.contains("core.entity") { fields += entity }
        return fields
    }

    /// The names of the fields to read for an item of the type `lineage` names, which is the type and those above it.
    static func names(for lineage: [String]) -> [String] {
        var names: [String] = []
        for field in fields(for: lineage) where !names.contains(field.name) { names.append(field.name) }
        return names
    }

    /// Whether the type has properties of its own to show.
    static func hasFields(for lineage: [String]) -> Bool { !fields(for: lineage).isEmpty }

    /// The facts for the values in `properties`, in the order the type lists its fields.
    static func facts(
        for lineage: [String], properties: JSONObject, now: Date = .now, calendar: Calendar = .current,
        locale: Locale = .current
    ) -> [ItemFact] {
        var facts: [ItemFact] = []
        for field in fields(for: lineage) {
            guard let value = properties[field.name] else { continue }
            let label = field.label()
            switch field.form {
            case .emails, .phones:
                for entry in entries(value) {
                    guard let text = entry["value"]?.string, !text.isEmpty else { continue }
                    facts.append(ItemFact(label: label, value: text, note: nonEmpty(entry["label"]?.string)))
                }
            case .postalAddresses:
                for entry in entries(value) {
                    let lines = ["street_address", "locality", "region", "postal_code", "country"]
                        .compactMap { nonEmpty(entry[$0]?.string) }
                    if !lines.isEmpty {
                        facts.append(
                            ItemFact(
                                label: label, value: lines.joined(separator: ", "),
                                note: nonEmpty(entry["label"]?.string)))
                    }
                }
            default:
                if let text = text(of: value, as: field.form, now: now, calendar: calendar, locale: locale) {
                    facts.append(ItemFact(label: label, value: text))
                }
            }
        }
        return facts
    }

    private static func entries(_ value: JSONValue) -> [JSONObject] {
        (value.array ?? []).compactMap(\.object)
    }

    private static func nonEmpty(_ text: String?) -> String? {
        guard let text, !text.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        return text
    }

    private static func text(of value: JSONValue, as form: Form, now: Date, calendar: Calendar, locale: Locale)
        -> String?
    {
        guard let raw = nonEmpty(value.string) else { return nil }
        switch form {
        case .text, .emails, .phones, .postalAddresses: return raw
        case .status: return statusWords(raw)
        case .priority: return priorityWords(raw)
        case .address: return raw.replacing(/^https?:\/\//, with: "").replacing(/\/$/, with: "")
        case .language: return locale.localizedString(forIdentifier: raw)?.localizedCapitalized ?? raw
        case .date:
            guard let date = ItemDate.parse(raw, calendar: calendar) else { return raw }
            return date.hasTime
                ? ItemFacts.when(date.date, now, calendar, locale) : ItemFacts.day(date.date, now, calendar, locale)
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
