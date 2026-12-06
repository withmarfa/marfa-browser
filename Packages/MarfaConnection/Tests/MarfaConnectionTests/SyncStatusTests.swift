import BrowserCore
import Foundation
import Marfa
import MarfaTesting
import Testing

@testable import MarfaConnection

@MainActor
struct SyncStatusTests {
    private func status(_ keeper: RecordingKeeper = RecordingKeeper()) -> (SyncStatus, FakeCopy, RecordingKeeper) {
        let fake = Fixtures.fake([Fixtures.item("a", body: "x")])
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

    @Test func itReadsTheQueueCountsFromTheKeeperWhenTheQueueChanges() async throws {
        let (status, fake, keeper) = status()
        keeper.script(counts: QueueCounts(unsent: 2, refused: 1))
        fake.sendUpdate(CopyUpdate(reread: .everything, connection: .following))
        #expect(await eventually { status.unsent == 2 && status.refused == 1 })
    }

    @Test func catchUpNowSendsThenAsksOnceEach() async throws {
        let (status, _, keeper) = status()
        let when = Date(timeIntervalSince1970: 1_800_000_100)
        keeper.script(counts: .none, caughtUpAt: when)
        await status.catchUpNow()
        #expect(keeper.sends == 1)
        #expect(keeper.catchUps == 1)
        #expect(status.lastCaughtUp == when)
        #expect(status.isCatchingUp == false)
    }

    @Test func aCopyThatNeedsFillingIsFilledOnceEachTimeItComesToNeedIt() async throws {
        let (syncStatus, fake, keeper) = status()
        defer { withExtendedLifetime(syncStatus) {} }
        let needs = CopyUpdate(reread: .everything, connection: .needsHydration(nil))
        fake.sendUpdate(needs)
        #expect(await eventually { keeper.hydrations == 1 })
        fake.sendUpdate(needs)
        try? await Task.sleep(for: .milliseconds(200))
        #expect(keeper.hydrations == 1)
    }

    @Test func aCopyThatNeedsFillingAgainAfterGoingOfflineIsFilledAgain() async throws {
        let (syncStatus, fake, keeper) = status()
        defer { withExtendedLifetime(syncStatus) {} }
        fake.sendUpdate(CopyUpdate(reread: .everything, connection: .needsHydration(nil)))
        #expect(await eventually { keeper.hydrations == 1 })
        fake.sendUpdate(CopyUpdate(reread: .everything, connection: .offline(.network(message: "offline"))))
        #expect(await eventually { syncStatus.connection != .needsHydration(nil) })
        fake.sendUpdate(CopyUpdate(reread: .everything, connection: .needsHydration(nil)))
        #expect(await eventually { keeper.hydrations == 2 })
    }

    @Test func catchUpNowFillsACopyThatNeedsItInsteadOfAskingForChanges() async throws {
        let (syncStatus, fake, keeper) = status()
        fake.sendUpdate(CopyUpdate(reread: .everything, connection: .needsHydration(nil)))
        #expect(await eventually { keeper.hydrations == 1 && syncStatus.connection == .needsHydration(nil) })
        await syncStatus.catchUpNow()
        #expect(keeper.sends == 1)
        #expect(keeper.hydrations == 2)
        #expect(keeper.catchUps == 0)
    }

    @Test func thePackageKeeperCountsWhatIsUnsentAndWhatWasRefused() async throws {
        let fake = Fixtures.fake([Fixtures.item("a", title: "A"), Fixtures.item("b", title: "B")])
        fake.verdict = { write in write.itemId == "b" ? .refused(Refusal(reason: "validation_error")) : nil }
        _ = try await fake.copy.items.update("a", Edit(properties: ["title": .string("x")], baseVersion: 1))
        _ = try await fake.copy.items.update("b", Edit(properties: ["title": .string("y")], baseVersion: 1))
        let keeper = PackageCopyKeeper(copy: fake.copy)
        let counts = await keeper.sendWrites()
        #expect(counts == QueueCounts(unsent: 1, refused: 1))
        #expect(await keeper.counts() == counts)
    }
}
