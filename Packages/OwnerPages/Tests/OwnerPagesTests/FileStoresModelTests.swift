import Foundation
import Marfa
import MarfaAPI
import Testing

@testable import OwnerPages

@Suite(.timeLimit(.minutes(1)))
@MainActor
struct FileStoresModelTests {
    @Test func aFailedUsageReadAfterTheStoresLoadedKeepsThePageLoadedAndSaysWhy() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch request.path {
            case "/blobs/stores": .ok("{\"data\":[],\"min_copies\":1}")
            case "/blobs/orphans": .ok("{\"data\":[],\"next\":null,\"count\":0,\"size_bytes\":0,\"found_at\":null}")
            default: .refusal(500, "internal_error", "the disk is unreadable")
            }
        }
        defer { scripted.stop() }
        let stores = FileStoresModel(
            context: OwnerContext(server: try scripted.server(), grants: FixedGrants([.instanceRead])))

        await stores.reload()

        #expect(stores.load == .loaded)
        #expect(stores.stores != nil)
        #expect(stores.usage == nil)
        #expect(stores.usageProblem != nil)
        #expect(stores.orphansProblem == nil)
    }

    @Test func theUnusedFilesAreReadAsTheTotalsOfTheWholeListNotAPageOfIt() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch request.path {
            case "/blobs/stores": .ok("{\"data\":[],\"min_copies\":1}")
            case "/blobs/orphans":
                .ok(
                    "{\"data\":[{\"hash\":\"sha256:\(String(repeating: "a", count: 64))\",\"mime_type\":\"image/png\","
                        + "\"size_bytes\":1000,\"reported_at\":\"2026-12-11T20:00:00Z\"}],"
                        + "\"next\":\"more\",\"count\":482,\"size_bytes\":9100000,\"found_at\":\"2026-12-12T04:00:00Z\"}"
                )
            default: .refusal(500, "internal_error", "the disk is unreadable")
            }
        }
        defer { scripted.stop() }
        let stores = FileStoresModel(
            context: OwnerContext(server: try scripted.server(), grants: FixedGrants([.instanceRead])))

        await stores.reload()

        let unused = try #require(stores.unused)
        #expect(unused.count == 482)
        #expect(unused.bytes == 9_100_000)
        #expect(unused.foundAt == Date(timeIntervalSince1970: 1_797_048_000))
        #expect(scripted.requests(to: "/blobs/orphans").map(\.query) == ["limit=1"], "One file is read, not the list.")
    }

    @Test(arguments: [
        ("\"found_at\":null", false),
        ("\"found_at\":\"2026-12-12T04:00:00Z\"", true),
    ])
    func aScanThatFailedOrNeverRanIsNotReadAsNoUnusedFiles(foundAt: String, clean: Bool) async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch request.path {
            case "/blobs/stores": .ok("{\"data\":[],\"min_copies\":1}")
            case "/blobs/orphans": .ok("{\"data\":[],\"next\":null,\"count\":0,\"size_bytes\":0,\(foundAt)}")
            default: .refusal(500, "internal_error", "the disk is unreadable")
            }
        }
        defer { scripted.stop() }
        let stores = FileStoresModel(
            context: OwnerContext(server: try scripted.server(), grants: FixedGrants([.instanceRead])))
        #expect(!stores.noUnusedFiles)

        await stores.reload()

        #expect(stores.noUnusedFiles == clean)
    }

    @Test func nothingLoadedLeavesThePageFailedWithTheReason() async throws {
        let scripted = try await ScriptedMarfa.start { _ in .refusal(500, "internal_error", "the disk is unreadable") }
        defer { scripted.stop() }
        let stores = FileStoresModel(
            context: OwnerContext(server: try scripted.server(), grants: FixedGrants([.instanceRead])))

        await stores.reload()

        #expect(stores.load.failure != nil)
        #expect(stores.stores == nil)
    }

    @Test func blobsManageAloneDoesNotOpenThePageOrMakeACall() async throws {
        let scripted = try await ScriptedMarfa.start { _ in .refusal(403, "forbidden") }
        defer { scripted.stop() }
        let stores = FileStoresModel(
            context: OwnerContext(server: try scripted.server(), grants: FixedGrants([.blobsManage])))

        await stores.reload()

        #expect(!stores.canManage)
        #expect(stores.load == .notLoaded)
    }
}
