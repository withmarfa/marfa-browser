import BrowserCore
import BrowserDesign
import Foundation
import UniformTypeIdentifiers

/// Which page an item gets: the standard page with its text, or a viewer for the file it holds.
enum ItemPageKind: Hashable {
    /// The title and text in the editor. A note, a bookmark, a task, a person, a company and any type with no page of
    /// its own.
    case standard
    case picture
    case pdf
    case webPage
    case audio
    case video
    /// The messages of a conversation, in place of the editor.
    case conversation

    /// The page a type gets from its identifier and the types above it.
    ///
    /// A file the type alone cannot place, such as a PDF, is a ``standard`` page until ``refined(by:)`` reads what the
    /// file is.
    static func of(type id: String, in types: TypeNames) -> ItemPageKind {
        for candidate in lineage(of: id, in: types) {
            switch candidate {
            case "core.file.image": return .picture
            case "core.file.webpage": return .webPage
            case "core.file.audio": return .audio
            case "core.file.video": return .video
            case "core.conversation": return .conversation
            default: continue
            }
        }
        return .standard
    }

    /// Whether the item holds a file that may need ``refined(by:)``.
    static func holdsFile(type id: String, in types: TypeNames) -> Bool {
        lineage(of: id, in: types).contains { types.isFile($0) || $0 == "core.file" }
    }

    /// The page for a file of this content type, for a file the type did not place.
    func refined(by contentType: UTType?) -> ItemPageKind {
        guard self == .standard, let contentType else { return self }
        if contentType.conforms(to: .pdf) { return .pdf }
        if contentType.conforms(to: .image) { return .picture }
        if contentType.conforms(to: .html) { return .webPage }
        if contentType.conforms(to: .audio) { return .audio }
        if contentType.conforms(to: .audiovisualContent) { return .video }
        return self
    }

    /// Whether the page shows the item's file in place of the editor.
    var isViewer: Bool { self != .standard && self != .conversation }

    /// The type, then the types above it, nearest first.
    static func lineage(of id: String, in types: TypeNames) -> [String] {
        var chain = [id]
        var next = types.entry(id)?.parent
        while let parent = next, !chain.contains(parent) {
            chain.append(parent)
            next = types.entry(parent)?.parent
        }
        var parts = id.split(separator: ".")
        while parts.count > 2 {
            parts.removeLast()
            let parent = parts.joined(separator: ".")
            if !chain.contains(parent) { chain.append(parent) }
        }
        return chain
    }
}

/// What the item bar and the panel say about an item's type.
struct ItemTypeLook: Equatable {
    var name: String
    var icon: String?
    var family: TypeFamily

    init(type id: String, in types: TypeNames) {
        name = types.label(id)
        icon = types.entry(id)?.icon
        var ancestors: [String] = []
        var next = types.entry(id)?.parent
        while let parent = next, !ancestors.contains(parent) {
            ancestors.append(parent)
            next = types.entry(parent)?.parent
        }
        family = .of(type: id, ancestors: ancestors)
    }
}

/// One fact in the panel: a quiet label over its value.
struct ItemFact: Equatable {
    var label: String
    var value: String
    /// What the value is for, shown quietly after it, such as `work` after an email address.
    var note: String?

    init(label: String, value: String, note: String? = nil) {
        self.label = label
        self.value = value
        self.note = note
    }
}

enum ItemFacts {
    /// What a row says of its item: when it was made and last changed, the date it is about when that differs, and the
    /// source that wrote it.
    static func of(
        _ row: ItemRow, now: Date = .now, calendar: Calendar = .current, locale: Locale = .current
    ) -> [ItemFact] {
        var facts = [
            ItemFact(label: ItemWords.created, value: when(row.created, now, calendar, locale)),
            ItemFact(label: ItemWords.edited, value: when(row.updated, now, calendar, locale)),
        ]
        if abs(row.occurred.timeIntervalSince(row.created)) > 60 {
            facts.append(ItemFact(label: ItemWords.date, value: when(row.occurred, now, calendar, locale)))
        }
        if let source = RowText.source(row) {
            facts.append(ItemFact(label: ItemWords.source, value: source))
        }
        return facts
    }

    /// A day with no time, in the form of `locale`; the year follows for a day from an earlier year.
    static func day(_ date: Date, _ now: Date, _ calendar: Calendar, _ locale: Locale) -> String {
        let style = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
        let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: now)
        let short = style.day().month(.abbreviated)
        return date.formatted(sameYear ? short : short.year())
    }

    /// The same, as of now and here.
    static func when(_ date: Date) -> String { when(date, .now, .current, .current) }

    /// The day and the time in the order and form of `locale`.
    ///
    /// The year follows for a date from an earlier year.
    static func when(_ date: Date, _ now: Date, _ calendar: Calendar, _ locale: Locale) -> String {
        func style() -> Date.FormatStyle {
            Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
        }
        let time = date.formatted(style().hour().minute())
        if calendar.isDate(date, inSameDayAs: now) { return ItemWords.dayAndTime(ItemWords.today, time) }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
            calendar.isDate(date, inSameDayAs: yesterday)
        {
            return ItemWords.dayAndTime(ItemWords.yesterday, time)
        }
        let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: now)
        let short = style().day().month(.abbreviated)
        let day = date.formatted(sameYear ? short : short.year())
        return ItemWords.dayAndTime(day, time)
    }
}
