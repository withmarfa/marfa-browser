import BrowserCore
import Foundation
import Marfa
import TestSupport
import Testing

@testable import BrowserShell

@MainActor
struct TypeCountModelTests {
    private let types = [
        TypeEntry(id: "core.file", label: "File", plural: "Files"),
        TypeEntry(id: "core.image", label: "Image", plural: "Images", parent: "core.file"),
        TypeEntry(id: "core.note", label: "Note", plural: "Notes"),
    ]

    @Test func theCountsAreByTypeWithSubtypesAndAllIsTheTotal() async {
        let backend = FakeBackend()
        backend.typeCountList = ["core.image": 3, "core.note": 5]
        let model = TypeCountModel()
        await model.load(ItemQuery(), from: backend)
        #expect(model.byType(in: types) == ["core.file": 3, "core.image": 3, "core.note": 5])
        #expect(model.total == 8)
    }

    @Test func aParentTypeCountsItsSubtypesFromTheTypesKnownWhenItIsDrawn() async {
        let backend = FakeBackend()
        backend.typeCountList = ["core.image": 3]
        let model = TypeCountModel()
        await model.load(ItemQuery(), from: backend)
        #expect(model.byType(in: [])?["core.file"] == nil)
        #expect(model.byType(in: types)?["core.file"] == 3)
    }

    @Test func aNewNarrowingClearsTheCountsUntilTheNewOnesArrive() async {
        let backend = FakeBackend()
        backend.typeCountList = ["core.note": 5]
        let model = TypeCountModel()
        await model.load(ItemQuery(), from: backend)
        backend.typeCountList = nil
        var narrowed = ItemQuery()
        narrowed.filters.tags = ["lisbon"]
        await model.load(narrowed, from: backend)
        #expect(model.byType(in: types) == nil)
        #expect(model.total == nil)
    }

    @Test func aMarfaThatCannotBeReachedLeavesNoCountsNotOldOnes() async {
        let backend = FakeBackend()
        backend.typeCountList = ["core.note": 5]
        let model = TypeCountModel()
        await model.load(ItemQuery(), from: backend)
        backend.typeCountList = nil
        await model.load(ItemQuery(), from: backend)
        #expect(model.byType(in: types) == nil)
        #expect(model.total == nil)
    }

    @Test func theSameQueryReadAgainKeepsTheCountsWhileItReads() async {
        let backend = FakeBackend()
        backend.typeCountList = ["core.note": 5]
        let model = TypeCountModel()
        await model.load(ItemQuery(), from: backend)
        backend.typeCountList = ["core.note": 6]
        await model.load(ItemQuery(), from: backend)
        #expect(model.byType(in: types)?["core.note"] == 6)
    }
}

@MainActor
struct TypeCountQueryTests {
    private func model(at place: Place) throws -> ShellModel {
        try RenderRig(world: [], place: place).model
    }

    @Test func theQueryHoldsNoTypeSoEachTabCountsWhatItWouldList() throws {
        let model = try model(at: .library)
        var narrowing = model.page.narrowing
        narrowing.choose(type: "core.note")
        narrowing.tags = ["lisbon"]
        model.page.setNarrowing(narrowing)
        let query = model.page.typeCountQuery
        #expect(query?.filters.types == nil)
        #expect(query?.filters.tier == .library)
        #expect(query?.filters.tags == ["lisbon"])
        #expect(query?.sort == nil)
    }

    @Test func theQueryIsTheSameWhicheverTypeIsChosenAndWhicheverOrder() throws {
        let model = try model(at: .allItems)
        let all = model.page.typeCountQuery
        var narrowing = model.page.narrowing
        narrowing.choose(type: "core.note")
        narrowing.ascending = true
        model.page.setNarrowing(narrowing)
        #expect(model.page.typeCountQuery == all)
    }

    @Test func aPlaceWithNoTypeTabsHasNoQuery() throws {
        #expect(try model(at: .home).page.typeCountQuery == nil)
        #expect(try model(at: .bin).page.typeCountQuery == nil)
        #expect(try model(at: .type("core.note")).page.typeCountQuery == nil)
    }
}

/// What reads the type tabs' counts again, so a tab never keeps a number a change elsewhere has made wrong.
@MainActor
struct TypeCountEdgeTests {
    private func rig(at place: Place) throws -> Rig {
        let rig = try Rig(world: [.make("a")], place: place)
        rig.backend.typeCountList = ["core.note": 1]
        rig.model.sync()
        return rig
    }

    /// How many times the Marfa was asked for the page's own counts, apart from the shared counts every window keeps.
    private func reads(_ rig: Rig) -> Int {
        rig.backend.typeCountsAsked.filter { $0 == rig.model.page.typeCountQuery }.count
    }

    /// Follows the counts as the list's page does, and waits for the first read.
    private func keeping(
        _ rig: Rig, pause: @escaping @MainActor (Duration) async -> Void = { try? await Task.sleep(for: $0) }
    ) async throws -> Task<Void, Never> {
        rig.marfa.start()
        let page = rig.model.page
        let following = Task { await page.keepTypeCounts(pause: pause) }
        try await reach { reads(rig) > 0 }
        return following
    }

