import BrowserCore
import Foundation
import Marfa
import MarfaTesting
import Testing

@testable import MarfaConnection

@MainActor
struct ExcerptReadTests {
    @Test func theFirstLinesOfEachItemsTextAreReadTogetherAndAnItemWithNoTextHasNone() async throws {
        let rig = try Rig(items: [
            ShellFixtures.item("a", title: "Plan", body: "# Plan\n\nFour nights in Lisbon.\nInês and Tom join us.\n"),
            ShellFixtures.item("b", title: "Empty"),
            ShellFixtures.item("c", title: "Blank", body: "\n  \n"),
        ])
        let excerpts = try await rig.backend.excerpts(of: ["a", "b", "c", "missing"])
        #expect(excerpts == ["a": "Four nights in Lisbon.\nInês and Tom join us."])
        #expect(try await rig.backend.excerpts(of: []) == [:])
    }

    @Test func aTextOfAnyLengthGivesAShortExcerptFromItsStartOnly() async throws {
        let body = "First words.\n" + String(repeating: "More words that go on and on. ", count: 200_000)
        let rig = try Rig(items: [ShellFixtures.item("a", title: "Long", body: body)])
        let excerpt = try #require(await rig.backend.excerpts(of: ["a"])["a"])
        #expect(excerpt.hasPrefix("First words.\nMore words"))
        #expect(excerpt.count <= TextExcerpt.mostCharacters + 1)
    }

    @Test func theThumbnailIsTheCopysAndAnItemWithoutOneHasNone() async throws {
        let rig = try Rig()
        rig.reads.thumbnails["a"] = Thumbnail(mimeType: "image/jpeg", bytes: Data([1, 2, 3]))
        let found = try #require(await rig.backend.thumbnail(of: "a"))
        #expect(found == ItemThumbnail(mimeType: "image/jpeg", bytes: Data([1, 2, 3])))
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
