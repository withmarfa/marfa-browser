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
        var row = ItemRow.make("a", type: type)
        row.card = card
        let face = CardFaces.face(for: row, picture: picture, names: names, now: Self.now, calendar: Self.utc)
        return switch face {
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
    }

    @Test func aPictureComesFirst() {
        let start = CardStart(date: Self.now, hasTime: true)
        let picture = CardPictureRead.read(NSImage(size: NSSize(width: 4, height: 3)))
        #expect(face("core.event", CardContent(start: start), picture: picture) == "picture")
        #expect(face("core.note", CardContent(text: Self.words), picture: picture) == "picture")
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
        #expect(face("core.conversation.chat", CardContent(text: Self.words)) == "icon lucide:square-dashed")
        #expect(face("core.collection", CardContent(text: Self.words)) == "icon lucide:square-dashed")
    }

    @Test func nothingToShowGivesTheTypesIcon() {
        #expect(face("core.person", CardContent()) == "icon lucide:user")
        #expect(face("acme.widget", CardContent()) == "icon lucide:square-dashed")
    }

    @Test func aFileShowsItsKind() {
        let zip = CardContent(mimeType: "application/zip")
        #expect(CardFaces.fileKind(zip, lineage: ["core.file"]) == "ZIP")
        #expect(CardFaces.fileKind(zip, lineage: ["core.note"]) == nil)
        #expect(CardFaces.fileKind(CardContent(), lineage: ["core.file"]) == nil)
    }

    @Test func aDueDayIsLateOnlyOnceItHasPassed() {
        func late(_ due: String, _ group: StatusGroup = .inProgress) -> Bool? {
            let status = CardStatus(word: "Open", group: group, due: Self.date(due))
            return CardFaces.date(of: status, now: Self.now, calendar: Self.utc)?.isLate
        }
        #expect(late("2026-12-17") == true)
        #expect(late("2026-12-18") == false)
        #expect(late("2026-12-18T11:00:00Z") == true)
        #expect(late("2026-12-18T13:00:00Z") == false)
        #expect(late("2026-12-17", .notStarted) == true)
    }

    @Test func aClosedTaskShowsWhenItWasDoneOrNothing() {
        let done = CardStatus(
            word: "Completed", group: .completed, due: Self.date("2026-12-01"), completed: Self.date("2026-12-12"))
        let shown = CardFaces.date(of: done, now: Self.now, calendar: Self.utc)
        #expect(shown?.isLate == false)
        #expect(shown?.words.contains("Due") == false)
        let canceled = CardStatus(word: "Canceled", group: .canceled, due: Self.date("2026-12-01"))
        #expect(CardFaces.date(of: canceled, now: Self.now, calendar: Self.utc) == nil)
    }
}
