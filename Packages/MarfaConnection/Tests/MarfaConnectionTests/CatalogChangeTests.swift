import BrowserCore
import Foundation
import Marfa
import MarfaTesting
import Synchronization
import TestSupport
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

    @Test func aStreamThatHasHeardNothingYetStartsByReadingEverything() async throws {
        let rig = try Rig()
        var changes = rig.backend.catalogChanges().makeAsyncIterator()
        #expect(await changes.next() == .all)
    }

    @Test(.timeLimit(.minutes(1))) func aStreamFinishesWhenTheCopyCloses() async throws {
        let rig = try Rig()
        var changes = rig.backend.catalogChanges().makeAsyncIterator()
        _ = await changes.next()
        await rig.fake.copy.close()
        #expect(await changes.next() == nil)
    }

    private final class Flag: Sendable {
        private let raised = Mutex(false)
        var isRaised: Bool { raised.withLock { $0 } }
        func raise() { raised.withLock { $0 = true } }
    }

    /// Updates that raise `letGo` when whoever follows them lets go.
    private func updatesThatSayWhenLetGo() -> (updates: AsyncStream<CopyUpdate>, letGo: Flag) {
        let letGo = Flag()
        let (updates, continuation) = AsyncStream.makeStream(of: CopyUpdate.self)
        continuation.onTermination = { _ in letGo.raise() }
        return (updates, letGo)
    }

    @Test func droppingAStreamStopsTheTaskThatFollowsTheCopy() async {
        let (updates, letGo) = updatesThatSayWhenLetGo()
        var changes: AsyncStream<CatalogChange>? = MarfaShellBackend.catalogChanges(following: updates)
        #expect(changes != nil)
        changes = nil
        #expect(await eventually { letGo.isRaised })
    }

    @Test func cancellingTheReaderOfAStreamStopsTheTaskThatFollowsTheCopy() async {
        let (updates, letGo) = updatesThatSayWhenLetGo()
        let stream = MarfaShellBackend.catalogChanges(following: updates)
        let reader = Task { for await _ in stream {} }
        reader.cancel()
        await reader.value
        #expect(await eventually { letGo.isRaised })
    }

    // MARK: Edge changes

    @Test func anEdgeAddedOrRemovedSaysEdges() async throws {
        let rig = try Rig()
        var changes = rig.backend.edgeChanges().makeAsyncIterator()
        for rows in [ChangedRows(edges: ["e"]), ChangedRows(removedEdges: ["e"])] {
            rig.fake.sendUpdate(CopyUpdate(reread: .parts(.init(rows: rows)), connection: .following))
            #expect(await changes.next() != nil)
        }
    }

    @Test func readingEverythingAgainSaysEdges() async throws {
        let rig = try Rig()
        var changes = rig.backend.edgeChanges().makeAsyncIterator()
        rig.fake.sendUpdate(CopyUpdate(reread: .everything, connection: .following))
        #expect(await changes.next() != nil)
    }

    @Test func anItemTableViewOrQueueChangeSaysNothingOfEdges() {
        #expect(!MarfaShellBackend.changesEdges(.parts(.init(rows: ChangedRows(items: ["a"], removedItems: ["b"])))))
        #expect(!MarfaShellBackend.changesEdges(.parts(.init(queue: true))))
        #expect(!MarfaShellBackend.changesEdges(.parts(.init(views: true))))
        #expect(!MarfaShellBackend.changesEdges(.parts(.init(catalog: true))))
    }
}
