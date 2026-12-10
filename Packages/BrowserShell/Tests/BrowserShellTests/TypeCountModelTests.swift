import BrowserCore
import Foundation
import Marfa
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
