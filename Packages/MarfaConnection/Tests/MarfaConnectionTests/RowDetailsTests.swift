import BrowserCore
import Foundation
import Marfa
import MarfaTesting
import Synchronization
import TestSupport
import Testing

@testable import MarfaConnection

/// How the details store keeps a row's card while it fills, overflows and follows a catalog change.
@MainActor
struct RowDetailsTests {
    private let items = ["a", "b", "c", "d"].map { Fixtures.item($0, title: $0.uppercased(), body: "Text of \($0)") }

    private func hasText(_ details: RowDetails, _ item: Item) -> Bool {
        details.row(for: item).card?.text?.isEmpty == false
    }

    @Test func aFullStoreLetsGoOfTheRowsAskedForLeastRecently() async throws {
        let details = RowDetails(copy: Fixtures.fake(items).copy, sources: SourceNames(load: nil), held: 3)
        #expect(await eventually { items.prefix(3).allSatisfy { hasText(details, $0) } })
        #expect(await eventually { hasText(details, items[3]) })
        #expect(details.row(for: items[2]).card != nil)
        #expect(details.row(for: items[1]).card != nil)
        #expect(details.row(for: items[0]).card == nil)
    }

    @Test func aCatalogChangeKeepsEachCardUntilItsNewDetailsLand() async throws {
        let details = RowDetails(copy: Fixtures.fake(items).copy, sources: SourceNames(load: nil))
        #expect(await eventually { hasText(details, items[0]) })
        details.catalogChanged()
        #expect(hasText(details, items[0]))
    }

    @Test func aRowNotDrawnAsACardHasNoTextCleanedForIt() async throws {
        let details = RowDetails(copy: Fixtures.fake(items).copy, sources: SourceNames(load: nil))
        let item = items[0]
        #expect(await eventually { details.row(for: item, card: false).card != nil })
        #expect(details.row(for: item, card: false).card?.text == nil)
        #expect(await eventually { details.row(for: item).card?.text == [CardBlock(.paragraph, "Text of a")] })
    }

    @Test func anItemWithNoTextHasAnEmptyCardTextAtOnce() async throws {
        let bare = Fixtures.item("e", title: "E")
        let details = RowDetails(copy: Fixtures.fake([bare]).copy, sources: SourceNames(load: nil))
        #expect(await eventually { details.row(for: bare, card: false).card?.text == [] })
    }

    // MARK: Changes to edges

    /// Details that follow only the updates the test sends, whose counts are `counts` and whose rests before a read
    /// each wait for the test to end them.
    private func followed(
        counts: Counts = Counts()
    ) -> (details: RowDetails, updates: SentUpdates, rests: Rests) {
        let updates = SentUpdates()
        let rests = Rests()
        let details = RowDetails(
            copy: Fixtures.fake(items).copy, sources: SourceNames(load: nil), updates: updates,
            rest: { await rests.next($0) }, counts: { ids, _ in try counts.count(ids) })
        return (details, updates, rests)
    }

    /// Counts that answer `total`, or fail while `fails` is set, and how many times they were asked.
    private final class Counts: Sendable {
        private let state = Mutex((total: 7, fails: false, asked: 0))

        var asked: Int { state.withLock { $0.asked } }

        func answer(_ total: Int) { state.withLock { $0 = (total, false, $0.asked) } }
        func fail() { state.withLock { $0.fails = true } }

        func count(_ ids: [String]) throws -> [ItemCount] {
            guard !ids.isEmpty else { return [] }
            let total = try state.withLock {
                $0.asked += 1
                if $0.fails { throw CountError.unavailable(cause: .noConnection(message: "Gone.")) }
                return $0.total
            }
            return ids.map { ItemCount(id: $0, total: total, held: false) }
        }
    }

