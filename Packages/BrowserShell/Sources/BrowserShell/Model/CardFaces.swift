import AppKit
import BrowserCore
import BrowserDesign
import Marfa
import SwiftUI
import UniformTypeIdentifiers

/// Where a card's own picture stands.
enum CardPictureRead {
    /// The item has no picture to show, or it could not be read.
    case none
    case reading
    case read(NSImage)
}

/// A card's read of its picture, and the version of the row it was read for.
struct SavedPicture {
    // periphery:ignore - Equality compares each field, which tells one version of a row from another.
    struct Key: Equatable {
        let id: String
        let updated: Date
        let hasThumbnail: Bool

        init(_ row: ItemRow) {
            id = row.id
            updated = row.updated
            hasThumbnail = CardPictures.showsPicture(row)
        }
    }

    let key: Key
    let read: CardPictureRead

    /// Where the picture of `row` stands, from what its card last read and the pictures already kept.
    ///
    /// A read for another item, or for this item before its details said it has a picture, is not used. A picture the
    /// item changed under stays until its new one is read.
    static func shown(_ saved: SavedPicture?, for row: ItemRow, cached: NSImage?) -> CardPictureRead {
        let key = Key(row)
        if let saved, saved.key == key { return saved.read }
        if let cached { return .read(cached) }
        guard key.hasThumbnail else { return .none }
        if let saved, saved.key.id == row.id, case .read = saved.read { return saved.read }
        return .reading
    }
}

/// What a card's mat shows of its item: the first that applies of its own picture, an event's day, its text on a
/// sheet, and its type's icon with at most one fact.
enum CardFaces {
    /// Types whose sheet is drawn from more than their text, which show their icon until it is.
    private static let ownSheets: Set<String> = ["core.table", "core.conversation", "core.collection"]

    static func face(
        for row: ItemRow, picture: CardPictureRead, names: TypeNames, now: Date = .now, calendar: Calendar = .current
    ) -> CardFace {
        let lineage = ItemPageKind.lineage(of: row.type, in: names)
        let isEvent = lineage.contains("core.event")
        let duration =
            isEvent ? nil : row.card?.duration.flatMap { $0 > 0 ? Text(verbatim: Playback.clock($0)) : nil }
        switch picture {
        case .read(let image):
            let aspect = image.size.height > 0 ? image.size.width / image.size.height : 1
            return .picture(Image(nsImage: image), aspect: aspect, duration: duration)
        case .reading:
            return .blank
        case .none:
            break
        }
        guard let card = row.card else { return .blank }
        // A place's map goes here, before an event's day.
        if isEvent, let start = card.start {
            let page = ShellDates.calendarPage(start.date, calendar: calendar)
            return .calendar(
                month: Text(verbatim: page.month), day: Text(verbatim: page.day),
                line: Text(verbatim: ShellDates.weekday(start.date, withTime: start.hasTime, calendar: calendar)))
        }
        // A web page or a document the Mac draws goes here, before the item's text.
        if !lineage.contains(where: ownSheets.contains) {
            // The face waits for the text, so a card never shows its icon before its sheet.
            guard let text = card.text else { return .blank }
            if card.status != nil || !text.isEmpty {
                return .sheet(task: card.status.map { task($0, now: now, calendar: calendar) }, blocks: text.map(block))
            }
        }
        let fact = duration ?? fileKind(card, lineage: lineage).map { Text(verbatim: $0) }
        return .icon(names.entry(row.type)?.icon, fact: fact)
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
            date: date.map { Text(verbatim: $0.words) }, isLate: date?.isLate ?? false)
    }

    /// The date after a task's chip.
    ///
    /// The day a completed task was completed, or when an open one is due and whether that has passed. A date known
    /// only to its month or year is late once that month or year has ended. A canceled task shows no date.
    static func date(
        of status: CardStatus, now: Date, calendar: Calendar
    ) -> (words: String, isLate: Bool)? {
        switch status.group {
        case .completed:
            return status.completed.map { (ShellDates.day($0.date, now: now, calendar: calendar), false) }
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
            let words =
                switch due.precision {
                case .time, .day: ShellDates.day(due.date, now: now, calendar: calendar)
                case .month: ShellDates.month(due.date, now: now, calendar: calendar)
                case .year: ShellDates.year(due.date, calendar: calendar)
                }
            return (Words.cardDue(words), late)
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
