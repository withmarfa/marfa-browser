import BrowserCore
import Foundation
import Marfa
import MarfaTesting
import Testing

@testable import MarfaConnection

@MainActor
struct SyncStatusTests {
    private func status() -> (SyncStatus, FakeCopy, RecordingKeeper) {
        let fake = Fixtures.fake([Fixtures.item("a", body: "x")])
        let keeper = RecordingKeeper(copy: fake.copy)
        return (SyncStatus(copy: fake.copy, keeper: keeper), fake, keeper)
    }

    @Test func itShowsTheConnectionTheCopyReports() async throws {
        let (status, fake, _) = status()
        fake.sendUpdate(CopyUpdate(reread: .everything, connection: .following))
        #expect(await eventually { status.connection == .following })
    }

    @Test func itShowsWhenTheCopyLastCaughtUp() async throws {
        let (status, fake, _) = status()
        let when = Date(timeIntervalSince1970: 1_800_000_000)
        fake.sendUpdate(CopyUpdate(reread: .everything, connection: .following, lastSynced: when))
        #expect(await eventually { status.lastCaughtUp == when })
    }

    @Test func itShowsTheCountsTheKeeperPublishesWithoutAskingForThem() async throws {
        let (status, _, keeper) = status()
        keeper.script(counts: SyncCounts(unsent: 3, waiting: 1, stuck: 2))
        #expect(await eventually { status.unsent == 3 && status.waiting == 1 && status.refused == 2 })
        keeper.script(counts: .none)
        #expect(await eventually { status.unsent == 0 && status.waiting == 0 && status.refused == 0 })
        #expect(keeper.sends == 0)
    }

    @Test func itStartsFromTheCountsTheKeeperHolds() async throws {
        let fake = Fixtures.fake([])
        let keeper = RecordingKeeper(copy: fake.copy)
        keeper.script(counts: SyncCounts(unsent: 1, waiting: 0, stuck: 1))
        let status = SyncStatus(copy: fake.copy, keeper: keeper)
        #expect(status.unsent == 1)
        #expect(status.refused == 1)
    }

    @Test func catchUpNowLeavesSendingAndCatchingUpToTheKeeper() async throws {
        let (status, _, keeper) = status()
        let when = Date(timeIntervalSince1970: 1_800_000_100)
        keeper.script(counts: .none, caughtUpAt: when)
        await status.catchUpNow()
        #expect(keeper.catchUps == 1)
        #expect(keeper.sends == 1)
        #expect(status.lastCaughtUp == when)
        #expect(status.isCatchingUp == false)
    }

    @Test func aCopyThatNeedsFillingIsLeftToTheKeeper() async throws {
        let (status, fake, keeper) = status()
        fake.sendUpdate(CopyUpdate(reread: .everything, connection: .needsHydration(nil)))
        #expect(await eventually { status.connection == .needsHydration(nil) })
        await status.catchUpNow()
        #expect(keeper.catchUps == 1)
    }

    @Test func theDriverCountsUnsentWaitingAndStuckWrites() async throws {
        let fake = Fixtures.fake([Fixtures.item("a", title: "A"), Fixtures.item("b", title: "B")])
        fake.verdict = { write in write.itemId == "b" ? .refused(Refusal(reason: "validation_error")) : nil }
        let driver = driver(fake)
        let status = SyncStatus(copy: fake.copy, keeper: driver)
        _ = try await driver.update("a", Edit(properties: ["title": .string("x")], baseVersion: 1))
        _ = try await driver.update("b", Edit(properties: ["title": .string("y")], baseVersion: 1))
        let counts = await driver.sendNow()
        #expect(counts.unsent == 1)
        #expect(counts.stuck == 1)
        #expect(await eventually { status.unsent == 1 && status.refused == 1 })
        await driver.close()
    }
}
