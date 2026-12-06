import BrowserCore
import BrowserDesign
import Foundation
import Marfa
import Testing

@testable import BrowserShell

@MainActor
struct ItemDetailTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        return calendar
    }
    private let locale = Locale(identifier: "en_GB")
    private var now: Date { Date(timeIntervalSince1970: 1_780_000_000) }

    private func facts(_ lineage: [String], _ properties: JSONObject) -> [ItemFact] {
        ItemProperties.facts(for: lineage, properties: properties, now: now, calendar: calendar, locale: locale)
    }

    // MARK: Properties

    @Test func aTaskReadsItsOwnFieldsInTheOrderTheTypeLists() {
        let names = ItemProperties.names(for: ["core.task", "core.item"])
        #expect(names == ["status", "due_at", "priority", "starts_at", "completed_at", "place"])
        let shown = facts(
            ["core.task"], ["priority": .string("high"), "status": .string("in_progress"), "place": .string("Lisbon")])
        #expect(shown.map(\.label) == [ItemWords.status, ItemWords.priority, ItemWords.place])
        #expect(shown.map(\.value).last == "Lisbon")
    }

    @Test func aNoteHasNoPropertiesOfItsOwn() {
        #expect(!ItemProperties.hasFields(for: ["core.note"]))
        #expect(ItemProperties.names(for: ["core.note"]).isEmpty)
        #expect(facts(["core.note"], ["status": .string("completed")]).isEmpty)
    }

    @Test func aPersonIsAnEntityAndGetsBothSetsOfFields() {
        let names = ItemProperties.names(for: ["core.entity.person", "core.entity"])
        #expect(names.contains("given_name"))
        #expect(names.contains("emails"))
        #expect(names.count == Set(names).count)
    }

    @Test func emailsPhonesAndAddressesAreOneFactEachWithTheirLabelAsANote() {
        let properties: JSONObject = [
            "emails": .array([
                .object(["value": .string("a@example.com"), "label": .string("work")]),
                .object(["value": .string("b@example.com")]),
                .object(["value": .string("")]),
            ]),
            "addresses": .array([
                .object(["street_address": .string("1 Rua"), "locality": .string("Sintra"), "country": .string("PT")])
            ]),
        ]
        let shown = facts(["core.entity"], properties)
        #expect(shown.count == 3)
        #expect(shown[0] == ItemFact(label: ItemWords.email, value: "a@example.com", note: "work"))
        #expect(shown[1].note == nil)
        #expect(shown[2].value == "1 Rua, Sintra, PT")
    }

    @Test func aBookmarkShowsItsAddressWithoutTheSchemeAndLeavesEmptyFieldsOut() {
        let shown = facts(
            ["core.bookmark"],
            ["url": .string("https://example.com/path/"), "author": .string("  "), "description": .string("A page")])
        #expect(shown.map(\.value) == ["example.com/path", "A page"])
    }

    @Test func aValueOfTheWrongShapeIsLeftOutNotShownRaw() {
        #expect(facts(["core.task"], ["status": .array([]), "place": .number(3)]).isEmpty)
    }

    @Test func aDateOfADayHasNoTimeAndOneWithATimeHasIt() {
        let day = facts(["core.task"], ["due_at": .string("2026-03-04")])
        let time = facts(["core.task"], ["due_at": .string("2026-03-04T09:30:00Z")])
        #expect(day.first?.value.contains(":") == false)
        #expect(time.first?.value.contains("09:30") == true)
    }

    // MARK: File facts

    @Test func fileFactsShowOnlyWhatTheFileGave() {
        let none = ItemFileFacts.facts(of: FileMeasure())
        #expect(none.isEmpty)
        let some = ItemFileFacts.facts(of: FileMeasure(bytes: 2048, pages: 3, width: 640, height: 480, seconds: 75))
        #expect(some.map(\.label) == [ItemWords.size, ItemWords.pages, ItemWords.dimensions, ItemWords.length])
        #expect(some.last?.value == "1:15")
        #expect(some[2].value == ItemWords.dimensions(width: 640, height: 480))
    }

    @Test func fileFactsLeaveOutZeroPagesAndZeroLength() {
        let some = ItemFileFacts.facts(of: FileMeasure(bytes: 10, pages: 0, width: 0, height: 5, seconds: 0))
        #expect(some.map(\.label) == [ItemWords.size])
    }

    @Test func measuringAFileThatIsNotThereGivesNothing() async {
        let missing = FileManager.default.temporaryDirectory.appending(path: "none-\(UUID().uuidString).pdf")
        let measure = await ItemFileFacts.measure(missing, kind: .pdf)
        #expect(measure == FileMeasure())
    }

    @Test func clockSurvivesAnUnreadableLength() {
        #expect(Playback.clock(.infinity) == "0:00")
        #expect(Playback.clock(.nan) == "0:00")
        #expect(Playback.clock(-4) == "0:00")
        #expect(Playback.clock(3725) == "1:02:05")
    }

    // MARK: Days

    @Test func aDayAloneLeavesOutTheYearForThisYear() {
        let sameYear = now.addingTimeInterval(-86_400 * 40)
        let earlier = now.addingTimeInterval(-86_400 * 500)
        let this = ItemFacts.day(sameYear, now, calendar, locale)
        let past = ItemFacts.day(earlier, now, calendar, locale)
        #expect(!this.contains("202"))
        #expect(past.contains("202"))
    }

    // MARK: Panel

    @Test func linkGroupsKeepTheirOrderCountsAndNames() {
        let types = TypeNames([TypeEntry(id: "core.note", label: "Note", plural: "Notes")])
        let groups = ItemPanelContents.linkGroups(
            [
                LinkGroup(
                    kind: .references,
                    items: [
                        RelatedItem(id: "a", title: "Alpha", type: "core.note"),
                        RelatedItem(id: "b", title: nil, type: "core.note"),
                    ],
                    more: 4)
            ], types: types)
        #expect(groups.count == 1)
        #expect(groups[0].more == 4)
        #expect(groups[0].links.map(\.id) == ["a", "b"])
        #expect(groups[0].links[0].name == "Alpha")
        #expect(groups[0].links[1].name == RowText.name(title: nil))
    }

    // MARK: Models

    @Test func theDetailModelReadsTheItemAndKeepsAnswerWhileItReadsAgain() async {
        let backend = FakeBackend()
        backend.detail = ItemDetail(tags: ["favorite", "trip"])
        let model = ItemDetailModel()
        await model.load("a", properties: ["status"], from: backend)
        #expect(model.detail?.isFavourite == true)
        #expect(model.detail?.shownTags == ["trip"])
        backend.detail = ItemDetail(tags: ["trip"])
        await model.reload(from: backend)
        #expect(model.detail?.isFavourite == false)
        #expect(backend.detailAsked.map(\.id) == ["a", "a"])
        #expect(backend.detailAsked.last?.properties == ["status"])
    }

    @Test func aDifferentItemDropsTheLastItemsDetailAndAnItemNotHereHasNone() async {
        let backend = FakeBackend()
        backend.detail = ItemDetail(tags: ["trip"])
        let model = ItemDetailModel()
        await model.load("a", properties: [], from: backend)
        backend.detail = nil
        await model.load("b", properties: [], from: backend)
        #expect(model.detail == nil)
    }

    @Test func theConversationReadsAPageAndMoreOnRequest() async {
        let backend = FakeBackend()
        let first = ConversationMessage(id: "1", author: "Ana", text: "Hi", sentAt: now)
        let second = ConversationMessage(id: "2", author: "Bo", text: nil, sentAt: nil)
        backend.messagePages = [nil: MessagePage(messages: [first], next: "c1"), "c1": MessagePage(messages: [second])]
        let model = ConversationModel()
        await model.load("conv", from: backend)
        #expect(model.state == .ready)
        #expect(model.hasMore)
        await model.more(from: backend)
        #expect(model.messages.map(\.id) == ["1", "2"])
        #expect(!model.hasMore)
    }

    @Test func aConversationThatCannotBeReadSaysSo() async {
        let backend = FakeBackend()
        backend.messagesFail = true
        let model = ConversationModel()
        await model.load("conv", from: backend)
        #expect(model.state == .failed)
        #expect(model.messages.isEmpty)
    }

    @Test func aMessageAfterOneOfTheSameDayShowsOnlyTheTime() {
        let later = now.addingTimeInterval(600)
        let shown = MessageRow.time(of: later, after: now, calendar: calendar)
        #expect(shown.count < MessageRow.time(of: later, after: nil, calendar: calendar).count)
    }

    @Test func theTranscriptIsReadFromTheFileCopyAndTheCopyIsRemoved() async throws {
        let backend = FakeBackend()
        let file = FileManager.default.temporaryDirectory.appending(path: "t-\(UUID().uuidString).vtt")
        try "WEBVTT\n\n00:00:01.000 --> 00:00:02.000\nHello\n".write(to: file, atomically: true, encoding: .utf8)
        backend.fileURL = file
        backend.transcriptID = "t"
        let model = TranscriptModel()
        await model.load("rec", reader: backend, files: backend)
        #expect(model.cues.map(\.text) == ["Hello"])
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }

    @Test func aRecordingWithNoTranscriptHasNoCues() async {
        let backend = FakeBackend()
        let model = TranscriptModel()
        await model.load("rec", reader: backend, files: backend)
        #expect(model.cues.isEmpty)
    }

    @Test func theStarAddsAndTakesOffTheFavouriteTagThroughTheExistingActions() async {
        let rig = Rig()
        let actions = rig.model.itemActions(for: "a")
        await actions.setFavourite(true)
        await actions.setFavourite(false)
        #expect(rig.backend.applied.count == 2)
        #expect(rig.backend.applied[0].0 == .addTag("favorite"))
        #expect(rig.backend.applied[1].0 == .removeTag("favorite"))
        #expect(rig.backend.applied[0].1 == ["a"])
    }
}
