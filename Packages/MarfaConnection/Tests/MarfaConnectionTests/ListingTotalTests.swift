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

    init(_ pages: [[Item]], gate: Gate? = nil) {
        held = Mutex(pages)
        self.gate = gate
    }

    func replace(_ pages: [[Item]]) { held.withLock { $0 = pages } }

    @Sendable func read(_ query: ItemQuery, _ cursor: String?) async throws -> ItemPage {
        await gate?.wait()
        let number = cursor.flatMap(Int.init) ?? 0
        return held.withLock { pages in
            guard pages.indices.contains(number) else { return ItemPage(items: [], next: nil) }
            return ItemPage(items: pages[number], next: pages.indices.contains(number + 1) ? String(number + 1) : nil)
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
    private func listing(_ pages: ScriptedPages, fake: FakeCopy) -> PagedListing {
        PagedListing(
            copy: fake.copy, query: ItemQuery(), details: RowDetails(copy: fake.copy, sources: SourceNames(load: nil)),
            following: .bin, settle: .milliseconds(1), reader: pages.read)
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
}
