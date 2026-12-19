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
        TypeEntry(id: "core.collection", label: "Collection", plural: "Collections", icon: "lucide:layers"),
    ])

    private func face(
        _ type: String, _ card: CardContent?, picture: CardPictureRead = .none, children: Int? = nil
    ) -> String {
        Self.name(of: face(of: type, card, picture: picture, children: children))
    }

    private func face(of type: String, _ card: CardContent?, picture: CardPictureRead, children: Int? = nil)
        -> CardFace
    {
        var row = ItemRow.make("a", type: type)
        row.card = card
        row.childCount = children
        return CardFaces.face(for: row, picture: picture, names: names, now: Self.now, calendar: Self.utc)
    }

    private static func name(of face: CardFace) -> String {
        switch face {
        case .blank: "blank"
        case .picture: "picture"
        case .calendar: "calendar"
        case .sheet(let task, let blocks): "sheet \(task == nil ? "" : "task ")\(blocks.count)"
        case .icon(let icon, _): "icon \(icon ?? "")"
        case .map: "map"
        case .page: "page"
        case .table(let table): "table \(table.columns.count)x\(table.rows.count)"
        case .conversation(let messages): "conversation \(messages.count)"
        case .stack(let front, let behind): "stack \(behind) [\(name(of: front))]"
        }
    }

    private static let image = NSImage(size: NSSize(width: 4, height: 3))
    private static let place = CardPlace(latitude: 38.7, longitude: -9.1)
    private static let pdf = CardFile(hash: "sha256:pdf", size: 1_000)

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
        #expect(face("core.table", CardContent(text: Self.words, rows: .unread)) == "blank")
        #expect(face("core.collection", CardContent(member: .unread), children: 3) == "blank")
    }

    @Test func aPictureComesFirst() {
        let start = CardStart(date: Self.now, hasTime: true)
        let picture = CardPictureRead.read(Self.image, .picture)
        #expect(face("core.event", CardContent(start: start), picture: picture) == "picture")
        #expect(face("core.note", CardContent(text: Self.words), picture: picture) == "picture")
        #expect(face("core.note", nil, picture: picture) == "picture")
    }

    @Test func aPictureReadForAnotherAskIsNotShown() throws {
        let other = NSImage(size: NSSize(width: 4, height: 3))
        var withPicture = ItemRow.make("a")
        withPicture.hasThumbnail = true
        let ask = try #require(self.ask(withPicture))
        func shown(_ saved: SavedPicture?, _ ask: CardPictureAsk?, cached: NSImage? = nil) -> String {
            switch SavedPicture.shown(saved, for: ask, cached: cached) {
            case .none: "none"
            case .reading: "reading"
            case .read(let read, _): read === Self.image ? "picture" : "other picture"
            }
        }
        #expect(shown(nil, nil) == "none")
        #expect(shown(nil, ask) == "reading")
        #expect(shown(nil, ask, cached: Self.image) == "picture")
        // Read for the item that was in this place before.
        var b = ItemRow.make("b")
        b.hasThumbnail = true
        let before = SavedPicture(ask: try #require(self.ask(b)), read: .read(other, .picture))
        #expect(shown(before, ask) == "reading")
        // The item changed: its old picture stays until the new one is read.
        var changed = withPicture
        changed.updated = withPicture.updated.addingTimeInterval(60)
        let old = SavedPicture(ask: ask, read: .read(Self.image, .picture))
        #expect(shown(old, self.ask(changed)) == "picture")
        #expect(shown(SavedPicture(ask: ask, read: .none), ask) == "none")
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

    @Test func aPlaceShowsItsMapBeforeAnEventsDayAndAnEventShowsItsDayWithoutOne() {
        let start = CardStart(date: Self.now, hasTime: false)
        let card = CardContent(start: start, place: Self.place)
        #expect(face("core.event", card, picture: .read(Self.image, .map)) == "map")
        #expect(face("core.event", card, picture: .none) == "calendar")
        #expect(face("core.entity.place", CardContent(place: Self.place), picture: .read(Self.image, .map)) == "map")
    }

    @Test func aDocumentsPageComesAfterAnEventsDayAndBeforeItsWords() {
        let page = CardPictureRead.read(Self.image, .page)
        #expect(face("core.file", CardContent(text: Self.words, file: Self.pdf), picture: page) == "page")
        let start = CardStart(date: Self.now, hasTime: false)
        #expect(face("core.event", CardContent(start: start), picture: page) == "calendar")
    }

    @Test func aTableShowsItsRowsAndNotItsWords() {
        let table = CardTable(
            columns: [.init("Item"), .init("Cost", isNumber: true)], rows: [[.text("Rent"), .number(1_200)]])
        #expect(face("core.table", CardContent(text: Self.words, rows: .table(table))) == "table 2x1")
        let empty = CardTable(columns: [], rows: [])
        #expect(face("core.table", CardContent(text: [], rows: .table(empty))) == "icon lucide:table")
    }

    @Test func aTablesCellsReadAsWords() throws {
        let date = try #require(Self.date("2026-03-02"))
        let table = CardTable(
            columns: [.init("A"), .init("B"), .init("C"), .init("D"), .init("E")],
            rows: [[.text("Rent"), .number(1_234.5), .flag(true), .date(date), .empty]])
        guard case .table(let shown) = face(of: "core.table", CardContent(rows: .table(table)), picture: .none) else {
            Issue.record("The table did not show as a table.")
            return
        }
        let day = ShellDates.day(date.date, now: Self.now, calendar: Self.utc)
        #expect(shown.rows == [["Rent", 1_234.5.formatted(.number), Words.yes.string, day, ""]])
    }

    @Test func aConversationShowsItsLastMessages() {
        let messages = [CardMessage(author: "Ana", text: "Lunch?"), CardMessage(author: "Ben", text: "Yes")]
        #expect(face("core.conversation.chat", CardContent(rows: .messages(messages))) == "conversation 2")
        #expect(face("core.conversation", CardContent(text: [], rows: .messages([]))) == "icon ")
    }

    @Test func aCollectionIsAlwaysAStackUnlessItIsEmpty() {
        var note = ItemRow.make("n", type: "core.note")
        note.card = CardContent(text: Self.words)
        let first = CardContent(text: Self.words, member: .first(note))
        #expect(face("core.collection", first, children: 1) == "stack 1 [sheet 1]")
        #expect(face("core.collection", first, children: 5) == "stack 2 [sheet 1]")
        #expect(
            face("core.collection", first, picture: .read(Self.image, .picture), children: 5) == "stack 2 [picture]")
        #expect(
            face("core.collection", CardContent(member: CardMember.none), children: 3) == "stack 2 [icon lucide:layers]"
        )
        #expect(
            face("core.collection", CardContent(text: Self.words, member: CardMember.none), children: 0)
                == "icon lucide:layers")
    }

    @Test func aCardReadsTheFirstOfItsPictureItsFilesPictureItsMapAndItsFilesPage() {
        func source(_ type: String, _ card: CardContent, thumbnail: Bool = false) -> String {
            var row = ItemRow.make("a", type: type)
            row.card = card
            row.hasThumbnail = thumbnail
            let lineage = ItemPageKind.lineage(of: type, in: names)
            switch CardSource.of(row, lineage: lineage) {
            case .thumbnail?: return "thumbnail"
            case .file(_, _, let isPage)?: return isPage ? "page" : "picture"
            case .map?: return "map"
            case .cover?: return "cover"
            case nil: return "none"
            }
        }
        let image = CardContent(mimeType: "image/png", file: Self.pdf)
        #expect(source("core.file", image, thumbnail: true) == "thumbnail")
        #expect(source("core.file", image) == "picture")
        #expect(source("core.file", CardContent(mimeType: "video/mp4", file: Self.pdf)) == "picture")
        #expect(source("core.file", CardContent(mimeType: "application/pdf", file: Self.pdf)) == "page")
        #expect(source("core.file", CardContent(mimeType: "text/html", file: Self.pdf)) == "page")
        #expect(source("core.file", CardContent(mimeType: "application/zip", file: Self.pdf)) == "none")
        #expect(source("core.file", CardContent(mimeType: "application/pdf")) == "none")
        #expect(source("core.event", CardContent(place: Self.place)) == "map")
        #expect(source("core.entity.place", CardContent(place: Self.place)) == "map")
        #expect(source("core.note", CardContent(place: Self.place)) == "none")
    }

    @Test func anAlbumsCoverComesAfterTheItemsOwnPicturesAndBeforeAMapOrAPage() {
        func source(_ card: CardContent, type: String = "core.media.song", thumbnail: Bool = false) -> CardSource? {
            var row = ItemRow.make("s", type: type)
            row.card = card
            row.hasThumbnail = thumbnail
            return CardSource.of(row, lineage: ItemPageKind.lineage(of: type, in: names))
        }
        let cover = CardCover.album(id: "al", updated: Self.now)
        let lent = CardSource.cover(id: "al", updated: Self.now)
        #expect(source(CardContent(cover: cover), thumbnail: true) == .thumbnail)
        #expect(
            source(CardContent(mimeType: "image/png", file: Self.pdf, cover: cover))
                == .file(Self.pdf, mimeType: "image/png", isPage: false))
        #expect(source(CardContent(cover: cover)) == lent)
        #expect(source(CardContent(place: Self.place, cover: cover), type: "core.event") == lent)
        #expect(source(CardContent(mimeType: "application/pdf", file: Self.pdf, cover: cover)) == lent)
        #expect(source(CardContent(cover: .unread)) == nil)
        #expect(source(CardContent(cover: CardCover.none)) == nil)
    }

    @Test func aLentCoverIsKeptAsTheAlbumsOwnPicture() throws {
        var album = ItemRow.make("al", type: "core.media.album", updated: Self.now)
        album.hasThumbnail = true
        var song = ItemRow.make("s", type: "core.media.song")
        song.card = CardContent(cover: .album(id: "al", updated: Self.now))
        let lent = try #require(ask(song))
        #expect(lent.id == "s")
        #expect(lent.kind == .picture)
        #expect(lent.key == ask(album)?.key)

        song.card = CardContent(cover: .album(id: "al", updated: Self.now.addingTimeInterval(60)))
        #expect(ask(song)?.key != lent.key)
    }

    @Test func aSongWaitsForItsAlbumsBeforeShowingItsIcon() {
        #expect(face("core.media.song", CardContent(cover: .unread)) == "blank")
        #expect(face("core.media.song", CardContent(cover: CardCover.none)) == "icon ")
        #expect(face("core.media.song", CardContent(cover: .album(id: "al", updated: Self.now))) == "icon ")
        #expect(
            face("core.media.song", CardContent(cover: .album(id: "al", updated: Self.now)), picture: .reading)
                == "blank")
    }

    @Test func aCollectionAsksForItsFirstMembersPicture() {
        var member = ItemRow.make("m", type: "core.file")
        member.hasThumbnail = true
        var collection = ItemRow.make("c", type: "core.collection")
        collection.card = CardContent(member: .first(member))
        #expect(ask(collection)?.id == "m")
        collection.card = CardContent(member: .unread)
        #expect(ask(collection) == nil)

        var song = ItemRow.make("s", type: "core.media.song")
        song.card = CardContent(cover: .album(id: "al", updated: Self.now))
        collection.card = CardContent(member: .first(song))
        #expect(ask(collection)?.id == "s")
        #expect(ask(collection)?.source == .cover(id: "al", updated: Self.now))
    }

    @Test func aMapIsDrawnAtAFewWidthsAndInTheCardsStyle() throws {
        var event = ItemRow.make("e", type: "core.event")
        event.card = CardContent(place: Self.place)
        let narrow = try #require(CardPictureAsk(event, names: names, matWidth: 181, scale: 2, dark: false))
        let wider = try #require(CardPictureAsk(event, names: names, matWidth: 199, scale: 2, dark: false))
        let dark = try #require(CardPictureAsk(event, names: names, matWidth: 199, scale: 2, dark: true))
        #expect(narrow.key == wider.key)
        #expect(dark.key != wider.key)
        #expect(narrow.mapSize.width == CardFace.mapSize(matWidth: 200, inStack: false).width.rounded())
        let unmeasured = try #require(CardPictureAsk(event, names: names, matWidth: 0, scale: 2, dark: false))
        #expect(unmeasured.mapSize.width == 0)
    }

    private func ask(_ row: ItemRow) -> CardPictureAsk? {
        CardPictureAsk(row, names: names, matWidth: 200, scale: 2, dark: false)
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

    @Test func aTasksDateShowsItsMonthAndYearWhenMoreThanSixMonthsAway() {
        let british = Locale(identifier: "en_GB")
        func day(_ text: String) -> String? {
            Self.date(text).map { ShellDates.nearDay($0.date, now: Self.now, calendar: Self.utc, locale: british) }
        }
        #expect(day("2027-01-17") == "17 Jan")
        #expect(day("2026-07-01") == "1 Jul")
        #expect(day("2027-08-01") == "Aug 2027")
        #expect(day("2025-12-01") == "Dec 2025")
    }

    @Test func aDueMonthOrYearIsLateOnlyOnceItHasEnded() {
        func shown(_ due: CardDue?) -> (words: String, day: String, isLate: Bool)? {
            CardFaces.date(
                of: CardStatus(word: "Open", group: .notStarted, due: due), now: Self.now, calendar: Self.utc)
        }
        let december = shown(Self.due("2026-12-01", .month))
        #expect(december?.words == "Due December")
        #expect(december?.day == "December")
        #expect(december?.isLate == false)
        #expect(shown(Self.due("2026-11-01", .month))?.isLate == true)
        #expect(shown(Self.due("2027-01-01", .month))?.words == "Due January")
        #expect(shown(Self.due("2027-08-01", .month))?.words == "Due August 2027")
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
