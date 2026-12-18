import AppKit
import BrowserCore
import BrowserDesign
import Foundation
import Testing

import struct Marfa.ItemDate
import enum Marfa.StatusGroup

@testable import BrowserShell

@MainActor
struct CardFacesTests {
    private static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()
    private static let now = Date(timeIntervalSince1970: 1_797_595_200)  // 2026-12-18 12:00 UTC

    private let names = TypeNames([
        TypeEntry(id: "core.note", label: "Note", plural: "Notes", icon: "lucide:file"),
        TypeEntry(id: "core.person", label: "Person", plural: "People", icon: "lucide:user"),
        TypeEntry(id: "core.file", label: "File", plural: "Files", icon: "lucide:file", isFile: true),
        TypeEntry(id: "core.table", label: "Table", plural: "Tables", icon: "lucide:table"),
    ])

    private func face(
        _ type: String, _ card: CardContent?, picture: CardPictureRead = .none
    ) -> String {
        Self.name(of: face(of: type, card, picture: picture))
    }

    private func face(of type: String, _ card: CardContent?, picture: CardPictureRead) -> CardFace {
        var row = ItemRow.make("a", type: type)
        row.card = card
        return CardFaces.face(for: row, picture: picture, names: names, now: Self.now, calendar: Self.utc)
    }

    private static func name(of face: CardFace) -> String {
        switch face {
        case .blank: "blank"
        case .picture: "picture"
        case .calendar: "calendar"
        case .sheet(let task, let blocks): "sheet \(task == nil ? "" : "task ")\(blocks.count)"
        case .icon(let icon, _): "icon \(icon ?? "")"
        }
    }

    private static func date(_ text: String) -> ItemDate? {
        ItemDate.parse(text, calendar: utc)
    }

    private static let words = [CardBlock(.paragraph, "Words")]

