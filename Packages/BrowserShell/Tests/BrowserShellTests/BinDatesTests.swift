import AppKit
import BrowserCore
import Foundation
import Marfa
import TestSupport
import Testing

@testable import BrowserShell

/// The dates the Marfa gives for deleting the Bin's items for good, and what the Expires column shows without one.
@MainActor
struct BinDatesTests {
    private static let now = Date(timeIntervalSince1970: 1_800_000_000)

    /// Midday `days` from now, well clear of the day's ends whatever the time zone does.
    private static func date(in days: Double) -> Date { now.addingTimeInterval(days * 86_400) }

    /// An item that went to the Bin `daysAgo` days ago.
    private static func binned(_ id: String, daysAgo: Double = 10) -> ItemRow {
        .make(id, state: .trashed, updated: date(in: -daysAgo))
    }

    /// The Bin with the rows of `screen` on screen, before it has read how long it keeps an item.
    private func opened(_ rows: [ItemRow], screen: Range<Int>? = nil) throws -> (Rig, FakeListing) {
        let rig = try Rig(place: .bin)
        rig.backend.retention = 60
        rig.source.serverBin = rows
        rig.model.page.now = { Self.now }
        rig.model.sync()
        rig.model.page.rowsOnScreen(Set(screen ?? rows.indices))
        return (rig, try #require(rig.source.placed.last?.listing))
    }

    /// The setting is read, as the Bin's header does as it shows, and every date it leads to.
    private func readSetting(_ rig: Rig) async {
        await rig.model.page.readBinRetention()
        await rig.model.page.binDates.reading?.value
    }

    private func scroll(_ rig: Rig, to rows: Range<Int>) async {
        rig.model.page.rowsOnScreen(Set(rows))
        await rig.model.page.binDates.reading?.value
    }

    /// The list has read again, as it does after a change to the Bin.
    private func listReads(_ rig: Rig) async {
        rig.model.page.askForScreen()
        await rig.model.page.binDates.reading?.value
    }

    /// The date the Marfa gave the first row, where it gave one.
    private func given(_ rig: Rig) throws -> Date? {
        rig.model.page.binDates.date(of: try #require(rig.model.page.listing?.row(at: 0)))
    }

    /// What the Expires column shows in the row at `index`, which VoiceOver reads last of the row.
    private func expires(_ rig: Rig, _ index: Int = 0) throws -> String {
        let row = try #require(rig.model.page.listing?.row(at: index))
        let date = rig.model.page.binDates.date(of: row)
        let columns = RowColumns(model: rig.model)
        let shown = try #require(columns.expires(row, deletionDate: date))
        let spoken = columns.spoken(row, names: rig.marfa.catalog.typeNames, deletionDate: date)
        #expect(spoken.hasSuffix(", \(shown)"), "VoiceOver reads \(spoken).")
        return shown
    }

    @Test func anItemPastItsRetentionShowsTheLaterDateTheMarfaGives() async throws {
        let (rig, _) = try opened([Self.binned("back", daysAgo: 200), Self.binned("plain")])
        rig.backend.deletionDates = ["back": Self.date(in: 45), "plain": Self.date(in: 50)]
        rig.model.sync()
        #expect(try given(rig) == nil)

        await readSetting(rig)

        #expect(try expires(rig, 0) == "In 45 days", "The deleted date alone says today.")
        #expect(try expires(rig, 1) == "In 50 days")
    }

    @Test func aDateTheMarfaGivesThatHasPassedShowsToday() async throws {
        let (rig, _) = try opened([Self.binned("due", daysAgo: 1)])
        rig.backend.deletionDates = ["due": Self.date(in: -3)]
        await readSetting(rig)
        #expect(try expires(rig) == "Today")
    }

    @Test func anItemWithNoDateIsWorkedOutFromItsDeletedDateAndNotAskedForAgain() async throws {
        let (rig, _) = try opened([Self.binned("none", daysAgo: 10), Self.binned("late", daysAgo: 90)])
        await readSetting(rig)
        #expect(rig.backend.datesAsked == [["none", "late"]])
        #expect(try expires(rig, 0) == "In 50 days")
        #expect(try expires(rig, 1) == "Today")

        await listReads(rig)
        #expect(rig.backend.datesAsked.count == 1)
    }

    @Test func theDateIsWorkedOutUntilTheAnswerArrives() async throws {
        let (rig, _) = try opened([Self.binned("back", daysAgo: 200)])
        rig.backend.deletionDates = ["back": Self.date(in: 45)]
        let (gate, open) = AsyncStream<Void>.makeStream()
        rig.backend.datesGate = gate
        await rig.model.page.readBinRetention()
        try await reach { !rig.backend.datesAsked.isEmpty }
        #expect(try expires(rig) == "Today")

        open.finish()
        await rig.model.page.binDates.reading?.value
        #expect(try expires(rig) == "In 45 days")
    }

    /// A sign-in without the permission, and a Marfa too old to know the question.
    @Test(arguments: [
        MarfaError.forbidden(code: "forbidden", message: "The key may not purge.", server: nil),
        .validation(code: "validation_error", message: "ids is not known.", details: nil, server: nil),
    ])
    func aRefusalIsAskedOnceAVisitAndSaysNothing(refusal: MarfaError) async throws {
        let (rig, listing) = try opened([Self.binned("a")], screen: 0..<1)
        rig.backend.datesFailure = refusal
        await readSetting(rig)
        #expect(rig.backend.datesAsked.count == 1)
        #expect(try expires(rig) == "In 50 days")

        listing.fixedCount = 3_000
        for first in stride(from: 0, to: 2_900, by: 40) { await scroll(rig, to: first..<first + 30) }
        await listReads(rig)
        await readSetting(rig)
        #expect(rig.backend.datesAsked.count == 1, "Neither a scroll nor a new read of the list asks again.")
        #expect(rig.model.notice == nil)

        rig.backend.datesFailure = nil
        rig.model.go(to: .allItems)
        rig.model.go(to: .bin)
        await scroll(rig, to: 0..<1)
        #expect(rig.backend.datesAsked.count == 2, "Another visit asks again, once.")
    }

    @Test func aMarfaOutOfReachIsAskedAgainOnceTheListHasReadFromIt() async throws {
        let (rig, listing) = try opened((0..<3_000).map { Self.binned("r\($0)", daysAgo: 200) }, screen: 0..<1)
        rig.backend.deletionDates = ["r0": Self.date(in: 45)]
        rig.backend.datesFailure = MarfaError.noConnection(message: "The server cannot be reached.")
        await readSetting(rig)
        for first in stride(from: 0, to: 2_900, by: 40) { await scroll(rig, to: first..<first + 30) }
        await scroll(rig, to: 0..<1)
        #expect(rig.backend.datesAsked.count == 1)

        listing.error = MarfaError.noConnection(message: "The server cannot be reached.")
        await listReads(rig)
        #expect(rig.backend.datesAsked.count == 1, "The list could not read either.")

        listing.error = nil
        rig.backend.datesFailure = nil
        await listReads(rig)
        #expect(rig.backend.datesAsked.count == 2)
        #expect(try expires(rig) == "In 45 days")
        #expect(rig.model.notice == nil)
    }

    @Test func eachRowIsAskedForOnceWhileScrollingBackAndForth() async throws {
        let (rig, listing) = try opened([], screen: 0..<1)
        listing.fixedCount = 400
        for first in Array(stride(from: 0, to: 370, by: 7)) + Array(stride(from: 370, through: 0, by: -7)) {
            await scroll(rig, to: first..<first + 30)
            await readSetting(rig)
        }
        let asked = rig.backend.datesAsked.flatMap(\.self)
        #expect(asked.count == 400)
        #expect(Set(asked).count == 400)
        #expect(rig.backend.datesAsked.count == 8, "They are read a page of rows at a time.")
    }

    @Test func aBinOfThousandsAsksOnlyForTheRowsAroundTheScreen() async throws {
        let (rig, listing) = try opened([], screen: 0..<1)
        listing.fixedCount = 5_000
        rig.model.page.rowsOnScreen(Set(2_010..<2_040))
        await readSetting(rig)
        let around = Set((1_950..<2_100).map { "id-\($0)" })
        #expect(Set(rig.backend.datesAsked.flatMap(\.self)) == around, "The pages the screen and its margin touch.")
        #expect(rig.backend.datesAsked.allSatisfy { $0.count <= 50 })
    }

    @Test func aFastScrollAsksOnlyForWhereItStops() async throws {
        let (rig, listing) = try opened([], screen: 0..<1)
        listing.fixedCount = 5_000
        let (gate, open) = AsyncStream<Void>.makeStream()
        rig.backend.datesGate = gate
        await rig.model.page.readBinRetention()
        try await reach { rig.backend.datesAsked.count == 1 }

        for first in stride(from: 100, through: 4_900, by: 100) {
            rig.model.page.rowsOnScreen(Set(first..<first + 30))
        }
        #expect(rig.backend.datesAsked.count == 1, "One request is out at a time.")
        open.finish()
        await rig.model.page.binDates.reading?.value
        #expect(
            Set(rig.backend.datesAsked.dropFirst().flatMap(\.self)) == Set((4_850..<5_000).map { "id-\($0)" }))
    }

    @Test func anItemBinnedAgainDropsItsOldDateAndIsAskedForAgain() async throws {
        let (rig, listing) = try opened([Self.binned("x", daysAgo: 200), Self.binned("y")])
        rig.backend.deletionDates = ["x": Self.date(in: 5), "y": Self.date(in: 50)]
        await readSetting(rig)
        #expect(try expires(rig) == "In 5 days")

        // Restored and binned again on another device, which leaves the item at its version.
        listing.rows[0] = Self.binned("x", daysAgo: 0)
        rig.backend.deletionDates["x"] = Self.date(in: 60)
        #expect(try given(rig) == nil, "The old date goes with the old time in the Bin.")

        await listReads(rig)
        #expect(try expires(rig) == "In 60 days")
        #expect(rig.backend.datesAsked == [["x", "y"], ["x"]], "Nothing about the other changed.")
    }

    @Test func anItemThatLeftTheBinAndCameBackFromABackupIsAskedForAgain() async throws {
        let (rig, listing) = try opened([Self.binned("x", daysAgo: 55), Self.binned("y")])
        rig.backend.deletionDates = ["x": Self.date(in: 5), "y": Self.date(in: 50)]
        await readSetting(rig)

        // Deleted for good, then back from a backup at the version and the deleted date it had.
        let x = listing.rows.removeFirst()
        await listReads(rig)
        listing.rows.insert(x, at: 0)
        rig.backend.deletionDates["x"] = Self.date(in: 60)
        await listReads(rig)

        #expect(try expires(rig) == "In 60 days")
        #expect(rig.backend.datesAsked == [["x", "y"], ["x"]])
    }

    @Test func leavingTheBinForgetsItsDatesAndComingBackAsksForTheRowsOnScreen() async throws {
        let (rig, listing) = try opened([], screen: 0..<1)
        listing.fixedCount = 300
        rig.backend.deletionDates = ["x": Self.date(in: 5)]
        await readSetting(rig)
        await scroll(rig, to: 200..<230)
        #expect(rig.backend.datesAsked.count == 4)

        rig.model.go(to: .allItems)
        rig.model.page.rowsOnScreen([0, 1])
        await readSetting(rig)
        #expect(rig.backend.datesAsked.count == 4, "No other place asks.")

        rig.source.serverBin = [Self.binned("x", daysAgo: 200)]
        rig.model.go(to: .bin)
        #expect(try given(rig) == nil)
        await scroll(rig, to: 0..<1)
        #expect(rig.backend.datesAsked.last == ["x"])
        #expect(rig.backend.datesAsked.count == 5)
        #expect(try expires(rig) == "In 5 days")
    }

    @Test func aRequestLetGoOfBeforeItWasSentLeavesTheNextOneToAsk() async throws {
        let (rig, _) = try opened([Self.binned("x")])
        rig.backend.deletionDates = ["x": Self.date(in: 45)]
        await readSetting(rig)
        for _ in 0..<3 {
            rig.model.go(to: .allItems)
            rig.model.go(to: .bin)
            rig.model.page.askForScreen()
        }
        await rig.model.page.binDates.reading?.value
        #expect(rig.backend.datesAsked.count == 2, "The Bin came back three times before anything could be sent.")
        #expect(try expires(rig) == "In 45 days")
    }

    @Test func aChangeOfTheSettingDropsEveryDateAndTheSameSettingKeepsThem() async throws {
        let (rig, _) = try opened([Self.binned("x")])
        rig.backend.deletionDates = ["x": Self.date(in: 50)]
        await readSetting(rig)
        await readSetting(rig)
        #expect(rig.backend.datesAsked.count == 1)
        #expect(try expires(rig) == "In 50 days")

        rig.backend.retention = 30
        rig.backend.deletionDates = ["x": Self.date(in: 20)]
        await rig.model.page.readBinRetention()
        #expect(try given(rig) == nil)
        await rig.model.page.binDates.reading?.value
        #expect(try expires(rig) == "In 20 days")
        #expect(rig.backend.datesAsked.count == 2)
    }

    @Test func anAnswerFromBeforeAChangeOfTheSettingIsNotTaken() async throws {
        let (rig, _) = try opened([Self.binned("x")])
        rig.backend.deletionDates = ["x": Self.date(in: 50)]
        let (gate, open) = AsyncStream<Void>.makeStream()
        rig.backend.datesGate = gate
        await rig.model.page.readBinRetention()
        try await reach { rig.backend.datesAsked.count == 1 }
        let old = rig.model.page.binDates.reading

        rig.backend.datesGate = nil
        rig.backend.retention = 30
        rig.backend.deletionDates = ["x": Self.date(in: 20)]
        await readSetting(rig)
        open.finish()
        await old?.value

        #expect(try expires(rig) == "In 20 days")
        #expect(rig.backend.datesAsked.count == 2)
    }

    @Test func aReadOfTheSettingThePageLetGoOfChangesNothing() async throws {
        let (rig, _) = try opened([Self.binned("x")])
        await readSetting(rig)
        rig.backend.retention = nil
        let read = Task { await rig.model.page.readBinRetention() }
        read.cancel()
        await read.value
        #expect(rig.model.page.binRetentionDays == 60)
    }

    @Test(arguments: [0, nil] as [Int?])
    func nothingIsAskedWhileNothingIsKnownToExpire(retention: Int?) async throws {
        let (rig, _) = try opened([Self.binned("x")])
        rig.backend.retention = retention
        await readSetting(rig)
        #expect(rig.backend.datesAsked.isEmpty)
    }

    @Test func theGalleryShowsNoDateSoItAsksForNone() async throws {
        let (rig, _) = try opened([Self.binned("x")])
        rig.model.page.display = .gallery
        await readSetting(rig)
        await listReads(rig)
        #expect(rig.backend.datesAsked.isEmpty)

        rig.model.page.display = .list
        await listReads(rig)
        #expect(rig.backend.datesAsked == [["x"]])
    }
}

extension RealWindowTests {
    /// The Bin in a real window that is made but never shown, as the dates of its rows arrive.
    @MainActor @Suite(.serialized) struct BinDatesWindowTests {
        @Test func aDateThatArrivesChangesTheRowsWordsAndMovesNothing() async throws {
            let binned = Date.now.addingTimeInterval(-200 * 86_400)
            let rows = (0..<300).map { ItemRow.make("r\($0)", title: "Row \($0)", state: .trashed, updated: binned) }
            let rig = try Rig(world: rows, place: .bin)
            rig.backend.retention = 60
            rig.backend.deletionDates = Dictionary(
                uniqueKeysWithValues: rows.map { ($0.id, Date.now.addingTimeInterval(45.5 * 86_400)) })
            let (gate, open) = AsyncStream<Void>.makeStream()
            rig.backend.datesGate = gate
            let window = ListWindow(rig)
            defer { window.close() }
            try await window.settle()
            rig.model.sync()
            try await window.settle { rig.model.page.listing != nil }
            window.press(ListWindow.Key.end)
            try await window.settle { rig.model.page.viewport.visible.contains(299) && !rig.backend.datesAsked.isEmpty }
            let tree = AccessibilityTree(root: try #require(window.window.contentView))
            func lastRow() -> String? { tree.nodes.map(\.name).first { $0.hasPrefix("Row 299,") } }
            try await window.settle { lastRow()?.hasSuffix(", Today") == true }
            let before = try #require(window.scrollOffset)
            let visible = rig.model.page.viewport.visible

            open.finish()
            try await window.settle { lastRow()?.hasSuffix(" days") == true }

            #expect(window.scrollOffset == before)
            #expect(rig.model.page.viewport.visible == visible)
            #expect(rig.backend.datesAsked.count <= 5, "\(rig.backend.datesAsked.map(\.count))")
        }
    }
}
