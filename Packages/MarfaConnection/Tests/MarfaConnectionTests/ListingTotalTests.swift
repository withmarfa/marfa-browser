import BrowserCore
import Foundation
import Marfa
import MarfaTesting
import Synchronization
import TestSupport
import Testing

@testable import MarfaConnection

/// The Marfa's pages, which a test changes while a list is open.
///
/// The page answer carries no total.
private final class ScriptedPages: Sendable {
    private let held: Mutex<[[Item]]>
    private let gate: Gate?
    private let completeness: Mutex<Completeness>

    init(_ pages: [[Item]], gate: Gate? = nil, completeness: Completeness = .complete) {
        held = Mutex(pages)
        self.gate = gate
        self.completeness = Mutex(completeness)
    }

    func become(_ completeness: Completeness) { self.completeness.withLock { $0 = completeness } }

    func replace(_ pages: [[Item]]) { held.withLock { $0 = pages } }

    @Sendable func read(_ query: ItemQuery, _ cursor: String?) async throws -> ItemPage {
        await gate?.wait()
        let number = cursor.flatMap(Int.init) ?? 0
        let completeness = completeness.withLock { $0 }
        return held.withLock { pages in
            guard pages.indices.contains(number) else { return ItemPage(items: [], next: nil) }
            return ItemPage(
                items: pages[number], next: pages.indices.contains(number + 1) ? String(number + 1) : nil,
                completeness: completeness)
        }
    }

    static func items(_ range: Range<Int>) -> [Item] {
        range.map { Fixtures.item("i\($0)", title: "i\($0)") }
    }
}

/// What a Bin's or a saved view's title may count: the items the list holds once it has read its last page, and no
/// number before.
@MainActor
struct ListingTotalTests {
    private func listing(
        _ pages: ScriptedPages, fake: FakeCopy, counting: PagedListing.Counter? = nil
    ) -> PagedListing {
        PagedListing(
            copy: fake.copy, query: ItemQuery(), details: RowDetails(copy: fake.copy, sources: SourceNames(load: nil)),
            following: .bin, settle: .milliseconds(1), counting: counting, reader: pages.read)
    }

    private func readAll(_ listing: PagedListing) async {
        while listing.hasMore {
            let before = listing.count
            listing.prefetch(0..<listing.count)
            #expect(await eventually { listing.count > before || !listing.hasMore })
        }
    }

    @Test func aListHasNoTotalBeforeItsFirstPageLands() async throws {
        let gate = Gate()
        let pages = ScriptedPages([ScriptedPages.items(0..<3)], gate: gate)
        let list = listing(pages, fake: Fixtures.fake([]))
        #expect(list.total == nil, "Nothing read is not an empty list.")
        gate.open()
        await until { list.total != nil }
        #expect(list.total == 3)
    }

    @Test func anEmptyBinHasATotalOfZero() async throws {
        let list = listing(ScriptedPages([[]]), fake: Fixtures.fake([]))
        await until { !list.isLoading && list.total != nil }
        #expect(list.total == 0)
    }

    @Test func aListOfExactlyOnePageHasItsTotal() async throws {
        let list = listing(ScriptedPages([ScriptedPages.items(0..<5)]), fake: Fixtures.fake([]))
        await until { list.total != nil }
        #expect(list.total == 5)
    }

    @Test func aListOfSeveralPagesHasNoTotalUntilItsLastPageIsRead() async throws {
        let pages = ScriptedPages([
            ScriptedPages.items(0..<30), ScriptedPages.items(30..<60), ScriptedPages.items(60..<70),
        ])
        let list = listing(pages, fake: Fixtures.fake([]))
        await until { list.count == 30 && !list.isLoading }
        #expect(list.total == nil, "30 rows read of 70 is not the total.")
        await readAll(list)
        #expect(list.count == 70)
        #expect(list.total == 70)
    }

    @Test func theTotalFollowsAnItemDeletedFromTheBinWhileItIsOpen() async throws {
        let pages = ScriptedPages([ScriptedPages.items(0..<4)])
        let fake = Fixtures.fake([])
        let list = listing(pages, fake: fake)
        await until { list.total == 4 }
        pages.replace([ScriptedPages.items(0..<3)])
        fake.sendUpdate(CopyUpdate(reread: .everything, connection: .following))
        await until { list.total == 3 }
    }

    @Test func theTotalFollowsAnItemRestoredFromTheBinWhileItIsOpen() async throws {
        let pages = ScriptedPages([ScriptedPages.items(0..<4)])
        let fake = Fixtures.fake([])
        let list = listing(pages, fake: fake)
        await until { list.total == 4 }
        pages.replace([ScriptedPages.items(0..<5)])
        fake.sendUpdate(CopyUpdate(reread: .everything, connection: .following))
        await until { list.total == 5 }
    }

    @Test func aListReadAgainThatHasNotReachedItsEndShowsNoNumber() async throws {
        let pages = ScriptedPages([ScriptedPages.items(0..<30), ScriptedPages.items(30..<40)])
        let fake = Fixtures.fake([])
        let list = listing(pages, fake: fake)
        await until { list.count == 30 && !list.isLoading }
        await readAll(list)
        #expect(list.total == 40)
        // Pages grow past what was read: the reread keeps 40 rows, and the new last page is not reached.
        pages.replace([
            ScriptedPages.items(0..<30), ScriptedPages.items(30..<60), ScriptedPages.items(60..<70),
        ])
        fake.sendUpdate(CopyUpdate(reread: .everything, connection: .following))
        await until { list.count == 60 && !list.isLoading }
        #expect(list.total == nil)
    }

