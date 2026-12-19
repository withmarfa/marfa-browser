import AppKit
import BrowserCore
import BrowserDesign
import Marfa
import SwiftUI
import UniformTypeIdentifiers

/// Where the picture a card reads stands.
enum CardPictureRead {
    /// The card reads no picture, or it could not be read.
    case none
    case reading
    case read(NSImage, CardPictureKind)
}

/// A card's read of its picture, and what it asked for.
struct SavedPicture {
    let ask: CardPictureAsk
    let read: CardPictureRead

    /// Where the picture a card asks for stands, from what the card last read and the pictures already kept.
    ///
    /// A read for another item is not used. A picture the item changed under, or a map of another size or style,
    /// stays until its new one is read.
    static func shown(_ saved: SavedPicture?, for ask: CardPictureAsk?, cached: NSImage?) -> CardPictureRead {
        guard let ask else { return .none }
        if let saved, saved.ask == ask { return saved.read }
        if let cached { return .read(cached, ask.kind) }
        if let saved, saved.ask.id == ask.id, case .read = saved.read { return saved.read }
        return .reading
    }
}

/// What a card's mat shows of its item: the first that applies of its own picture or one of its file, its album's
/// cover, a map of where it is, an event's day, a document's first page, a table's or a conversation's rows, its text
/// on a sheet, and its type's icon with at most one fact.
///
/// A collection shows its first member's face on a stack.
enum CardFaces {
    static let collectionType = "core.collection"

    /// Whether `type` is a collection, which opens as its collection's page: a type with `core.collection` above it,
    /// such as an Apple Notes folder or a Reminders list.
    static func isCollection(type: String, names: TypeNames) -> Bool {
        ItemPageKind.lineage(of: type, in: names).contains(collectionType)
    }

    static func isCollection(_ row: ItemRow, names: TypeNames) -> Bool { isCollection(type: row.type, names: names) }

    static func face(
        for row: ItemRow, picture: CardPictureRead, names: TypeNames, now: Date = .now, calendar: Calendar = .current
    ) -> CardFace {
        let lineage = ItemPageKind.lineage(of: row.type, in: names)
        if lineage.contains(collectionType) {
            return stack(for: row, picture: picture, names: names, now: now, calendar: calendar)
        }
        let isEvent = lineage.contains("core.event")
        let duration =
            isEvent ? nil : row.card?.duration.flatMap { $0 > 0 ? Text(verbatim: Playback.clock($0)) : nil }
        var page: NSImage?
        switch picture {
        case .read(let image, .picture):
            let aspect = image.size.height > 0 ? image.size.width / image.size.height : 1
            return .picture(Image(nsImage: image), aspect: aspect, duration: duration)
        case .read(let image, .map):
            return .map(Image(nsImage: image))
        case .read(let image, .page):
            page = image
        case .reading:
            return .blank
        case .none:
            break
        }
        guard let card = row.card else { return .blank }
        // A song waits for its albums, so it never shows its icon before its album's cover.
        if card.cover == .unread { return .blank }
        if isEvent, let start = card.start {
            let day = ShellDates.calendarPage(start.date, calendar: calendar)
            return .calendar(
                month: Text(verbatim: day.month), day: Text(verbatim: day.day),
                line: Text(verbatim: ShellDates.weekday(start.date, withTime: start.hasTime, calendar: calendar)))
        }
        if let page { return .page(Image(nsImage: page)) }
        switch card.rows {
        case .unread?:
            return .blank
        case .table(let table)? where !table.columns.isEmpty:
            return .table(Self.table(table, now: now, calendar: calendar))
        case .messages(let messages)? where !messages.isEmpty:
            return .conversation(messages.map { CardFace.Message(author: $0.author, text: $0.text) })
        case .table?, .messages?, nil:
            break
        }
        // The face waits for the text, so a card never shows its icon before its sheet.
        guard let text = card.text else { return .blank }
        if card.status != nil || !text.isEmpty {
            return .sheet(task: card.status.map { task($0, now: now, calendar: calendar) }, blocks: text.map(block))
        }
        let fact = duration ?? fileKind(card, lineage: lineage).map { Text(verbatim: $0) }
        return .icon(names.entry(row.type)?.icon, fact: fact)
    }

