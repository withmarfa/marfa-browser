import BrowserCore
import Foundation
import Testing

import enum Marfa.ItemState

@testable import BrowserShell

/// Collections, which nest by `parent-of`, the ones opened lately, and one collection's page.
@MainActor
struct CollectionsTests {
    private static let type = BarPlace.collectionType

    private func collection(_ id: String, state: ItemState = .active) -> ItemRow {
        .make(id, type: Self.type, state: state)
    }

    /// Answers the reads of collections from `world`, where `parents` names each nested collection's parent.
    private func answering(_ world: [ItemRow], parents: [String: String]) -> (ItemQuery) -> [ItemRow]? {
        { query in
            let filters = query.filters
            let states = filters.states ?? [.active]
            let held = world.filter { states.contains($0.state) && (filters.types?.contains($0.type) ?? true) }
            guard let filter = filters.filter else { return held }
            if filter == "backref[parent-of] not_exists" { return held.filter { parents[$0.id] == nil } }
            if filter.hasPrefix("backref[parent-of] eq ") {
                return held.filter { parents[$0.id].map { filter.hasSuffix("\"\($0)\"") } ?? false }
            }
            if filter.hasPrefix("id in ") { return held.filter { filter.contains("\"\($0.id)\"") } }
            return nil
        }
    }

    // MARK: The queries

    @Test func theCollectionsPageListsOnlyCollectionsThatNoOtherHolds() throws {
        let query = try #require(PlaceQuery.query(for: .type(Self.type), narrowing: ListNarrowing()))
        #expect(query.filters.types == [Self.type])
        #expect(query.filters.filter == "backref[parent-of] not_exists")
    }

    @Test func aFilterThePersonSetsNarrowsTheTopLevelToo() throws {
        var narrowing = ListNarrowing()
        narrowing.conditions = [
            FilterCondition(field: .tag, value: "trip"), FilterCondition(field: .tag, value: "home"),
        ]
        narrowing.matchesAny = true
        let query = try #require(PlaceQuery.query(for: .type(Self.type), narrowing: narrowing))
        #expect(
            query.filters.filter
                == "backref[parent-of] not_exists AND (tags contains \"trip\" OR tags contains \"home\")",
            "An OR beside an edge term goes in a group, as Marfa asks.")
    }

    @Test func anotherTypeListsEveryItemOfIt() throws {
        let query = try #require(PlaceQuery.query(for: .type("core.note"), narrowing: ListNarrowing()))
        #expect(query.filters.filter == nil)
    }

    @Test func theCollectionsInACollectionAreReadByTheEdgeFromIt() throws {
        let query = try #require(CollectionQueries.nested(in: "c1", sort: nil))
        #expect(query.filters.types == [Self.type])
        #expect(query.filters.filter == "backref[parent-of] eq \"c1\"")
        #expect(CollectionQueries.nested(in: "bad\"id", sort: nil) == nil)
    }

    // MARK: Nesting

    @Test func aCollectionShowsTheOnesNestedInItOpenByDefault() {
        let world = ["top", "a", "b", "a1"].map { collection($0) }
        let source = FakeSource()
        source.answer = answering(world, parents: ["a": "top", "b": "top", "a1": "a"])
        let tree = CollectionTree(source: source)

        let nested = tree.nested(under: "top")
        #expect(nested.map(\.row.id) == ["a", "a1", "b"])
        #expect(nested.map(\.level) == [1, 2, 1])
        #expect(nested.first?.holdsOthers == true)
        #expect(nested.last?.holdsOthers == false)

        tree.setExpanded("a", false)
        #expect(tree.nested(under: "top").map(\.row.id) == ["a", "b"], "Hiding a collection hides what is in it.")
        #expect(tree.holdsOthers("top"))
    }

    @Test func aCycleOfParentsStopsInsteadOfLooping() {
        let world = ["top", "a", "b"].map { collection($0) }
        let source = FakeSource()
        // top holds a, a holds b, and b holds a again.
        source.answer = { query in
            guard let filter = query.filters.filter else { return world }
            if filter.hasSuffix("\"top\"") { return [world[1]] }
            if filter.hasSuffix("\"a\"") { return [world[2]] }
            if filter.hasSuffix("\"b\"") { return [world[1]] }
            return []
        }
        let tree = CollectionTree(source: source)

        let nested = tree.nested(under: "top")
        #expect(nested.map(\.row.id) == ["a", "b"], "a is not shown again inside b.")
    }

    @Test func aChainDeeperThanTheLimitStopsAtIt() {
        let ids = (0...20).map { "c\($0)" }
        let world = ids.map { collection($0) }
        var parents: [String: String] = [:]
        for index in 1..<ids.count { parents[ids[index]] = ids[index - 1] }
        let source = FakeSource()
        source.answer = answering(world, parents: parents)
        let tree = CollectionTree(source: source)

        let nested = tree.nested(under: "c0")
        #expect(nested.count == CollectionTree.deepest)
        #expect(nested.last?.level == CollectionTree.deepest)
        #expect(source.made.count == CollectionTree.deepest, "Nothing below the limit is read.")
    }

    @Test func eachCollectionsNestedOnesAreReadOnceAndKept() {
        let world = ["top", "a"].map { collection($0) }
        let source = FakeSource()
        source.answer = answering(world, parents: ["a": "top"])
        let tree = CollectionTree(source: source)
        _ = tree.nested(under: "top")
        _ = tree.nested(under: "top")
        #expect(source.made.count == 2, "One read for top, one for a.")
    }

    // MARK: Recent

    @Test func theRecentStripShowsTheCollectionsOpenedLatelyNewestFirstAndSkipsWhatIsGone() throws {
        let world = [
            collection("c1"), collection("c2"), collection("c3"), collection("binned", state: .trashed),
            .make("note"), collection("c4"), collection("c5"), collection("c6"),
        ]
        let source = FakeSource()
        source.answer = answering(world, parents: [:])
        let recent = RecentCollections(
            source: source, ids: ["c3", "gone", "binned", "note", "c1", "c6", "c2", "c5", "c4"])

        #expect(recent.rows.map(\.id) == ["c3", "c1", "c6", "c2", "c5"])
        #expect(source.made.count == 1, "One read for every recent ID.")
        let query = try #require(source.made.first?.query)
        #expect(query.filters.types == [Self.type])
        #expect(query.filters.states == [.active, .archived])
        #expect(query.filters.filter?.hasPrefix("id in [\"c3\", \"gone\"") == true)
    }

    @Test func noRecentCollectionMeansNoStripAndNoRead() {
        let source = FakeSource()
        let recent = RecentCollections(source: source, ids: [])
        #expect(recent.rows.isEmpty)
        #expect(source.made.isEmpty)
    }

    @Test func openingACollectionsPageCountsAsOpeningIt() {
        let rig = Rig(world: [collection("c1")], place: .home)
        rig.model.go(to: .collection("c1"))
        #expect(rig.model.recentItems.ids.first == "c1")
        #expect(rig.model.recentCollectionIDs == ["c1"])
    }

    // MARK: One collection

    @Test func aCollectionsItemsAreNotGroupedByDay() throws {
        let rig = Rig(
            world: [.make("n1", updated: Date()), .make("n2", updated: .distantPast)], place: .collection("c1"))
        rig.source.answer = { _ in [.make("n1", updated: Date()), .make("n2", updated: .distantPast)] }
        rig.model.go(to: .collection("c2"))
        let listing = try #require(rig.model.listing)
        #expect(rig.model.dayGroup(startingAt: 0, in: listing) == nil)
        #expect(rig.model.dayGroup(startingAt: 1, in: listing) == nil)
        #expect(!rig.model.groupsByDay)

        rig.model.go(to: .allItems)
        #expect(rig.model.groupsByDay)
    }
}

