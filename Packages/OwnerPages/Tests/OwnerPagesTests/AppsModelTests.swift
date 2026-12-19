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
            case ("PATCH", "/grants/g-1"):
                held.withLock { $0 = ["user.note:read", "user.task:write"] }
                return .refusal(409, "conflict", "the grant changed")
            default: return .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let apps = AppsModel(
            context: OwnerContext(server: try scripted.server(), grants: FixedGrants.everything, clientID: "browser"))
        await apps.reload()
        let grant = try #require(apps.grants.first)

        await apps.narrow(grant, to: ["user.note:read"])

        #expect(apps.problem == .refused(.changedDuringCall))
        #expect(apps.grants.first?.scopes == ["user.note:read", "user.task:write"])
    }

    @Test func thisAppsOwnGrantIsNeitherNarrowedNorDisconnected() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            request.method == "GET" ? .ok(grantsJSON(scopes: ["user.note:read", "user.note:write"])) : .ok("{}")
        }
        defer { scripted.stop() }
        let server = try scripted.server()
        let own = AppsModel(context: OwnerContext(server: server, grants: FixedGrants.everything, clientID: "client-9"))
        await own.reload()
        let grant = try #require(own.grants.first)
        #expect(own.isOwn(grant))

        await own.narrow(grant, to: ["user.note:read"])
        #expect(await own.disconnect(grant, revokingKeys: false, removingData: false) == false)
        #expect(scripted.writes.isEmpty)

        let other = AppsModel(
            context: OwnerContext(server: server, grants: FixedGrants.everything, clientID: "client-1"))
        #expect(!other.isOwn(grant))
    }

    @Test func deletingTheDataOfSeveralNamespacesAddsUpWhatEachDeletedAndLeft() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/grants"):
                return .ok(
                    #"{"data":[{"id":"g-1","kind":"app","client_id":"client-9","client_name":"Notes","origins":[],"scopes":[],"vendors":["one","two"],"status":"active","granted_at":"2026-12-01T10:00:00.000Z","last_used_at":null}]}"#
                )
            case ("DELETE", "/app-vendors/one/data"):
                return .ok(#"{"removed_items":3,"removed_types":1,"remaining_items":0}"#)
            case ("DELETE", "/app-vendors/two/data"):
                return .ok(#"{"removed_items":0,"removed_types":0,"remaining_items":4}"#)
            default:
                return .ok(#"{"vendor":"one","client_id":null,"types":[],"data":[],"next_cursor":null}"#)
            }
        }
        defer { scripted.stop() }
        let apps = AppsModel(context: OwnerContext(server: try scripted.server(), grants: FixedGrants.everything))
        await apps.reload()
        await apps.removeData(of: try #require(apps.grants.first))

        #expect(apps.removal == AppDataRemovalTotal(removedItems: 3, remainingItems: 4))
        #expect(apps.problem != nil)
    }

    @Test func disconnectingAnAppAndItsDataNamesTheInstanceSoAnotherMarfaAtTheAddressIsNotHit() async throws {
        let instance = "01a1011b-b5e5-7be6-8f3b-77492475b5a4"
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/grants"): return .ok(grantsJSON(scopes: ["user.note:read"]))
            case ("DELETE", "/grants/g-1"): return .ok("{}")
            default: return .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let apps = AppsModel(
            context: OwnerContext(
                server: try scripted.server(), grants: FixedGrants.everything, instanceID: instance, clientID: "browser"
            ))
        await apps.reload()

        #expect(await apps.disconnect(try #require(apps.grants.first), revokingKeys: false, removingData: true))

        let sent = try #require(scripted.writes.first)
        #expect(sent.method == "DELETE" && sent.path == "/grants/g-1")
        #expect(sent.headers["x-marfa-instance-id"] == instance)
    }
}
