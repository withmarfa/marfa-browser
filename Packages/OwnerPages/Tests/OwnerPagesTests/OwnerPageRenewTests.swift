import BrowserCore
import Foundation
import Marfa
import MarfaAPI
import Observation
import Testing

@testable import OwnerPages

/// The storage usage the Marfa answers with, so a read of it succeeds in a test.
private let usageBody =
    "{\"blobs\":{\"count\":0,\"total_bytes\":0,\"by_kind\":{\"image\":{\"count\":0,\"total_bytes\":0},"
    + "\"pdf\":{\"count\":0,\"total_bytes\":0},\"audio_video\":{\"count\":0,\"total_bytes\":0},"
    + "\"other\":{\"count\":0,\"total_bytes\":0}}},\"storage\":{}}"

/// A copy that is following its Marfa.
@MainActor @Observable
private final class FollowingSync: OwnerSync {
    var state: OwnerConnection = .connected
    var lastCaughtUp: Date?
    var unsentCount = 0

    func catchUpNow() async {}
}

@Suite(.timeLimit(.minutes(1)))
@MainActor
struct OwnerPageRenewTests {
    @Test func allowingMoreTakesAPageOutOfItsReadingStateAndReadsIt() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch request.path {
            case "/blobs/stores": .ok("{\"data\":[],\"min_copies\":1}")
            case "/blobs/orphans": .ok("{\"data\":[]}")
            default: .ok(usageBody)
            }
        }
        defer { scripted.stop() }
        let surface = OwnerSurface(
            server: try scripted.server(), held: [], scopes: nil, instanceID: nil, clientID: nil,
            instanceHost: "marfa.test", unsaved: nil, navigation: NavigationHub(), sync: FollowingSync(),
            types: { [] }, signOut: {}, signInAgain: { _ in })
        let files = surface.models.fileStores

        #expect(surface.access(.fileStorage) == .needsPermission(.instanceRead))
        #expect(files.load == .notLoaded)

        surface.renew(server: try scripted.server(), held: [.instanceRead], scopes: nil, clientID: nil)
        let access = surface.access(.fileStorage)
        #expect(access == .open)
        // Before the renewal's read the page has nothing to show, so it is reading.
        #expect(OwnerPageShows.of(access: access, load: files.load, hasContent: files.stores != nil) == .reading)

        // The page reads again when its grants change, which is this call.
        await files.reload()

        #expect(files.load == .loaded)
        #expect(OwnerPageShows.of(access: access, load: files.load, hasContent: files.stores != nil) == .content)
    }
}

@Suite(.timeLimit(.minutes(1)))
@MainActor
struct UnusedFilesReadTests {
    @Test func aFailedUnusedFilesReadSaysWhyWhileTheUsageStillLoads() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch request.path {
            case "/blobs/stores": .ok("{\"data\":[],\"min_copies\":1}")
            case "/blobs/orphans": .refusal(500, "internal_error", "the orphan scan failed")
            default: .ok(usageBody)
            }
        }
        defer { scripted.stop() }
        let stores = FileStoresModel(
            context: OwnerContext(server: try scripted.server(), grants: FixedGrants([.instanceRead])))

        await stores.reload()

        #expect(stores.load == .loaded)
        #expect(stores.usage != nil)
        #expect(stores.orphans.isEmpty)
        #expect(stores.problem != nil)
    }
}

@Suite
struct OwnerWriteGateTests {
    @Test func aPageThatCanWriteActsWithNoTip() {
        #expect(OwnerWriteGate.blockedTip(for: .open, lessAccess: "less") == nil)
    }

    @Test func anUnansweringMarfaDimsItsControlsWithTheOfflineLine() {
        #expect(
            OwnerWriteGate.blockedTip(for: .notAnswering(lastAnswered: nil), lessAccess: "less")
                == Words.failureOffline.string)
        #expect(OwnerWriteGate.blockedTip(for: .opening, lessAccess: "less") == Words.failureOffline.string)
    }

    @Test func aSignInWithLessAccessDimsItsControlsWithTheLessAccessLine() {
        #expect(
            OwnerWriteGate.blockedTip(for: .needsPermission(.configManage), lessAccess: "less") == "less")
    }
}
