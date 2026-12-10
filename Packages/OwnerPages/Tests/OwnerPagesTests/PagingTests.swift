import Foundation
import Marfa
import MarfaAPI
import Synchronization
import TestSupport
import Testing

@testable import OwnerPages

private func auditPage(_ ids: [String], next: String?) -> String {
    let rows = ids.map {
        #"{"actor":null,"id":"\#($0)","created_at":"2026-12-01T10:00:00.000Z","key_id":null,"action":"key.create","resource_type":"key","resource_id":null,"client_ip":null,"details":{}}"#
    }
    let cursor = next.map { "\"\($0)\"" } ?? "null"
    return "{\"data\":[\(rows.joined(separator: ","))],\"next_cursor\":\(cursor)}"
}

private func appDataPage(_ ids: [String], next: String?) -> String {
    let rows = ids.map {
        #"{"id":"\#($0)","type":"app.notes.note","version":1,"name":"Note","source":"notes","state":"active","created_at":"2026-12-01T10:00:00.000Z","web_url":"https://example.com/\#($0)","app_url":"https://example.com/app/\#($0)"}"#
    }
    let cursor = next.map { "\"\($0)\"" } ?? "null"
    return
        "{\"vendor\":\"notes\",\"client_id\":null,\"types\":[],\"data\":[\(rows.joined(separator: ","))],\"next_cursor\":\(cursor)}"
}

@Suite(.timeLimit(.minutes(1)))
@MainActor
struct PagingTests {
    @Test func twoOverlappingLoadsOfTheAuditLogAppendOnePage() async throws {
        let gate = BlockingGate()
        let held = Mutex(false)
        let scripted = try await ScriptedMarfa.start { request in
            guard request.query.contains("cursor") else { return .ok(auditPage(["a1"], next: "c1")) }
            if !held.withLock({
                let was = $0
                $0 = true
                return was
            }) {
                gate.hold()
            }
            return .ok(auditPage(["a2"], next: nil))
        }
        defer { scripted.stop() }
        let log = AuditLogModel(context: OwnerContext(server: try scripted.server(), grants: FixedGrants.everything))
        await log.reload()

        let first = Task { await log.loadMore() }
        try await reach { gate.arrivals > 0 }
        await log.loadMore()
        gate.open()
        await first.value

        #expect(log.entries.map(\.id) == ["a1", "a2"])
        #expect(scripted.requests.filter { $0.query.contains("cursor") }.count == 1)
    }

    @Test func twoOverlappingLoadsOfAnAppsDataAppendOnePage() async throws {
        let gate = BlockingGate()
        let held = Mutex(false)
        let scripted = try await ScriptedMarfa.start { request in
            guard request.query.contains("cursor") else { return .ok(appDataPage(["i1"], next: "c1")) }
            if !held.withLock({
                let was = $0
                $0 = true
                return was
            }) {
                gate.hold()
            }
            return .ok(appDataPage(["i2"], next: nil))
        }
        defer { scripted.stop() }
        let apps = AppsModel(context: OwnerContext(server: try scripted.server(), grants: FixedGrants.everything))
        await apps.showData(of: "notes")

        let first = Task { await apps.loadMoreData(of: "notes") }
        try await reach { gate.arrivals > 0 }
        await apps.loadMoreData(of: "notes")
        gate.open()
        await first.value

        #expect(apps.dataItems.map(\.id) == ["i1", "i2"])
        #expect(scripted.requests.filter { $0.query.contains("cursor") }.count == 1)
    }
}