/// How long the Bin keeps an item, and when each one goes.
@MainActor
struct BinRetentionTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Lisbon") ?? .gmt
        return calendar
    }()

    private func date(_ text: String) throws -> Date {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = calendar.timeZone
        formatter.formatOptions = [.withFullDate, .withTime, .withColonSeparatorInTime]
        return try #require(formatter.date(from: text))
    }

    @Test func eachItemSaysHowManyDaysItHasLeft() throws {
        let now = try date("2026-12-08T10:00:00")
        func words(_ deleted: String, _ days: Int) throws -> String {
            BinExpiry.words(deleted: try date(deleted), retentionDays: days, now: now, calendar: calendar)
        }
        #expect(try words("2026-12-08T08:02:00", 60) == "In 60 days")
        #expect(try words("2026-11-28T23:30:00", 60) == "In 50 days")
        #expect(try words("2026-10-10T09:00:00", 60) == "Tomorrow")
        #expect(try words("2026-10-09T23:59:00", 60) == "Today")
        #expect(try words("2026-09-01T09:00:00", 60) == "Today", "One past its time goes at the next purge.")
        #expect(try words("2026-12-08T09:00:00", 1) == "Tomorrow")
    }

    @Test func theRuleAndTheColumnShowOnlyForASettingThatWasReadAndExpires() {
        #expect(BinExpiry.shows(60))
        #expect(!BinExpiry.shows(0), "At 0 nothing expires.")
        #expect(!BinExpiry.shows(nil), "A setting that cannot be read is never guessed.")
    }

    @Test func theBinReadsTheSettingAndAddsTheExpiresColumn() async {
        let rig = Rig(world: [.make("t", state: .trashed)], place: .bin)
        rig.backend.retention = 30
        rig.model.sync()
        await rig.model.readBinRetention()
        #expect(rig.model.binRetentionDays == 30)
        #expect(RowColumns(model: rig.model).shown == [.type, .deleted, .expires])
    }

    @Test func aSettingThatCannotBeReadShowsNoColumn() async {
        let rig = Rig(world: [.make("t", state: .trashed)], place: .bin)
        rig.backend.retention = nil
        rig.model.sync()
        await rig.model.readBinRetention()
        #expect(rig.model.binRetentionDays == nil)
        #expect(RowColumns(model: rig.model).shown == [.type, .deleted])

        rig.backend.retention = 0
        await rig.model.readBinRetention()
        #expect(RowColumns(model: rig.model).shown == [.type, .deleted])
    }
}
