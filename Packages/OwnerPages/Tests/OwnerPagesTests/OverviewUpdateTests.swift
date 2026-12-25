import Foundation
import Marfa
import MarfaAPI
import Synchronization
import Testing

@testable import OwnerPages

private let instance = "01a1011b-b5e5-7be6-8f3b-77492475b5a4"

private let overview =
    "{\"instance\":{\"name\":\"Mine\",\"version\":\"0.0.133\"},\"credential\":{\"kind\":\"owner\",\"permissions\":[\"instance.read\"]},\"total\":3}"

/// An update status with a newer release waiting or none, as the Marfa answers `GET /update`.
private func updateStatus(available: Bool) -> String {
    "{\"release\":\"0.0.133\",\"check_enabled\":true,\"checked_at\":\"2026-12-12T09:16:00Z\",\"check_error\":null,"
        + "\"latest\":{\"release\":\"0.0.134\",\"published_at\":\"2026-12-10T10:00:00Z\"},\"available\":\(available),"
        + "\"method\":\"automatic\",\"step\":null,\"progress\":{\"state\":\"idle\",\"release\":null},\"last\":null}"
}

@Suite(.timeLimit(.minutes(1)))
@MainActor
struct OverviewUpdateTests {
    private func model(_ scripted: ScriptedMarfa, grants: any OwnerGrants) throws -> OverviewModel {
        OverviewModel(
            context: OwnerContext(server: try scripted.server(), grants: grants, instanceID: instance))
    }

    @Test func updateIsOfferedOnlyWhenANewerReleaseIsAvailable() async throws {
        let available = Mutex(false)
        let scripted = try await ScriptedMarfa.start { request in
            switch request.path {
            case "/overview": .ok(overview)
            case "/attention": .ok("{\"data\":[]}")
            case "/update": .ok(updateStatus(available: available.withLock { $0 }))
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let model = try model(scripted, grants: FixedGrants.everything)
        await model.reload()
        #expect(!model.updateAvailable)

        available.withLock { $0 = true }
        await model.checkForUpdates()
        #expect(model.updateAvailable)
        #expect(scripted.requests(to: "/update").count == 2)
    }

    @Test func startingAnUpdateNeedsInstanceMaintain() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            request.path == "/update" ? .ok(updateStatus(available: true)) : .refusal(404, "not_found")
        }
        defer { scripted.stop() }
        let model = try model(scripted, grants: FixedGrants([.instanceRead]))
        await model.reload()

        #expect(!model.updateAllowance.isAllowed)
        await model.startUpdate()
        #expect(!scripted.requests.contains { $0.method == "POST" })
    }

    @Test func aPermittedOwnerStartsTheUpdate() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            request.path == "/update" ? .ok(updateStatus(available: true)) : .refusal(404, "not_found")
        }
        defer { scripted.stop() }
        let model = try model(scripted, grants: FixedGrants.everything)
        await model.startUpdate()

        #expect(scripted.requests.contains { $0.method == "POST" && $0.path == "/update" })
    }

    @Test func anUpdateMeantForAnotherMarfaIsRefusedAndTheStatusStays() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.headers["x-marfa-instance-id"]) {
            case ("GET", _): .ok(updateStatus(available: true))
            case (_, instance): .refusal(409, "instance_changed")
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let model = try model(scripted, grants: FixedGrants.everything)
        await model.checkForUpdates()
        let status = model.update
        await model.startUpdate()

        #expect(model.failures[.update] == .instanceChanged)
        #expect(model.update == status && model.updateAvailable)
    }
}
