import Foundation
import Marfa
import MarfaAPI
import Synchronization
import Testing

@testable import OwnerPages

private func grantsJSON(scopes: [String]) -> String {
    let list = scopes.map { "\"\($0)\"" }.joined(separator: ",")
    return
        #"{"data":[{"id":"g-1","kind":"app","client_id":"client-9","client_name":"Notes","origins":[],"scopes":[\#(list)],"vendors":[],"status":"active","granted_at":"2026-12-01T10:00:00.000Z","last_used_at":null}]}"#
}

@Suite(.timeLimit(.minutes(1)))
@MainActor
struct AppsModelTests {
    @Test func aNarrowingRefusedBecauseAccessChangedElsewhereReadsTheAppAgain() async throws {
        let held = Mutex(["user.note:read", "user.note:write"])
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/grants"): return .ok(grantsJSON(scopes: held.withLock { $0 }))
            case ("GET", "/app-vendors"): return .ok("{\"data\":[]}")
            case ("PATCH", "/grants/g-1"):
                held.withLock { $0 = ["user.note:read", "user.task:write"] }
                return .refusal(409, "conflict", "the grant changed")
            default: return .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let apps = AppsModel(context: OwnerContext(server: try scripted.server(), grants: FixedGrants.everything))
        await apps.reload()
        let grant = try #require(apps.grants.first)

        await apps.narrow(grant, to: ["user.note:read"])

        #expect(apps.problem == .refused(.changedDuringCall))
        #expect(apps.grants.first?.scopes == ["user.note:read", "user.task:write"])
    }
}
