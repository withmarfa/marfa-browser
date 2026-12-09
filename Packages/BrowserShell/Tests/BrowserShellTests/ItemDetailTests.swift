import BrowserCore
import BrowserDesign
import Foundation
import Marfa
import Observation
import Testing

@testable import BrowserShell

private final class Changed: @unchecked Sendable { var value = false }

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

    // MARK: Conflicted copy

    @Test func theDetailModelKeepsTheMarkOfACopyAcrossReadsAndShowsNoneForAnOrdinaryItem() async {
        let backend = FakeBackend()
        let original = RelatedItem(id: "orig", title: "Plan", type: "core.note")
        backend.details["copy"] = ItemDetail(conflictedCopyOf: .here(original))
        backend.details["plain"] = ItemDetail(tags: ["later"])
        let model = ItemDetailModel()
        await model.load("copy", properties: [], from: backend)
        #expect(model.detail(for: "copy")?.conflictedCopyOf == .here(original))
        await model.reload(from: backend)
        #expect(model.detail(for: "copy")?.conflictedCopyOf == .here(original))
        await model.load("plain", properties: [], from: backend)
        #expect(model.detail(for: "plain")?.conflictedCopyOf == nil)
        #expect(model.detail(for: "copy") == nil)
    }

    @Test func aViewThatAskedBeforeTheFirstReadSeesTheAnswerArrive() async {
        let backend = FakeBackend()
        backend.details["copy"] = ItemDetail(conflictedCopyOf: .inBin)
        let model = ItemDetailModel()
        let changed = Changed()
        withObservationTracking {
            _ = model.detail(for: "copy")
        } onChange: {
            changed.value = true
        }
        await model.load("copy", properties: [], from: backend)
        #expect(changed.value)
    }

    @Test func aPageThatCannotOpenItemsSaysWhereTheOriginalOpensFrom() {
        let here = ConflictedCopyOriginal.here(RelatedItem(id: "orig", title: "Plan", type: "core.note"))
        #expect(ItemPageView.conflictedCopyDetail(here, canOpen: true) == nil)
        #expect(ItemPageView.conflictedCopyDetail(here, canOpen: false) == "Open it from the main window.")
        #expect(ItemPageView.conflictedCopyDetail(.inBin, canOpen: false) == "The original is in the Bin.")
        #expect(ItemPageView.conflictedCopyDetail(.notOnThisMac, canOpen: true) == "The original isn’t on this Mac.")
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

    @Test func fileFactsShowOnlyWhatTheItemHolds() {
        #expect(ItemFileFacts.facts(properties: [:], pages: nil).isEmpty)
        let held: JSONObject = ["size_bytes": 2048, "width": 640, "height": 480, "duration": 75.5]
        let some = ItemFileFacts.facts(properties: held, pages: 3)
        #expect(some.map(\.label) == [ItemWords.size, ItemWords.pages, ItemWords.dimensions, ItemWords.length])
        #expect(some.last?.value == "1:15")
        #expect(some[2].value == ItemWords.dimensions(width: 640, height: 480))
    }

    @Test func fileFactsLeaveOutZeroPagesZeroLengthAndHalfADimension() {
        let held: JSONObject = ["size_bytes": 10, "width": 0, "height": 5, "duration": 0]
        let some = ItemFileFacts.facts(properties: held, pages: 0)
        #expect(some.map(\.label) == [ItemWords.size])
        #expect(ItemFileFacts.facts(properties: ["width": 5], pages: nil).isEmpty)
    }

    @Test func aFilesPropertiesAreReadOnlyForTypesThatAreFiles() {
        #expect(ItemFileFacts.names(for: ["core.file.audio", "core.file"]).contains("duration"))
        #expect(ItemFileFacts.names(for: ["core.note"]).isEmpty)
    }

    @Test func aPdfPageCountOfZeroIsNoCount() {
        let facts = ItemFileFactsModel()
        facts.setPages(12)
        #expect(facts.pages == 12)
        facts.setPages(0)
        #expect(facts.pages == nil)
        facts.setPages(3)
        facts.reset()
        #expect(facts.pages == nil)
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

    @Test func aFailedReadOfTheSameItemKeepsWhatWasShown() async {
        let backend = FakeBackend()
        backend.detail = ItemDetail(tags: ["trip"])
        let model = ItemDetailModel()
        await model.load("a", properties: [], from: backend)
        backend.detailFails = true
        await model.reload(from: backend)
        #expect(model.detail?.tags == ["trip"])
        await model.load("b", properties: [], from: backend)
        #expect(model.detail == nil)
    }

    @Test func theDetailOfAnotherItemIsNotShownForThisOne() async {
        let backend = FakeBackend()
        backend.detail = ItemDetail(tags: ["favorite"])
        let model = ItemDetailModel()
        await model.load("a", properties: [], from: backend)
        #expect(model.detail(for: "a")?.isFavourite == true)
        #expect(model.detail(for: "b") == nil)
    }

    @Test func aChangeOfTagsOrTypeReadsAtOnceButAMovedTimeWaits() async throws {
        let backend = FakeBackend()
        backend.detail = ItemDetail()
        let model = ItemDetailModel()
        let basis = ItemDetailModel.Basis(itemID: "a", type: "core.note", tags: [])
        await model.refresh(basis, properties: [], from: backend, settle: .seconds(60))
        #expect(backend.detailAsked.count == 1)

        var tagged = basis
        tagged.tags = ["trip"]
        await model.refresh(tagged, properties: [], from: backend, settle: .seconds(60))
        #expect(backend.detailAsked.count == 2)

        let waiting = Task { await model.refresh(tagged, properties: [], from: backend, settle: .seconds(60)) }
        for _ in 0..<20 { await Task.yield() }
        #expect(backend.detailAsked.count == 2)
        waiting.cancel()
        await waiting.value
        #expect(backend.detailAsked.count == 2)

        await model.refresh(tagged, properties: [], from: backend, settle: .milliseconds(10))
        #expect(backend.detailAsked.count == 3)
    }

    @Test func aReadThatFoundNothingIsNotWaitedFor() async {
        let backend = FakeBackend()
        backend.detailFails = true
        let model = ItemDetailModel()
        let basis = ItemDetailModel.Basis(itemID: "a", type: nil, tags: [])
        await model.refresh(basis, properties: [], from: backend, settle: .seconds(60))
        await model.refresh(basis, properties: [], from: backend, settle: .seconds(60))
        #expect(backend.detailAsked.count == 2)
    }

    @Test func theStarShowsTheChangeAtOnceForItsOwnItemOnly() async {
        let toggle = FavouriteToggle()
        let (gate, release) = AsyncStream<Void>.makeStream()
        let flipped = Task {
            await toggle.toggle(
                "a", read: false,
                set: { _ in
                    for await _ in gate { break }
                    return true
                }, reload: {})
        }
        while toggle.isOn("a", read: false) != true { await Task.yield() }
        #expect(toggle.isOn("a", read: false) == true)
        #expect(toggle.isOn("b", read: false) == false)
        #expect(toggle.isOn("b", read: nil) == nil)
        release.yield()
        await flipped.value
        #expect(toggle.isOn("a", read: false) == false)
    }

    @Test func aClickOnAnotherItemIsNotIgnoredWhileTheFirstIsBeingChanged() async {
        let toggle = FavouriteToggle()
        let (gate, release) = AsyncStream<Void>.makeStream()
        let first = Task {
            await toggle.toggle(
                "a", read: false,
                set: { _ in
                    for await _ in gate { break }
                    return true
                }, reload: {})
        }
        while toggle.isOn("a", read: false) != true { await Task.yield() }
        var asked: [Bool] = []
        await toggle.toggle(
            "b", read: true,
            set: { on in
                asked.append(on)
                return true
            }, reload: {})
        #expect(asked == [false])
        var again: [Bool] = []
        await toggle.toggle(
            "a", read: false,
            set: { on in
                again.append(on)
                return true
            }, reload: {})
        #expect(again.isEmpty)
        release.yield()
        await first.value
    }

    @Test func aFailedChangeTakesTheStarBack() async {
        let toggle = FavouriteToggle()
        await toggle.toggle("a", read: false, set: { _ in false }, reload: {})
        #expect(toggle.isOn("a", read: false) == false)
        var asked: [Bool] = []
        await toggle.toggle(
            "a", read: nil,
            set: { on in
                asked.append(on)
                return true
            }, reload: {})
        #expect(asked.isEmpty)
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

    @Test func aReloadKeepsAsManyMessagesAsWereShown() async {
        let backend = FakeBackend()
        let size = ConversationModel.pageSize
        func page(_ range: Range<Int>, next: String?) -> MessagePage {
            let messages = range.map { ConversationMessage(id: "\($0)", author: "Ana", text: "m", sentAt: nil) }
            return MessagePage(messages: messages, next: next)
        }
        backend.messagePages = [nil: page(0..<size, next: "c1"), "c1": page(size..<(2 * size), next: nil)]
        let model = ConversationModel()
        await model.load("conv", from: backend)
        await model.more(from: backend)
        #expect(model.messages.count == 2 * size)
        await model.load("conv", from: backend)
        #expect(model.messages.count == 2 * size)
        #expect(!model.hasMore)
    }

    @Test func aReloadThatFailsLeavesTheMessagesShown() async {
        let backend = FakeBackend()
        let message = ConversationMessage(id: "1", author: "Ana", text: "Hi", sentAt: nil)
        backend.messagePages = [nil: MessagePage(messages: [message])]
        let model = ConversationModel()
        await model.load("conv", from: backend)
        backend.messagesFail = true
        await model.load("conv", from: backend)
        #expect(model.state == .ready)
        #expect(model.messages.count == 1)
    }

    @Test func aPageReadForMoreIsDroppedWhenTheConversationWasReadAgainMeanwhile() async {
        let backend = FakeBackend()
        let first = ConversationMessage(id: "1", author: "Ana", text: "Hi", sentAt: nil)
        let second = ConversationMessage(id: "2", author: "Bo", text: "Late", sentAt: nil)
        backend.messagePages = [nil: MessagePage(messages: [first], next: "c1"), "c1": MessagePage(messages: [second])]
        let (gate, release) = AsyncStream<Void>.makeStream()
        backend.messageGates = ["c1": gate]
        let model = ConversationModel()
        await model.load("conv", from: backend)
        let more = Task { await model.more(from: backend) }
        while !backend.messagesAsked.contains("c1") { await Task.yield() }
        await model.load("conv", from: backend)
        release.yield()
        await more.value
        #expect(model.messages.map(\.id) == ["1"])
        #expect(model.hasMore)
        #expect(!model.isLoadingMore)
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
        #expect(await actions.setFavourite(true))
        #expect(await actions.setFavourite(false))
        #expect(rig.backend.applied.count == 2)
        #expect(rig.backend.applied[0].0 == .addTag("favorite"))
        #expect(rig.backend.applied[1].0 == .removeTag("favorite"))
        #expect(rig.backend.applied[0].1 == ["a"])
    }

    @Test func aFailedStarSaysSoAndASuccessfulOneSaysNothing() async {
        let rig = Rig()
        rig.backend.failing = ["a"]
        let actions = rig.model.itemActions(for: "a")
        #expect(await actions.setFavourite(true) == false)
        #expect(rig.model.notice?.kind == .problem)
        let quiet = Rig()
        #expect(await quiet.model.itemActions(for: "b").setFavourite(true))
        #expect(quiet.model.notice == nil)
    }
}
