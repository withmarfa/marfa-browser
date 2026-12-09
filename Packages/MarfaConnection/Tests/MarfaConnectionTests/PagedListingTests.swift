import BrowserCore
import Foundation
import Marfa
import MarfaTesting
import Synchronization
import Testing

@testable import MarfaConnection

/// A reader of pages that holds each read of the second page until a test releases it.
private final class HeldReads: Sendable {
    private struct State {
        var firstPageReads = 0
        var secondPageGates: [Gate] = []
        var secondPageReturned = 0
    }

    private let state = Mutex(State())
    /// Holds each read of the first page from this one on (counting from 1) until the test opens it.
    private let holdFirstPageFrom: Int?
    let firstPageGate = Gate()

    init(holdFirstPageFrom: Int? = nil) {
        self.holdFirstPageFrom = holdFirstPageFrom
    }

    static let first = (0..<30).map { Fixtures.item("a\($0)", title: "a\($0)") }
    static let second = (0..<10).map { Fixtures.item("b\($0)", title: "b\($0)") }

    var firstPageReads: Int { state.withLock { $0.firstPageReads } }
    var secondPageReads: Int { state.withLock { $0.secondPageGates.count } }
    var secondPageReturned: Int { state.withLock { $0.secondPageReturned } }

    func release(read index: Int) {
        let gate = state.withLock { $0.secondPageGates.indices.contains(index) ? $0.secondPageGates[index] : nil }
        gate?.open()
    }

    @Sendable func read(_ query: ItemQuery, _ cursor: String?) async throws -> ItemPage {
        guard cursor != nil else {
            let number = state.withLock { state -> Int in
                state.firstPageReads += 1
                return state.firstPageReads
            }
            if let holdFirstPageFrom, number >= holdFirstPageFrom { await firstPageGate.wait() }
            return ItemPage(items: Self.first, next: "second")
        }
        let gate = Gate()
        state.withLock { $0.secondPageGates.append(gate) }
        await gate.wait()
        state.withLock { $0.secondPageReturned += 1 }
        return ItemPage(items: Self.second, next: nil)
    }
}

@MainActor
struct PagedListingTests {
    @Test func aPageIsAppendedOnceWhenAReadOfItFinishesAfterAReread() async throws {
        let fake = Fixtures.fake(HeldReads.first)
        let reads = HeldReads()
        let listing = PagedListing(
            copy: fake.copy, query: ItemQuery(), details: RowDetails(copy: fake.copy, sources: SourceNames(load: nil)),
            following: .items, reader: reads.read)
        // The copy's opening update reads from the start once more; the steps below start after it.
        #expect(await eventually { reads.firstPageReads == 2 && !listing.isLoading })
        #expect(listing.count == 30)

        // A read of the second page starts and waits on the network.
        listing.prefetch(0..<30)
        #expect(await eventually { reads.secondPageReads == 1 })

        // A change reads the list again from the start, and the newer read of the second page starts.
        fake.sendUpdate(CopyUpdate(reread: .everything, connection: .following))
        #expect(await eventually { reads.firstPageReads == 3 && !listing.isLoading })
        listing.prefetch(0..<30)
        #expect(await eventually { reads.secondPageReads == 2 })

        // The older read answers while the newer one still waits, and the rows are asked for again.
        reads.release(read: 0)
        #expect(await eventually { reads.secondPageReturned == 1 })
        await Task.yield()
        listing.prefetch(0..<30)
        await Task.yield()

        // Whatever reads of the second page there are now answer.
        reads.release(read: 1)
        reads.release(read: 2)
        #expect(await eventually { reads.secondPageReturned == reads.secondPageReads && !listing.isLoading })
        await Task.yield()

        let ids = (0..<listing.count).compactMap { listing.id(at: $0) }
        #expect(Set(ids).count == ids.count, "No item appears twice.")
        #expect(ids == (HeldReads.first + HeldReads.second).map(\.id))
    }

    @Test func aPageReadStartedBeforeARereadLandsIsNotAppendedToTheNewList() async throws {
        let fake = Fixtures.fake(HeldReads.first)
        let reads = HeldReads(holdFirstPageFrom: 3)
        let listing = PagedListing(
            copy: fake.copy, query: ItemQuery(), details: RowDetails(copy: fake.copy, sources: SourceNames(load: nil)),
            following: .items, reader: reads.read)
        #expect(await eventually { reads.firstPageReads == 2 && !listing.isLoading })
        #expect(listing.count == 30)

        // A change reads the list again from the start, and that read waits on the network.
        fake.sendUpdate(CopyUpdate(reread: .everything, connection: .following))
        #expect(await eventually { reads.firstPageReads == 3 })

        // Meanwhile the rows near the end of the old list are read, which reads its second page.
        listing.prefetch(0..<30)
        #expect(await eventually { reads.secondPageReads == 1 })

        // The new list lands, and its own second page is read.
        reads.firstPageGate.open()
        #expect(await eventually { !listing.isLoading })
        await Task.yield()
        listing.prefetch(0..<30)
        #expect(await eventually { reads.secondPageReads == 2 })

        // The new list's read answers first, then the old one.
        reads.release(read: 1)
        #expect(await eventually { reads.secondPageReturned == 1 && listing.count == 40 })
        reads.release(read: 0)
        #expect(await eventually { reads.secondPageReturned == 2 })
        await Task.yield()
        await Task.yield()

        let ids = (0..<listing.count).compactMap { listing.id(at: $0) }
        #expect(ids == (HeldReads.first + HeldReads.second).map(\.id))
    }
}
