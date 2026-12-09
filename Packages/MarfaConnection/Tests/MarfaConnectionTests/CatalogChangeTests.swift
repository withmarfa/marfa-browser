import BrowserCore
import Foundation
import Marfa
import MarfaTesting
import Testing

@testable import MarfaConnection

/// What the catalog reads do when the copy cannot answer, and what its change stream says.
@MainActor
struct CatalogChangeTests {
    @Test func aViewTheBuildCannotReadMakesTheViewsReadThrowNotAnswerNone() async throws {
        let unreadable = ShellFixtures.item("v1", type: "system.view")
        let rig = try Rig(items: [unreadable])
        await #expect(throws: (any Error).self) { try await rig.backend.views() }
    }

    private func change(of update: Reread) async throws -> CatalogChange? {
        let rig = try Rig()
        var changes = rig.backend.catalogChanges().makeAsyncIterator()
        rig.fake.sendUpdate(CopyUpdate(reread: update, connection: .following))
        // A marker that always follows, so an update that changes nothing in the catalog is seen to say nothing.
        rig.fake.sendUpdate(CopyUpdate(reread: .parts(.init(catalog: true)), connection: .following))
        let first = await changes.next()
        return first == .types && update != .parts(.init(catalog: true)) ? nil : first
    }

    @Test func aTypeChangeSaysTypes() async throws {
        #expect(try await change(of: .parts(.init(catalog: true))) == .types)
    }

    @Test func aViewThisCopyWroteSaysViews() async throws {
        #expect(try await change(of: .parts(.init(views: true))) == .views)
    }

    @Test func anItemChangeSaysTagsAndViews() async throws {
        #expect(try await change(of: .parts(.init(rows: ChangedRows(items: ["a"])))) == [.tags, .views])
        #expect(try await change(of: .parts(.init(rows: ChangedRows(removedItems: ["a"])))) == [.tags, .views])
    }

    @Test func readingEverythingAgainSaysAllThree() async throws {
        #expect(try await change(of: .everything) == .all)
    }

    @Test func anEdgeTableOrQueueChangeSaysNothingOfTheCatalog() async throws {
        #expect(try await change(of: .parts(.init(rows: ChangedRows(edges: ["e"])))) == nil)
        #expect(try await change(of: .parts(.init(queue: true))) == nil)
    }

    @Test func eachCallGivesAStreamOfItsOwn() async throws {
        let rig = try Rig()
        var first = rig.backend.catalogChanges().makeAsyncIterator()
        var second = rig.backend.catalogChanges().makeAsyncIterator()
        rig.fake.sendUpdate(CopyUpdate(reread: .parts(.init(views: true)), connection: .following))
        #expect(await first.next() == .views)
        #expect(await second.next() == .views)
    }
}