    @Test func aCountThatFailsShowsTheLastOneAndIsAskedAgainFurtherApartEachTime() async throws {
        let counts = Counts()
        let (details, updates, rests) = followed(counts: counts)
        func shows(_ total: Int?, afterAsking times: Int) async -> Bool {
            await eventually { details.row(for: items[0]).childCount == total && counts.asked == times }
        }
        try await updates.changed([])
        #expect(await shows(7, afterAsking: 1))

        counts.fail()
        try await updates.changed(["a"], edges: ["e"])
        // The first rest is the changed row's own, and each after it waits to ask for the count again.
        for failures in 1...3 {
            #expect(await shows(7, afterAsking: failures + 1))
            #expect(await eventually { rests.lengths.count == failures + 1 })
            #expect(
                !(await eventually(timeout: .milliseconds(100)) {
                    _ = details.row(for: items[0])
                    return counts.asked > failures + 1
                }), "Nothing is asked while it waits.")
            if failures == 3 { counts.answer(8) }
            rests.end(failures)
        }
        #expect(await shows(8, afterAsking: 5))
        #expect(rests.lengths == [1, 1, 2, 4].map { .seconds($0) })
    }

    @Test func aCountThatFailsWithNoConnectionIsAskedAgainOnceThereIsOne() async throws {
        let counts = Counts()
        let (details, updates, rests) = followed(counts: counts)
        counts.fail()
        try await updates.changed([], connection: .offline(.noConnection(message: "Gone.")))
        #expect(
            await eventually {
                _ = details.row(for: items[0])
                return counts.asked == 1 && details.itemsRead == 1
            })
        #expect(details.row(for: items[0]).childCount == nil)

        counts.answer(7)
        try await updates.changed([], connection: .connecting)
        #expect(await drawn([items[0]], details, reads: 1))
        try await updates.changed([], connection: .following)
        #expect(await eventually { details.row(for: items[0]).childCount == 7 })
        #expect(rests.lengths.isEmpty, "Nothing waits to ask again while there is no connection.")
    }

    // MARK: Changes to what an item holds

    /// Marks every row, for the items named are too many to look up what holds each.
    @Test func moreChangedItemsThanAreLookedUpHaveEveryRowReadAgainOnceTheyStop() async throws {
        let (details, updates, rests) = followed()
        #expect(await drawn(items, details, reads: 4))
        try await updates.changed((0...RowDetails.mostLookedUp).map { "other\($0)" })
        #expect(await drawn(items, details, reads: 4))
        rests.end(0)
        #expect(await drawn(items, details, reads: 8))
    }

    @Test func aDeletedItemsLinksReadTheItemsTheyLedToAgain() async throws {
        let (details, updates, _) = followed()
        #expect(await drawn(items, details, reads: 4))
        try await updates.deleted("gone", links: ["e"], leadingTo: ["a"])
        #expect(await drawn(items, details, reads: 5))
    }

    /// Draws `shown` as a screen does, which asks for each row again whenever it changes, and says whether `count`
    /// items have been read in all once nothing more is.
    private func drawn(_ shown: [Item], _ details: RowDetails, reads count: Int) async -> Bool {
        func draw() -> Bool {
            for item in shown { _ = details.row(for: item) }
            return details.itemsRead >= count
        }
        guard await eventually(draw) else { return false }
        return !(await eventually(timeout: .milliseconds(100)) { draw() && details.itemsRead > count })
    }

    @Test func anEdgeChangeReadsAgainOnlyTheItemsItNames() async throws {
        let (details, updates, _) = followed()
        #expect(await drawn(items, details, reads: 4))
        try await updates.changed(["a", "gone"], edges: ["e"])
        #expect(await drawn(items, details, reads: 5))
    }

    @Test func aChangeWithNoEdgeReadsNoRowAgain() async throws {
        let (details, updates, _) = followed()
        #expect(await drawn(items, details, reads: 4))
        try await updates.changed(["a"])
        #expect(await drawn(items, details, reads: 4))
    }

    /// A count may have to be asked of the Marfa, so an item that changed only itself keeps the one it has.
    @Test func anItemIsCountedAgainForAChangeToItsEdgesAndNotToItself() async throws {
        let asked = Mutex<[[String]]>([])
        let updates = SentUpdates()
        let details = RowDetails(
            copy: Fixtures.fake(items).copy, sources: SourceNames(load: nil), updates: updates,
            counts: { ids, _ in
                let total = asked.withLock {
                    if !ids.isEmpty { $0.append(ids) }
                    return $0.count
                }
                return ids.map { ItemCount(id: $0, total: total, held: false) }
            })
        #expect(await eventually { details.row(for: items[0]).childCount == 1 })

        let renamed = Fixtures.item("a", title: "Renamed", version: 2)
        #expect(await drawn([renamed], details, reads: 2))
        #expect(details.row(for: renamed).title == "Renamed")
        #expect(details.row(for: renamed).childCount == 1)

        try await updates.changed(["a"], edges: ["e"])
        #expect(await eventually { details.row(for: renamed).childCount == 2 })
        #expect(asked.withLock { $0 } == [["a"], ["a"]])
    }

    @Test func anItemWhoseEdgesChangeWhileItIsCountedIsCountedAgain() async throws {
        let gate = Gate()
        let calls = Mutex(0)
        let updates = SentUpdates()
        let details = RowDetails(
            copy: Fixtures.fake(items).copy, sources: SourceNames(load: nil), updates: updates,
            counts: { ids, _ in
                guard !ids.isEmpty else { return [] }
                let total = calls.withLock {
                    $0 += 1
                    return $0
                }
                await gate.wait()
                return ids.map { ItemCount(id: $0, total: total, held: false) }
            })
        #expect(await eventually { details.row(for: items[0]).childCount == nil && gate.arrivals == 1 })
        try await updates.changed(["a"], edges: ["e"])
        gate.open()
        #expect(await eventually { details.row(for: items[0]).childCount == 2 })
    }

    @Test func aRowNamedAgainAndAgainIsReadAtOnceThenOnceEachTimeItsRestEnds() async throws {
        let (details, updates, rests) = followed()
        #expect(await drawn(items, details, reads: 4))

        try await updates.changed(["a"], edges: ["e"])
        #expect(await drawn(items, details, reads: 5), "The first change is read at once.")
        for _ in 0..<5 { try await updates.changed(["a"], edges: ["e"]) }
        #expect(await drawn(items, details, reads: 5), "A change while it rests is not read yet.")
        // A row that is not resting is still read at once.
        try await updates.changed(["b"], edges: ["f"])
        #expect(await drawn(items, details, reads: 6))

        rests.end(0)
        #expect(await drawn(items, details, reads: 7), "The changes made while it rested are read once.")
        rests.end(1)
        rests.end(2)
        #expect(await drawn(items, details, reads: 7), "A rest with no change in it reads nothing.")
        try await updates.changed(["a"], edges: ["e"])
        #expect(await drawn(items, details, reads: 8), "The next change after a rest is read at once.")
    }

    @Test func updatesThatNameNothingReadEveryRowAgainOnceWhenTheyStop() async throws {
        let (details, updates, rests) = followed()
        #expect(await drawn(items, details, reads: 4))
        try await updates.everything()
        try await updates.everything()
        #expect(await drawn(items, details, reads: 4))
        rests.end(0)
        #expect(await drawn(items, details, reads: 4), "Another update came before the first one's rest ended.")
        rests.end(1)
        #expect(await drawn(items, details, reads: 8))
    }
}

/// Rests a test ends itself, numbered from the first.
@MainActor
private final class Rests {
    private var gates: [Gate] = []
    /// How long each rest was to last.
    private(set) var lengths: [Duration] = []

    nonisolated init() {}

    func next(_ length: Duration) async {
        let gate = Gate()
        gates.append(gate)
        lengths.append(length)
        await gate.wait()
    }

    func end(_ number: Int) {
        guard gates.indices.contains(number) else {
            Issue.record("Rest \(number) has not begun.")
            return
        }
        gates[number].open()
    }
}