    @Test(arguments: [Place.feed, .library, .allItems])
    func anEdgeAloneReadsTheCountsAgainWherePartsAreLeftOut(place: Place) async throws {
        let rig = try rig(at: place)
        defer { rig.marfa.stop() }
        let following = try await keeping(rig)
        defer { following.cancel() }
        let before = reads(rig)
        rig.backend.changeEdges()
        try await reach { reads(rig) > before }
    }

    /// The wait before a read, which the test ends when it chooses, so the run of edges never depends on how fast the
    /// machine sends them.
    @MainActor
    private final class HeldWait {
        var gate = Gate()

        func pause(_: Duration) async { await gate.wait() }
    }

    @Test func aRunOfEdgesIsOneRead() async throws {
        let rig = try rig(at: .feed)
        defer { rig.marfa.stop() }
        let held = HeldWait()
        held.gate.open()
        let following = try await keeping(rig) { await held.pause($0) }
        defer { following.cancel() }
        let before = reads(rig)
        held.gate = Gate()
        for edge in 1...20 {
            rig.backend.changeEdges()
            // The page has seen this edge once it waits again, so each of the twenty restarts the wait.
            try await reach { held.gate.arrivals >= edge }
        }
        #expect(reads(rig) == before, "Nothing is read while the run goes on.")
        held.gate.open()
        try await reach { reads(rig) > before }
        #expect(!(await eventually(timeout: .milliseconds(600)) { reads(rig) > before + 1 }))
    }

    @Test func aPlaceThatNamesNeitherPartsNorAnEdgeReadsNothingForAnEdgeAlone() async throws {
        let rig = try rig(at: .tag("lisbon"))
        defer { rig.marfa.stop() }
        let following = try await keeping(rig)
        defer { following.cancel() }
        let key = rig.model.page.typeCountKey
        let before = reads(rig)
        rig.backend.changeEdges()
        try await reach { rig.marfa.edgeChanges > 0 }
        #expect(rig.model.page.typeCountKey == key)
        #expect(!(await eventually(timeout: .milliseconds(600)) { reads(rig) > before }))
    }

    @Test func theFirstRowsOfTheMarfasListCountNothingAgainAndTheWholeListCountsOnce() async throws {
        let rig = try rig(at: .tag("lisbon"))
        defer { rig.marfa.stop() }
        let overview = try #require(rig.marfa.overview as? FakeListing)
        overview.listFirst(0)
        let following = try await keeping(rig)
        defer { following.cancel() }
        let before = reads(rig)
        overview.listFirst(45)
        #expect(!(await eventually(timeout: .milliseconds(600)) { reads(rig) > before }))
        overview.listAll(50_000)
        try await reach { reads(rig) == before + 1 }
    }

    @Test func aFeedThatShowsPartsReadsNothingForAnEdgeAlone() async throws {
        let rig = try rig(at: .feed)
        var narrowing = rig.model.page.narrowing
        narrowing.showsParts = true
        rig.model.page.setNarrowing(narrowing)
        defer { rig.marfa.stop() }
        let following = try await keeping(rig)
        defer { following.cancel() }
        let before = reads(rig)
        rig.backend.changeEdges()
        try await reach { rig.marfa.edgeChanges > 0 }
        #expect(!(await eventually(timeout: .milliseconds(600)) { reads(rig) > before }))
    }

    @Test(arguments: [Place.feed, .library, .allItems, .tag("lisbon")])
    func pickingATypeOrChangingTheOrderReadsNothingAgain(place: Place) async throws {
        let rig = try rig(at: place)
        defer { rig.marfa.stop() }
        let following = try await keeping(rig)
        defer { following.cancel() }
        let before = reads(rig)
        var narrowing = rig.model.page.narrowing
        narrowing.choose(type: "core.note")
        rig.model.page.setNarrowing(narrowing)
        narrowing.ascending = true
        rig.model.page.setNarrowing(narrowing)
        #expect(!(await eventually(timeout: .milliseconds(600)) { reads(rig) > before }))
    }

    @Test func aPlaceNamesEdgesWhereItLeavesPartsOutAndTheNarrowingDoesNotShowThem() {
        var narrowing = ListNarrowing()
        for place in [Place.feed, .library, .allItems] {
            #expect(PlaceQuery.namesEdges(place, narrowing: narrowing))
        }
        #expect(!PlaceQuery.namesEdges(.tag("lisbon"), narrowing: narrowing))
        narrowing.showsParts = true
        #expect(!PlaceQuery.namesEdges(.feed, narrowing: narrowing))
    }

    @Test func aConditionThatMerelyContainsTheWordPartOrEdgeNamesNoEdge() {
        var narrowing = ListNarrowing()
        narrowing.conditions = [
            FilterCondition(field: .tag, value: "part time"), FilterCondition(field: .type, value: "edge[x]"),
        ]
        #expect(!PlaceQuery.namesEdges(.tag("lisbon"), narrowing: narrowing))
        #expect(PlaceQuery.namesEdges(.feed, narrowing: narrowing))
    }
}
