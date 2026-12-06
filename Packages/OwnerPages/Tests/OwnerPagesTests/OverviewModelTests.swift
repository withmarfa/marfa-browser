import Foundation
import Marfa
import MarfaAPI
import Synchronization
import Testing

@testable import OwnerPages

private let instance = "01a1011b-b5e5-7be6-8f3b-77492475b5a4"

private let overview =
    "{\"instance\":{\"name\":\"Mine\",\"version\":\"0.0.126\"},\"credential\":{\"kind\":\"owner\",\"permissions\":[\"instance.read\"]},\"total\":3}"

private func attention(_ references: [String]) -> String {
    let items = references.map { reference in
        "{\"kind\":\"backup\",\"reference\":\"" + reference + "\",\"title\":\"Title\",\"description\":\"Words\"}"
    }
    return "{\"data\":[\(items.joined(separator: ","))]}"
}

@Suite(.timeLimit(.minutes(1)))
@MainActor
struct OverviewModelTests {
    private func model(
        _ scripted: ScriptedMarfa, grants: any OwnerGrants = FixedGrants.everything,
        dismissals: any AttentionDismissals = MemoryDismissals()
    ) throws -> OverviewModel {
        OverviewModel(
            context: OwnerContext(server: try scripted.server(), grants: grants, instanceID: instance),
            dismissals: dismissals)
    }

    @Test func homeListsAtMostThreeAndADismissedItemStaysHidden() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch request.path {
            case "/overview": .ok(overview)
            case "/attention": .ok(attention(["a", "b", "c", "d", "e"]))
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let dismissals = MemoryDismissals()
        let model = try model(scripted, dismissals: dismissals)
        await model.reload()

        #expect(model.name == "Mine")
        #expect(model.needsAttention.count == 5)
        #expect(model.onHome.count == OverviewModel.homeLimit)

        model.dismiss(try #require(model.onHome.first))

        #expect(model.needsAttention.count == 4)
        #expect(dismissals.dismissed().count == 1)
    }

    @Test func aDismissalIsForgottenWhenTheItemGoesSoTheSameConcernShowsAgain() async throws {
        let present = Mutex(["a", "b"])
        let scripted = try await ScriptedMarfa.start { request in
            switch request.path {
            case "/overview": .ok(overview)
            case "/attention": .ok(attention(present.withLock { $0 }))
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let dismissals = MemoryDismissals(["backup:a"])
        let model = try model(scripted, dismissals: dismissals)
        await model.reload()
        #expect(model.needsAttention.map(\.reference) == ["b"])

        present.withLock { $0 = ["b"] }
        await model.reload()
        #expect(dismissals.dismissed().isEmpty)

        present.withLock { $0 = ["a", "b"] }
        await model.reload()
        #expect(model.needsAttention.count == 2)
    }

    @Test func withoutInstanceReadAttentionIsNotAskedFor() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            request.path == "/overview" ? .ok(overview) : .refusal(403, "forbidden")
        }
        defer { scripted.stop() }
        let model = try model(scripted, grants: FixedGrants([.configManage]))
        await model.reload()

        #expect(model.name == "Mine")
        #expect(scripted.requests.map(\.path) == ["/overview"])
        #expect(!model.healthAllowance.isAllowed)
    }

    @Test func oneFailedPartLeavesTheRestOfThePageShowing() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            request.path == "/overview" ? .ok(overview) : .refusal(500, "internal_error", "broken")
        }
        defer { scripted.stop() }
        let model = try model(scripted)
        await model.reload()

        #expect(model.name == "Mine")
        #expect(model.failures[.attention] != nil)
        #expect(model.load == .loaded)
    }

    @Test func offlineSaysSo() async throws {
        let url = try ScriptedMarfa.gone()
        let model = OverviewModel(
            context: OwnerContext(
                server: try Server(url: url, key: "mk_test"), grants: FixedGrants.everything, instanceID: instance))
        await model.reload()

        #expect(model.load.failure == .offline)
    }
}

@Suite
struct OwnerPageGateTests {
    @Test func aMissingPermissionOpensNeedsPermissionAndNamesIt() {
        let access = OwnerPageAccess.of(.backups, connection: .connected, grants: FixedGrants([.instanceRead]))
        #expect(access == .needsPermission(.backupsManage))
        #expect(!access.line(for: .backups, serverName: "Mine").isEmpty)
    }

    @Test func anyOneOfSeveralPermissionsOpensAPage() {
        #expect(
            OwnerPageAccess.of(.fileStorage, connection: .connected, grants: FixedGrants([.blobsManage])) == .open)
        #expect(
            OwnerPageAccess.of(.fileStorage, connection: .connected, grants: FixedGrants([.instanceRead])) == .open)
    }

    @Test func housekeepingAndFileStorageStayShutWithConfigManageAlone() {
        let held = FixedGrants([.configManage])
        #expect(
            OwnerPageAccess.of(.housekeeping, connection: .connected, grants: held) == .needsPermission(.instanceRead))
        #expect(
            OwnerPageAccess.of(.fileStorage, connection: .connected, grants: held) == .needsPermission(.blobsManage))
        #expect(
            OwnerPageAccess.of(.housekeeping, connection: .connected, grants: FixedGrants([.instanceRead])) == .open)
    }

    @Test func grantsThatAreNotKnownOpenThePage() {
        #expect(OwnerPageAccess.of(.backups, connection: .connected, grants: UnknownGrants()) == .open)
    }

    @Test func pagesForEverySignInAlwaysOpen() {
        for page in [OwnerPage.account, .keys, .folders, .trash] {
            #expect(OwnerPageAccess.of(page, connection: .connected, grants: FixedGrants([])) == .open)
        }
    }

    @Test func theConnectionDecidesBeforeThePermission() {
        let none = FixedGrants([])
        #expect(OwnerPageAccess.of(.backups, connection: .signedOut, grants: none) == .signedOut)
        #expect(OwnerPageAccess.of(.backups, connection: .notConnected, grants: none) == .noMarfa)
        #expect(OwnerPageAccess.of(.backups, connection: .opening, grants: none) == .opening)
        #expect(
            OwnerPageAccess.of(.backups, connection: .notAnswering(lastAnswered: nil), grants: none)
                == .notAnswering(lastAnswered: nil))
    }

    @Test func everyGatedPageSaysWhatTheAppMayNotDo() {
        for page in OwnerPage.allCases where !page.permissions.isEmpty {
            #expect(!page.lockedLine.isEmpty)
        }
    }
}

private struct UnknownGrants: OwnerGrants {
    func grants(_ permission: InstancePermission) -> Bool? { nil }
    func holds(scope: String) -> Bool? { nil }
}