    /// A collection as a stack, its first member's face on the front, with one sheet behind for one member and two
    /// for more.
    ///
    /// An empty collection shows its icon on the mat.
    private static func stack(
        for row: ItemRow, picture: CardPictureRead, names: TypeNames, now: Date, calendar: Calendar
    ) -> CardFace {
        let behind = row.childCount == 1 ? 1 : 2
        switch row.card?.member {
        case .first(let member)?:
            return .stack(
                face(for: member, picture: picture, names: names, now: now, calendar: calendar), behind: behind)
        case CardMember.none? where (row.childCount ?? 0) > 0:
            return .stack(.icon(names.entry(row.type)?.icon, fact: nil), behind: behind)
        case CardMember.none?:
            return .icon(names.entry(row.type)?.icon, fact: nil)
        case .unread?, nil:
            return .blank
        }
    }

    /// A table's cells as words: a number grouped, a flag as Yes or No, and a date as its day.
    private static func table(_ table: CardTable, now: Date, calendar: Calendar) -> CardFace.Table {
        CardFace.Table(
            columns: table.columns.map { CardFace.Table.Column($0.name, isNumber: $0.isNumber) },
            rows: table.rows.map { row in row.map { words(of: $0, now: now, calendar: calendar) } })
    }

    /// A table's cell as words, on a card and on the table's page.
    static func words(of cell: CardCell, now: Date = .now, calendar: Calendar = .current) -> String {
        switch cell {
        case .empty: ""
        case .text(let text): text
        case .number(let number): number.formatted(.number)
        case .flag(let flag): flag ? Words.yes.string : Words.no.string
        case .date(let date): ShellDates.day(date.date, now: now, calendar: calendar)
        }
    }

    /// What VoiceOver reads of a task's status on its card: the word, its date, and whether it is overdue.
    static func spokenStatus(of row: ItemRow, now: Date = .now, calendar: Calendar = .current) -> String? {
        guard let status = row.card?.status else { return nil }
        let word = ItemProperties.choiceWords(status.word, of: "status")
        let date = date(of: status, now: now, calendar: calendar)
        return [word, date?.words, date?.isLate == true ? Words.cardOverdue.string : nil].compactMap(\.self)
            .joined(separator: ", ")
    }

    private static func task(_ status: CardStatus, now: Date, calendar: Calendar) -> CardTask {
        let date = date(of: status, now: now, calendar: calendar)
        return CardTask(
            group(status.group), word: Text(verbatim: ItemProperties.choiceWords(status.word, of: "status")),
            date: date.map { Text(verbatim: $0.words) }, day: date.map { Text(verbatim: $0.day) },
            isLate: date?.isLate ?? false)
    }

    /// The date after a task's chip, and the same date alone for a card with no room for its words.
    ///
    /// The day a completed task was completed, or when an open one is due and whether that has passed. A date known
    /// only to its month or year is late once that month or year has ended. A canceled task shows no date.
    static func date(
        of status: CardStatus, now: Date, calendar: Calendar
    ) -> (words: String, day: String, isLate: Bool)? {
        switch status.group {
        case .completed:
            return status.completed.map {
                let day = ShellDates.nearDay($0.date, now: now, calendar: calendar)
                return (day, day, false)
            }
        case .notStarted, .inProgress:
            guard let due = status.due else { return nil }
            let period: Calendar.Component? =
                switch due.precision {
                case .time: nil
                case .day: .day
                case .month: .month
                case .year: .year
                }
            let late =
                if let period {
                    calendar.date(byAdding: period, value: 1, to: due.date).map { $0 <= now } ?? false
                } else {
                    due.date < now
                }
            let day =
                switch due.precision {
                case .time, .day: ShellDates.nearDay(due.date, now: now, calendar: calendar)
                case .month: ShellDates.nearMonth(due.date, now: now, calendar: calendar)
                case .year: ShellDates.year(due.date, calendar: calendar)
                }
            return (Words.cardDue(day), day, late)
        case .canceled:
            return nil
        }
    }

    private static func group(_ group: StatusGroup) -> CardTask.Group {
        switch group {
        case .notStarted: .notStarted
        case .inProgress: .inProgress
        case .completed: .completed
        case .canceled: .canceled
        }
    }

    private static func block(_ block: CardBlock) -> CardFace.Block {
        switch block.kind {
        case .heading: CardFace.Block(.heading, block.text)
        case .paragraph: CardFace.Block(.paragraph, block.text)
        case .listItem: CardFace.Block(.listItem, block.text)
        }
    }

    /// A file's kind as its extension in capitals, such as `ZIP`.
    static func fileKind(_ card: CardContent, lineage: [String]) -> String? {
        guard lineage.contains("core.file"), let mimeType = card.mimeType else { return nil }
        return UTType(mimeType: mimeType)?.preferredFilenameExtension?.uppercased()
    }
}
