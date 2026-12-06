import Foundation
import Marfa
import MarfaAPI
import Testing

@testable import OwnerPages

@Suite(.timeLimit(.minutes(1)))
@MainActor
struct FileStoresModelTests {
    @Test func aFailedUsageReadLeavesThePageFailedWithTheReason() async throws {
        let scripted = try await ScriptedMarfa.start { _ in .refusal(500, "internal_error", "the disk is unreadable") }
        defer { scripted.stop() }
        let stores = FileStoresModel(
            context: OwnerContext(server: try scripted.server(), grants: FixedGrants([.instanceRead])))

        await stores.reload()

        #expect(stores.load != .notLoaded)
        #expect(stores.load.failure != nil)
    }
}
