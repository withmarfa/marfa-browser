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
            case "/blobs/orphans": .ok("{\"data\":[]}")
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
