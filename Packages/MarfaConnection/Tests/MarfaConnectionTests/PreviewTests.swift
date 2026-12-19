import BrowserCore
import Foundation
import Marfa
import MarfaTesting
import Testing

@testable import MarfaConnection

@MainActor
struct ThumbnailReadTests {
    @Test func theThumbnailIsTheCopysAndAnItemWithoutOneHasNone() async throws {
        let rig = try Rig()
        rig.reads.thumbnails["a"] = Thumbnail(mimeType: "image/jpeg", bytes: Data([1, 2, 3]))
        let found = try #require(await rig.backend.thumbnail(of: "a"))
        #expect(found == ItemThumbnail(bytes: Data([1, 2, 3])))
        #expect(try await rig.backend.thumbnail(of: "b") == nil)
    }
}

@MainActor
struct TypeCountReadTests {
    @Test func theCountsComeFromOneRequestForTheListsNarrowingWithoutItsTypes() async throws {
        let rig = try Rig()
        rig.server.typeGroups = [
            ItemStatsGroup(key: "core.note", count: 12), ItemStatsGroup(key: "core.image", count: 3),
        ]
        let query = ItemQuery(
            filters: ListFilters(types: ["core.note"], tier: .library, tags: [], source: "marfa"))
        let counts = try await rig.backend.typeCounts(for: query)
        #expect(counts == ["core.note": 12, "core.image": 3])
        #expect(rig.server.statsAsked.count == 1)
        let asked = try #require(rig.server.statsAsked.first)
        #expect(asked.types == nil)
        #expect(asked.states == [.active])
        #expect(asked.tier == .library)
        #expect(asked.source == "marfa")
    }

    @Test func aMarfaThatCannotBeReachedGivesNoCounts() async throws {
        let rig = try Rig()
        rig.server.statsFail = true
        await #expect(throws: MarfaError.self) { try await rig.backend.typeCounts(for: ItemQuery()) }
    }

    @Test func aListThatNamesStatesAsksForThemAndAListOfAllStatesForNone() throws {
        #expect(try MarfaShellBackend.statsFilters(for: ListFilters(states: [.archived])).states == [.archived])
        #expect(
            try MarfaShellBackend.statsFilters(for: ListFilters(states: [.active, .archived])).states
                == [.active, .archived])
        #expect(try MarfaShellBackend.statsFilters(for: ListFilters(allStates: true)).states == nil)
        #expect(try MarfaShellBackend.statsFilters(for: ListFilters()).states == [.active])
    }

    @Test func tagsJoinTheFilterBecauseTheServersCountsTakeNone() throws {
        let tagged = try MarfaShellBackend.statsFilters(for: ListFilters(tags: ["a", "b"]))
        let expression = try FilterExpression(decoding: try #require(tagged.filter))
        #expect(expression.join == .all)
        #expect(expression.conditions.count == 2)

        var withFilter = ListFilters(tags: ["a"])
        withFilter.filter = try FilterExpression(
            join: .all,
            conditions: [
                .condition(
                    FilterCondition(
                        field: .edge(type: "in-collection", direction: .outbound), operator: .eq, value: .text("c")))
            ]
        ).encoded()
        let both = try FilterExpression(decoding: try #require(MarfaShellBackend.statsFilters(for: withFilter).filter))
        #expect(both.conditions.count == 2)

        #expect(try MarfaShellBackend.statsFilters(for: ListFilters()).filter == nil)
    }

    @Test func aTaggedListThatLeavesPartsOutCountsWithoutThem() throws {
        var list = ListFilters(tags: ["a"])
        list.filter = #"(type eq "core.note" OR type eq "core.task") AND part eq false"#
        let counted = try FilterExpression(decoding: try #require(MarfaShellBackend.statsFilters(for: list).filter))
        #expect(counted.join == .all)
        #expect(counted.conditions.count == 3)
        #expect(counted.conditions.contains { if case .condition(let c) = $0 { c.field == .part } else { false } })
    }

    @Test func theRestOfTheNarrowingIsPassedOn() throws {
        var list = ListFilters(tier: .feed, beneath: "root")
        list.occurredAfter = "2026-01-01"
        list.updatedBefore = "2026-02-01"
        let filters = try MarfaShellBackend.statsFilters(for: list)
        #expect(filters.tier == .feed)
        #expect(filters.beneath == "root")
        #expect(filters.occurredAfter == "2026-01-01")
        #expect(filters.updatedBefore == "2026-02-01")
        #expect(!filters.includeHidden)
    }
}
