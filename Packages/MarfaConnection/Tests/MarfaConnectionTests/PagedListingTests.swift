import BrowserCore
import Foundation
import Marfa
import MarfaTesting
import Synchronization
import TestSupport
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
    /// Whether a read of the second page answers at once, with no gate.
    private let answersSecondPage: Bool
    let firstPageGate = Gate()
    /// Gives a value when a read of the first page starts that ``firstPageGate`` holds.
    let holding: AsyncStream<Void>
    private let held: AsyncStream<Void>.Continuation

    /// What a read of the second page does, as it does it.
    enum SecondPage: Sendable {
        case started
        case returned
    }

    let secondPageEvents: AsyncStream<SecondPage>
    private let secondPageEvent: AsyncStream<SecondPage>.Continuation

    init(holdFirstPageFrom: Int? = nil, answersSecondPage: Bool = false) {
        self.holdFirstPageFrom = holdFirstPageFrom
        self.answersSecondPage = answersSecondPage
        (secondPageEvents, secondPageEvent) = AsyncStream.makeStream(of: SecondPage.self)
        (holding, held) = AsyncStream.makeStream(of: Void.self)
    }

    static let first = (0..<30).map { Fixtures.item("a\($0)", title: "a\($0)") }
    static let second = (0..<10).map { Fixtures.item("b\($0)", title: "b\($0)") }

    var firstPageReads: Int { state.withLock { $0.firstPageReads } }
    var secondPageReads: Int { state.withLock { $0.secondPageGates.count } }
    var secondPageReturned: Int { state.withLock { $0.secondPageReturned } }

    @MainActor func release(read index: Int) {
        let gate = state.withLock { $0.secondPageGates.indices.contains(index) ? $0.secondPageGates[index] : nil }
        gate?.open()
    }

    @Sendable func read(_ query: ItemQuery, _ cursor: String?) async throws -> ItemPage {
        guard cursor != nil else {
            let number = state.withLock { state -> Int in
                state.firstPageReads += 1
                return state.firstPageReads
            }
            if let holdFirstPageFrom, number >= holdFirstPageFrom {
                held.yield()
                await firstPageGate.wait()
            }
            return ItemPage(items: Self.first, next: "second")
        }
        let gate = Gate()
        state.withLock { $0.secondPageGates.append(gate) }
        secondPageEvent.yield(.started)
        if !answersSecondPage { await gate.wait() }
        state.withLock { $0.secondPageReturned += 1 }
        secondPageEvent.yield(.returned)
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

        // A change reads the list again from the start, which drops the older read and starts the second page again.
        fake.sendUpdate(CopyUpdate(reread: .everything, connection: .following))
        #expect(await eventually { reads.firstPageReads == 3 && reads.secondPageReads == 2 })

        // The older read answers while the newer one still waits, and the rows are asked for again.
        reads.release(read: 0)
        #expect(await eventually { reads.secondPageReturned == 1 })
        listing.prefetch(0..<30)

        // Whatever reads of the second page there are now answer.
        reads.release(read: 1)
        reads.release(read: 2)
        #expect(await eventually { reads.secondPageReturned == reads.secondPageReads && !listing.isLoading })

        let ids = (0..<listing.count).compactMap { listing.id(at: $0) }
        #expect(Set(ids).count == ids.count, "No item appears twice.")
        #expect(ids == (HeldReads.first + HeldReads.second).map(\.id))
    }

    @Test(.timeLimit(.minutes(1)))
    func aPageReadStartedBeforeARereadLandsIsNotAppendedToTheNewList() async throws {
        let fake = Fixtures.fake(HeldReads.first)
        let reads = HeldReads(holdFirstPageFrom: 3)
        let listing = PagedListing(
            copy: fake.copy, query: ItemQuery(), details: RowDetails(copy: fake.copy, sources: SourceNames(load: nil)),
            following: .items, reader: reads.read)
        await until { listing.count == 30 && !listing.isLoading && reads.firstPageReads == 2 }
        var events = reads.secondPageEvents.makeAsyncIterator()

        // The rows near the end of the list are read, which reads its second page, and the read waits on the network.
        listing.prefetch(0..<30)
        #expect(await events.next() == .started)

        // A change reads the list again from the start, and that read waits on the network.
        fake.sendUpdate(CopyUpdate(reread: .everything, connection: .following))
        for await _ in reads.holding { break }

        // The new list lands, and the dropped read of its second page starts again by itself.
        reads.firstPageGate.open()
        #expect(await events.next() == .started)
        #expect(listing.count == 30)

        // The new list's read answers first, then the old one.
        reads.release(read: 1)
        #expect(await events.next() == .returned)
        await until { listing.count == 40 && !listing.isLoading }
        reads.release(read: 0)
        #expect(await events.next() == .returned)
        // The old read's page is dropped as it lands, so the list stays as it is: the wait is for a page that must not
        // come.
        #expect(!(await eventually(timeout: .milliseconds(100)) { listing.count != 40 }))

        let ids = (0..<listing.count).compactMap { listing.id(at: $0) }
        #expect(ids == (HeldReads.first + HeldReads.second).map(\.id))
    }

    @Test(.timeLimit(.minutes(1)))
    func aPageIsNotReadWhileTheListIsReadAgainAndIsReadOnceThatLands() async throws {
        let fake = Fixtures.fake(HeldReads.first)
        let reads = HeldReads(holdFirstPageFrom: 3, answersSecondPage: true)
        let listing = PagedListing(
            copy: fake.copy, query: ItemQuery(), details: RowDetails(copy: fake.copy, sources: SourceNames(load: nil)),
            following: .items, reader: reads.read)
        await until { listing.count == 30 && !listing.isLoading && reads.firstPageReads == 2 }

        // A change reads the list again from the start, and that read waits on the network.
        fake.sendUpdate(CopyUpdate(reread: .everything, connection: .following))
        for await _ in reads.holding { break }

        // Rows near the end are asked for meanwhile. The new list is about to replace the old one, so no page of the
        // old one is read: it would be dropped when the new list lands.
        listing.prefetch(0..<30)
        #expect(!(await eventually(timeout: .milliseconds(100)) { reads.secondPageReads > 0 }))

        // The new list lands, and the rows asked for meanwhile read its second page, once.
        reads.firstPageGate.open()
        await until { listing.count == 40 && !listing.isLoading }
        #expect(reads.secondPageReads == 1)
        let ids = (0..<listing.count).compactMap { listing.id(at: $0) }
        #expect(ids == (HeldReads.first + HeldReads.second).map(\.id))
    }
}