    @Test func aCardNotYetReadIsBlank() {
        #expect(face("core.note", nil) == "blank")
        #expect(face("core.note", CardContent(text: Self.words), picture: .reading) == "blank")
        let status = CardStatus(word: "Not Started", group: .notStarted)
        #expect(face("core.task", CardContent(text: nil, status: status)) == "blank")
        #expect(
            face("core.event", CardContent(text: nil, start: CardStart(date: Self.now, hasTime: false))) == "calendar")
        #expect(face("core.table", CardContent(text: nil)) == "icon lucide:table")
    }

    @Test func aPictureComesFirst() {
        let start = CardStart(date: Self.now, hasTime: true)
        let picture = CardPictureRead.read(NSImage(size: NSSize(width: 4, height: 3)))
        #expect(face("core.event", CardContent(start: start), picture: picture) == "picture")
        #expect(face("core.note", CardContent(text: Self.words), picture: picture) == "picture")
        #expect(face("core.note", nil, picture: picture) == "picture")
    }

    @Test func aPictureReadForAnotherRowIsNotShown() {
        let image = NSImage(size: NSSize(width: 4, height: 3))
        let before = ItemRow.make("a")
        var withPicture = before
        withPicture.hasThumbnail = true
        func shown(_ saved: SavedPicture?, _ row: ItemRow, cached: NSImage? = nil) -> String {
            switch SavedPicture.shown(saved, for: row, cached: cached) {
            case .none: "none"
            case .reading: "reading"
            case .read(let read): read === image ? "picture" : "other picture"
            }
        }
        // Read before the row's details said it has a picture.
        let noneYet = SavedPicture(key: SavedPicture.Key(before), read: .none)
        #expect(shown(noneYet, before) == "none")
        #expect(shown(noneYet, withPicture) == "reading")
        #expect(shown(noneYet, withPicture, cached: image) == "picture")
        // Read for the item that was in this place before.
        let other = SavedPicture(key: SavedPicture.Key(ItemRow.make("b")), read: .read(NSImage()))
        #expect(shown(other, withPicture) == "reading")
        #expect(shown(other, before) == "none")
        // The item changed: its old picture stays until the new one is read.
        var changed = withPicture
        changed.updated = withPicture.updated.addingTimeInterval(60)
        let old = SavedPicture(key: SavedPicture.Key(withPicture), read: .read(image))
        #expect(shown(old, changed) == "picture")
        #expect(shown(nil, withPicture) == "reading")
        #expect(shown(nil, before, cached: image) == "picture")
    }

    @Test func anEventWithAStartShowsItsDay() {
        let start = CardStart(date: Self.now, hasTime: false)
        #expect(face("core.event", CardContent(text: Self.words, start: start)) == "calendar")
        #expect(face("core.event.meeting", CardContent(start: start)) == "calendar")
        #expect(face("core.event", CardContent(text: Self.words)) == "sheet 1")
    }

    @Test func wordsAndStatusesGoOnASheet() {
        #expect(face("core.note", CardContent(text: Self.words)) == "sheet 1")
        let status = CardStatus(word: "Not Started", group: .notStarted)
        #expect(face("core.task", CardContent(status: status)) == "sheet task 0")
    }

    @Test func typesThatDrawTheirOwnSheetShowTheirIcon() {
        #expect(face("core.table", CardContent(text: Self.words)) == "icon lucide:table")
        #expect(face("core.conversation.chat", CardContent(text: Self.words)) == "icon ")
        #expect(face("core.collection", CardContent(text: Self.words)) == "icon ")
    }

    @Test func nothingToShowGivesTheTypesIcon() {
        #expect(face("core.person", CardContent()) == "icon lucide:user")
        #expect(face("acme.widget", CardContent()) == "icon ")
    }

    @Test func aFileShowsItsKind() {
        let zip = CardContent(mimeType: "application/zip")
        #expect(CardFaces.fileKind(zip, lineage: ["core.file"]) == "ZIP")
        #expect(CardFaces.fileKind(zip, lineage: ["core.note"]) == nil)
        #expect(CardFaces.fileKind(CardContent(), lineage: ["core.file"]) == nil)
    }

    private static func due(_ text: String, _ precision: CardDue.Precision = .day) -> CardDue? {
        date(text).map { CardDue(date: $0.date, precision: precision) }
    }

    @Test func aDueDayIsLateOnlyOnceItHasPassed() {
        func late(_ due: CardDue?, _ group: StatusGroup = .inProgress) -> Bool? {
            let status = CardStatus(word: "Open", group: group, due: due)
            return CardFaces.date(of: status, now: Self.now, calendar: Self.utc)?.isLate
        }
        #expect(late(Self.due("2026-12-17")) == true)
        #expect(late(Self.due("2026-12-18")) == false)
        #expect(late(Self.due("2026-12-18T11:00:00Z", .time)) == true)
        #expect(late(Self.due("2026-12-18T13:00:00Z", .time)) == false)
        #expect(late(Self.due("2026-12-17"), .notStarted) == true)
    }

    @Test func aDueMonthOrYearIsLateOnlyOnceItHasEnded() {
        func shown(_ due: CardDue?) -> (words: String, isLate: Bool)? {
            CardFaces.date(
                of: CardStatus(word: "Open", group: .notStarted, due: due), now: Self.now, calendar: Self.utc)
        }
        let december = shown(Self.due("2026-12-01", .month))
        #expect(december?.words == "Due December")
        #expect(december?.isLate == false)
        #expect(shown(Self.due("2026-11-01", .month))?.isLate == true)
        #expect(shown(Self.due("2027-01-01", .month))?.words == "Due January 2027")
        let thisYear = shown(Self.due("2026-01-01", .year))
        #expect(thisYear?.words == "Due 2026")
        #expect(thisYear?.isLate == false)
        #expect(shown(Self.due("2025-01-01", .year))?.isLate == true)
    }

    @Test func voiceOverSaysWhenATaskIsOverdue() {
        func spoken(_ due: String) -> String? {
            var row = ItemRow.make("a", type: "core.task")
            row.card = CardContent(status: CardStatus(word: "not_started", group: .notStarted, due: Self.due(due)))
            return CardFaces.spokenStatus(of: row, now: Self.now, calendar: Self.utc)
        }
        #expect(spoken("2026-12-17")?.hasSuffix(", Overdue") == true)
        #expect(spoken("2026-12-18")?.contains("Overdue") == false)
    }

    @Test func aClosedTaskShowsWhenItWasDoneOrNothing() {
        let done = CardStatus(
            word: "Completed", group: .completed, due: Self.due("2026-12-01"), completed: Self.date("2026-12-12"))
        let shown = CardFaces.date(of: done, now: Self.now, calendar: Self.utc)
        #expect(shown?.isLate == false)
        #expect(shown?.words.contains("Due") == false)
        let canceled = CardStatus(word: "Canceled", group: .canceled, due: Self.due("2026-12-01"))
        #expect(CardFaces.date(of: canceled, now: Self.now, calendar: Self.utc) == nil)
    }
}
