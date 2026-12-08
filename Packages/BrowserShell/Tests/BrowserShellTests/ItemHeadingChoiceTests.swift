import BrowserCore
import Foundation
import Marfa
import Testing

@testable import BrowserShell

@MainActor
struct ItemHeadingChoiceTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London") ?? .gmt
        return calendar
    }
    private let locale = Locale(identifier: "en_GB")
    /// 8 December 2026 at 10:00 in London.
    private let now = Date(timeIntervalSince1970: 1_796_724_000)

    private func row(type: String, created: Date, updated: Date, occurred: Date) -> ItemRow {
        ItemRow(
            id: "a", title: "Tram 28", type: type, tier: .library, state: .active, sourceName: nil, created: created,
            updated: updated, occurred: occurred)
    }

    @Test func aNoteSaysWhenItWasEditedAndFollowsItsLatestSave() {
        let created = now.addingTimeInterval(-86_400 * 3)
        let saved = now.addingTimeInterval(-600)
        let choice = ItemHeadingChoice.of(
            row(type: "core.note", created: created, updated: saved, occurred: created), lineage: ["core.note"],
            kind: .standard, properties: [:])
        #expect(choice == ItemHeadingChoice(line: .edited(saved)))
        #expect(choice.lineText(now: now, calendar: calendar, locale: locale) == "Edited today at 09:50")
    }

    @Test func aTaskAPersonAndAConversationSayWhenTheyWereEdited() {
        let kinds: [(String, ItemPageKind)] = [
            ("core.task", .standard), ("core.entity.person", .standard), ("core.conversation", .conversation),
        ]
        for (type, kind) in kinds {
            let item = row(type: type, created: now, updated: now, occurred: now)
            #expect(ItemHeadingChoice.of(item, lineage: [type], kind: kind, properties: [:]).line == .edited(now))
        }
    }

    @Test func aBookmarkSaysWhenItWasSavedAndShowsItsLink() throws {
        let saved = now.addingTimeInterval(-86_400 + 3_600 * 8)
        let item = row(type: "core.bookmark", created: saved, updated: now, occurred: saved)
        let choice = ItemHeadingChoice.of(
            item, lineage: ["core.bookmark"], kind: .standard,
            properties: ["url": .string("https://www.carris.pt/en/tram-28/")])
        #expect(choice.line == .saved(saved))
        #expect(choice.lineText(now: now, calendar: calendar, locale: locale) == "Saved yesterday at 18:00")
        let link = try #require(choice.link)
        #expect(link.absoluteString == "https://www.carris.pt/en/tram-28/")
        #expect(ItemHeadingChoice.shown(link) == "carris.pt/en/tram-28")
    }

    @Test func aBookmarkWithNoWebAddressShowsNoLink() {
        let item = row(type: "core.bookmark", created: now, updated: now, occurred: now)
        for value: JSONValue in [.string(""), .string("not an address"), .string("mailto:ana@example.com"), .number(4)]
        {
            let choice = ItemHeadingChoice.of(
                item, lineage: ["core.bookmark"], kind: .standard, properties: ["url": value])
            #expect(choice.link == nil, "\(value)")
            #expect(choice.line == .saved(now))
        }
        #expect(ItemHeadingChoice.of(item, lineage: ["core.bookmark"], kind: .standard, properties: [:]).link == nil)
    }

    @Test func aTypeBeneathBookmarkIsABookmark() {
        let item = row(type: "plugin.article", created: now, updated: now, occurred: now)
        let choice = ItemHeadingChoice.of(
            item, lineage: ["plugin.article", "core.bookmark"], kind: .standard,
            properties: ["url": .string("http://example.com")])
        #expect(choice.line == .saved(now))
        #expect(choice.link?.absoluteString == "http://example.com")
    }

    @Test func aRecordingSaysWhenItWasRecorded() {
        let recorded = Date(timeIntervalSince1970: 1_796_464_800)
        let item = row(type: "core.file.audio", created: now, updated: now, occurred: recorded)
        let choice = ItemHeadingChoice.of(item, lineage: ["core.file.audio"], kind: .audio, properties: [:])
        #expect(choice.line == .recorded(recorded))
        #expect(choice.lineText(now: now, calendar: calendar, locale: locale) == "Recorded on 5 December at 10:00")
    }

    @Test func aDayOfAnEarlierYearCarriesItsYear() {
        let earlier = Date(timeIntervalSince1970: 1_764_669_720)
        #expect(
            ItemHeadingChoice(line: .edited(earlier)).lineText(now: now, calendar: calendar, locale: locale)
                == "Edited on 2 December 2025 at 10:02")
    }

    @Test func noLineSaysNothing() {
        #expect(ItemHeadingChoice().lineText() == nil)
        #expect(ItemHeadingChoice().lines().line == nil)
        #expect(ItemHeadingChoice().lines().link == nil)
    }

    @Test func theEditorIsGivenTheLineAndTheLinkAsWordsAndAnAddress() throws {
        let url = try #require(URL(string: "https://www.carris.pt/en/tram-28/"))
        let lines = ItemHeadingChoice(line: .saved(now), link: url).lines(titleCaret: 2..<5)
        #expect(lines.line == ItemHeadingChoice(line: .saved(now)).lineText())
        #expect(lines.link == ItemHeadingLines.Link(url: url, shown: "carris.pt/en/tram-28"))
        #expect(lines.titleCaret == 2..<5)
    }
}
