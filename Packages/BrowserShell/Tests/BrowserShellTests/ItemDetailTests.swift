import BrowserCore
import BrowserDesign
import Foundation
import Marfa
import Observation
import TestSupport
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

    // MARK: File facts

    @Test func fileFactsShowOnlyWhatTheItemHolds() {
        #expect(ItemFileFacts.facts(properties: [:], pages: nil).isEmpty)
        let held: JSONObject = ["size_bytes": 2048, "width": 640, "height": 480, "duration": 75.5]
        let some = ItemFileFacts.facts(properties: held, pages: 3)
        #expect(
            some.map(\.label) == [
                ShellWords.size.string, ShellWords.pages.string, ShellWords.dimensions.string, ShellWords.length.string,
            ])
        #expect(some.last?.value == "1:15")
        #expect(some[2].value == ShellWords.pictureDimensions(width: 640, height: 480))
    }

    @Test func fileFactsLeaveOutZeroPagesZeroLengthAndHalfADimension() {
        let held: JSONObject = ["size_bytes": 10, "width": 0, "height": 5, "duration": 0]
        let some = ItemFileFacts.facts(properties: held, pages: 0)
        #expect(some.map(\.label) == [ShellWords.size.string])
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

    @Test func theLinksStayWhileTheyCannotBeReadAndAreReadAgainOnceTheyCan() async throws {
        let backend = FakeBackend()
        func links(_ id: String) -> [LinkGroup] {
            [LinkGroup(kind: .references, items: [RelatedItem(id: id, title: nil, type: "core.note")])]
        }
        backend.detail = ItemDetail(links: links("before"))
        let model = ItemDetailModel()
        await model.refresh(.init(itemID: "a", type: nil, tags: []), properties: [], from: backend)

        backend.detail = ItemDetail(tags: ["trip"], linksAreUnread: true)
        let refresh = Task {
            await model.refresh(.init(itemID: "a", type: nil, tags: ["trip"]), properties: [], from: backend)
        }
        try await reach { !backend.edgeListeners.isEmpty }
        #expect(model.detail?.tags == ["trip"])
        #expect(model.detail?.links == links("before"))

        backend.detail = ItemDetail(tags: ["trip"], links: links("after"))
        backend.changeEdges()
        await refresh.value
        #expect(model.detail?.links == links("after"))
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
        // The wait is 60 seconds, and a read that ignored it would show within this one.
        #expect(!(await eventually(timeout: .milliseconds(100)) { backend.detailAsked.count > 2 }))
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

    @Test func theStarShowsTheChangeAtOnceForItsOwnItemOnly() async throws {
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
        try await reach { toggle.isOn("a", read: false) == true }
        #expect(toggle.isOn("a", read: false) == true)
        #expect(toggle.isOn("b", read: false) == false)
        #expect(toggle.isOn("b", read: nil) == nil)
        release.yield()
        await flipped.value
        #expect(toggle.isOn("a", read: false) == false)
    }

    @Test func aClickOnAnotherItemIsNotIgnoredWhileTheFirstIsBeingChanged() async throws {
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
        try await reach { toggle.isOn("a", read: false) == true }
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

    @Test func anEmptyPageWithMoreToFollowIsNotTheLast() async {
        let backend = FakeBackend()
        let message = ConversationMessage(id: "1", author: "Ana", text: "Hi", sentAt: nil)
        backend.messagePages = [
            nil: MessagePage(messages: [], next: "c1"), "c1": MessagePage(messages: [message], next: "c2"),
        ]
        let model = ConversationModel()
        await model.load("conv", from: backend)
        #expect(model.messages.map(\.id) == ["1"])
        #expect(model.hasMore)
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

    @Test func aPageReadForMoreIsDroppedWhenTheConversationWasReadAgainMeanwhile() async throws {
        let backend = FakeBackend()
        let first = ConversationMessage(id: "1", author: "Ana", text: "Hi", sentAt: nil)
        let second = ConversationMessage(id: "2", author: "Bo", text: "Late", sentAt: nil)
        backend.messagePages = [nil: MessagePage(messages: [first], next: "c1"), "c1": MessagePage(messages: [second])]
        let (gate, release) = AsyncStream<Void>.makeStream()
        backend.messageGates = ["c1": gate]
        let model = ConversationModel()
        await model.load("conv", from: backend)
        let more = Task { await model.more(from: backend) }
        try await reach { backend.messagesAsked.contains("c1") }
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

    // MARK: A table's rows

    private static let tableColumns = [CardTable.Column("Category"), CardTable.Column("Amount", isNumber: true)]

    private func tableRow(_ id: String) -> TablePage.Row {
        TablePage.Row(id: id, cells: [.text("Row \(id)"), .number(Double(id) ?? 0)])
    }

    @Test func aTableIsReadAPageAtATimeUnderItsColumns() async {
        let backend = FakeBackend()
        backend.tablePages = [
            nil: TablePage(columns: Self.tableColumns, rows: [tableRow("1")], next: "c1"),
            "c1": TablePage(columns: Self.tableColumns, rows: [tableRow("2")]),
        ]
        let model = TableModel()
        await model.load("budget", from: backend)
        #expect(model.state == .ready)
        #expect(model.columns == Self.tableColumns)
        #expect(model.rows.map(\.id) == ["1"], "Only the first page is read.")
        #expect(model.hasMore)
        await model.more(from: backend)
        #expect(model.rows.map(\.id) == ["1", "2"])
        #expect(!model.hasMore)
        #expect(backend.tableAsked.map(\.cursor) == [nil, "c1"])
        #expect(backend.tableAsked.allSatisfy { $0.limit == TableModel.pageSize })
    }

    @Test func aTableReadAgainKeepsAsManyRowsAsWereShown() async {
        let backend = FakeBackend()
        let size = TableModel.pageSize
        let rows = (0..<(2 * size)).map { tableRow("\($0)") }
        backend.tablePages = [
            nil: TablePage(columns: Self.tableColumns, rows: Array(rows[..<size]), next: "c1"),
            "c1": TablePage(columns: Self.tableColumns, rows: Array(rows[size...])),
        ]
        let model = TableModel()
        await model.load("budget", from: backend)
        await model.more(from: backend)
        await model.load("budget", from: backend)
        #expect(model.rows.count == 2 * size)
        #expect(!model.hasMore)
    }

    @Test func aTableWithNoRowsOrNoColumnsIsReadyAndEmpty() async {
        let backend = FakeBackend()
        backend.tablePages = [nil: TablePage(columns: Self.tableColumns, rows: [])]
        let model = TableModel()
        await model.load("budget", from: backend)
        #expect(model.state == .ready)
        #expect(model.rows.isEmpty)
        #expect(!model.columns.isEmpty)

        backend.tablePages = [:]
        let unnamed = TableModel()
        await unnamed.load("plain", from: backend)
        #expect(unnamed.state == .ready)
        #expect(unnamed.columns.isEmpty)
    }

    @Test func aTableThatCannotBeReadSaysSo() async {
        let backend = FakeBackend()
        backend.tableFails = true
        let model = TableModel()
        await model.load("budget", from: backend)
        #expect(model.state == .failed)
        #expect(model.rows.isEmpty)
    }

    @Test func aTableInTheBinSaysItsRowsShowOnceRestoredAndNeverThatItHasNoColumns() async {
        let model = TableModel()
        #expect(TableItemPage.shown(inBin: true, model: model) == .inBin)
        let backend = FakeBackend()
        await model.load("plain", from: backend)
        #expect(TableItemPage.shown(inBin: false, model: model) == .noColumns)
        #expect(TableItemPage.shown(inBin: true, model: model) == .inBin)
        backend.tableFails = true
        await model.load("plain", from: backend)
        #expect(TableItemPage.shown(inBin: false, model: model) == .cantRead)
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

    @Test func theStarAddsAndTakesOffTheFavouriteTagThroughTheExistingActions() async throws {
        let rig = try Rig()
        let actions = rig.model.itemActions(for: "a")
        #expect(await actions.setFavourite(true))
        #expect(await actions.setFavourite(false))
        #expect(rig.backend.applied.count == 2)
        #expect(rig.backend.applied[0].0 == .addTag("favorite"))
        #expect(rig.backend.applied[1].0 == .removeTag("favorite"))
        #expect(rig.backend.applied[0].1 == ["a"])
    }

    @Test func aFailedStarSaysSoAndASuccessfulOneSaysNothing() async throws {
        let rig = try Rig()
        rig.backend.failing = ["a"]
        let actions = rig.model.itemActions(for: "a")
        #expect(await actions.setFavourite(true) == false)
        #expect(rig.model.notice?.kind == .problem)
        let quiet = try Rig()
        #expect(await quiet.model.itemActions(for: "b").setFavourite(true))
        #expect(quiet.model.notice == nil)
    }
}
