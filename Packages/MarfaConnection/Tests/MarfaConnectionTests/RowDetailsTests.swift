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

    /// Details that follow only the updates the test sends, and whose rests between two reads of a row each wait for
    /// the test to end them.
    private func followed() -> (details: RowDetails, updates: SentUpdates, rests: Rests) {
        let updates = SentUpdates()
        let rests = Rests()
        let details = RowDetails(
            copy: Fixtures.fake(items).copy, sources: SourceNames(load: nil), updates: updates,
            rest: { await rests.next() })
        return (details, updates, rests)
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

    nonisolated init() {}

    func next() async {
        let gate = Gate()
        gates.append(gate)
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