    // MARK: A total the server counts

    @Test func aBinThatCountsShowsItsTotalWithOnlyItsFirstPageRead() async throws {
        let pages = ScriptedPages([ScriptedPages.items(0..<30), ScriptedPages.items(30..<60)])
        let list = listing(pages, fake: Fixtures.fake([])) { _ in 60 }
        await until { list.count == 30 && !list.isLoading }
        #expect(list.hasMore)
        #expect(list.total == 60)
    }

    @Test func aBinHasNoTotalBeforeItsFirstReadEvenWhenTheCountIsReady() async throws {
        let gate = Gate()
        let pages = ScriptedPages([ScriptedPages.items(0..<30), ScriptedPages.items(30..<60)], gate: gate)
        let list = listing(pages, fake: Fixtures.fake([])) { _ in 60 }
        #expect(list.total == nil)
        gate.open()
        await until { list.total == 60 }
    }

    @Test func aCountThatHangsDoesNotHoldTheRowsBack() async throws {
        let pages = ScriptedPages([ScriptedPages.items(0..<30), ScriptedPages.items(30..<60)])
        let list = listing(pages, fake: Fixtures.fake([])) { _ in
            try await Task.sleep(for: .seconds(600))
            return 60
        }
        await until { list.count == 30 && !list.isLoading }
        #expect(list.total == nil, "The number waits for the count; the rows do not.")
        #expect(list.row(at: 0) != nil)
    }

    @Test func aCountThatLandsAfterTheRowsGivesTheNumber() async throws {
        let gate = Gate()
        let pages = ScriptedPages([ScriptedPages.items(0..<30), ScriptedPages.items(30..<60)])
        let list = listing(pages, fake: Fixtures.fake([])) { _ in
            await gate.wait()
            return 60
        }
        await until { list.count == 30 && !list.isLoading }
        #expect(list.total == nil)
        gate.open()
        await until { list.total == 60 }
    }

    @Test func aCountFromAReadThatWasReadAgainIsDropped() async throws {
        let gate = Gate()
        let fake = Fixtures.fake([])
        let asked = Mutex(0)
        let pages = ScriptedPages([ScriptedPages.items(0..<30), ScriptedPages.items(30..<60)])
        let list = listing(pages, fake: fake) { _ in
            let which = asked.withLock { n -> Int in
                n += 1
                return n
            }
            if which == 1 {
                await gate.wait()
                return 10
            }
            return 60
        }
        await until { list.count == 30 && !list.isLoading }
        fake.sendUpdate(CopyUpdate(reread: .everything, connection: .following))
        await until { list.total == 60 }
        gate.open()
        try await Task.sleep(for: .milliseconds(50))
        #expect(list.total == 60, "The first read's count answers late and must not replace the newer one.")
    }

    @Test func aCountThatFailsGivesNoNumberNotTheRowsReadSoFar() async throws {
        let pages = ScriptedPages([ScriptedPages.items(0..<30), ScriptedPages.items(30..<60)])
        let list = listing(pages, fake: Fixtures.fake([])) { _ in throw MarfaError.noConnection(message: "offline") }
        await until { list.count == 30 && !list.isLoading }
        #expect(list.total == nil)
        await readAll(list)
        #expect(list.total == 60, "The last page read is the whole Bin, whatever the count said.")
    }

    @Test func theCountIsAskedAgainWhenAnItemEntersOrLeavesTheBin() async throws {
        let pages = ScriptedPages([ScriptedPages.items(0..<30), ScriptedPages.items(30..<60)])
        let fake = Fixtures.fake([])
        let counts = Mutex(60)
        let list = listing(pages, fake: fake) { _ in counts.withLock { $0 } }
        await until { list.total == 60 }
        counts.withLock { $0 = 61 }
        fake.sendUpdate(CopyUpdate(reread: .everything, connection: .following))
        await until { list.total == 61 }
    }

    @Test func aCountThatFailsOnTheSecondReadDropsTheOldNumber() async throws {
        let pages = ScriptedPages([ScriptedPages.items(0..<30), ScriptedPages.items(30..<60)])
        let fake = Fixtures.fake([])
        let fails = Mutex(false)
        let list = listing(pages, fake: fake) { _ in
            if fails.withLock({ $0 }) { throw MarfaError.noConnection(message: "offline") }
            return 60
        }
        await until { list.total == 60 }
        fails.withLock { $0 = true }
        fake.sendUpdate(CopyUpdate(reread: .everything, connection: .following))
        await until { list.total == nil && !list.isLoading }
        #expect(list.count == 30)
    }

    // MARK: A list the copy is still filling

    @Test func aListReadFromAPartialCopyHasNoTotalEvenAtItsLastPage() async throws {
        let pages = ScriptedPages([ScriptedPages.items(0..<5)], completeness: .partial)
        let fake = Fixtures.fake([])
        let list = listing(pages, fake: fake) { _ in 5 }
        await until { list.count == 5 && !list.isLoading }
        #expect(list.total == nil)
        pages.become(.complete)
        fake.sendUpdate(CopyUpdate(reread: .everything, connection: .following))
        await until { list.total == 5 }
    }
}

/// What the Bin asks the Marfa to count, which must be what the Bin lists.
struct BinCountTests {
    @Test func theCountTakesEveryTrashedItemHiddenTypesToo() {
        let filters = MarfaData.binStats
        #expect(filters.states == [.trashed])
        #expect(filters.includeHidden, "The Bin lists a trashed app item, which a count leaves out by default.")
        #expect(filters.types == nil)
    }
}
