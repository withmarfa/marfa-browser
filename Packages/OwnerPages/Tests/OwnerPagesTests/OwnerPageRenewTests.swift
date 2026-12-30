import AuthenticationServices
import BrowserCore
import Foundation
import Marfa
import MarfaAPI
import Observation
import SwiftUI
import Synchronization
import Testing

@testable import OwnerPages

/// The storage usage the Marfa answers with, so a read of it succeeds in a test.
private let usageBody =
    "{\"blobs\":{\"count\":0,\"total_bytes\":0,\"by_kind\":{\"image\":{\"count\":0,\"total_bytes\":0},"
    + "\"pdf\":{\"count\":0,\"total_bytes\":0},\"audio_video\":{\"count\":0,\"total_bytes\":0},"
    + "\"other\":{\"count\":0,\"total_bytes\":0}}},\"storage\":{}}"

private let madeKey = """
    {"id":"k-1","key":"mk_1","label":"Reader","source":"reader","sources":["reader"],"permissions":[],
     "oauth_client_id":null,"default_tier":"library","type_permissions":{},"extension_permissions":{},
     "edge_permissions":{},"metadata_permissions":{},"profile_permissions":{},"enforcement_override":null,
     "created_at":"2026-12-01T10:00:00.000Z","expires_at":null,"last_used_at":null}
    """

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
            case "/blobs/orphans": .ok("{\"data\":[],\"next\":null,\"count\":0,\"size_bytes\":0,\"found_at\":null}")
            default: .ok(usageBody)
            }
        }
        defer { scripted.stop() }
        let surface = OwnerSurface(
            server: try scripted.server(), held: [], scopes: nil, instanceID: nil, clientID: nil,
            instanceHost: "marfa.test", unsaved: nil, navigation: NavigationHub(), sync: FollowingSync(),
            types: { [] }, heldTypes: { [] }, typeCounts: { _ in [:] },
            tags: { TagReading(tags: [], completeness: .complete) },
            itemTitles: { _ in [:] }, folders: NoFolders(), thisMacHost: FakeThisMacHost(), bridge: FakeBridge(),
            signOut: {},
            signInAgain: { _ in })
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

    @Test func aRefusedKeyIsOfferedASignInOnceForEachTryAndIsMadeOnceTheOwnerAllowsIt() async throws {
        let allowed = Mutex(false)
        let scripted = try await ScriptedMarfa.start { _ in
            allowed.withLock { $0 }
                ? .ok(madeKey)
                : .refusal(
                    403, "forbidden", "needs more",
                    details: #"{"grant":{"kind":"extension","name":"app.cursor","level":"write"}}"#)
        }
        defer { scripted.stop() }
        let server = try scripted.server()
        let permissions = Set(OwnerAccess.permissions)
        let every = Set(OwnerAccess.scopes)
        let surface = OwnerSurface(
            server: server, held: permissions, scopes: every.subtracting(["extension.*:write"]), instanceID: nil,
            clientID: "browser", instanceHost: "marfa.test", unsaved: nil, navigation: NavigationHub(),
            sync: FollowingSync(), types: { [] }, heldTypes: { [] }, typeCounts: { _ in [:] },
            tags: { TagReading(tags: [], completeness: .complete) },
            itemTitles: { _ in [:] }, folders: NoFolders(), thisMacHost: FakeThisMacHost(), bridge: FakeBridge(),
            signOut: {}, signInAgain: { _ in })
        let keys = surface.models.keys
        let session = EnvironmentValues().webAuthenticationSession
        keys.choices.label = "Reader"

        for _ in 1...2 {
            #expect(await keys.create() == nil)
            #expect(surface.asks.refusal == keys.problem)
            // The owner turns the access down, so the reason stays and the offer goes until they try again.
            await surface.signInAgain(using: session)
            #expect(surface.asks.refusal == nil)
            #expect(keys.problem != nil)
        }

        allowed.withLock { $0 = true }
        surface.renew(server: server, held: permissions, scopes: every, clientID: "browser")
        #expect(await keys.create() != nil)
        #expect(surface.asks.refusal == nil)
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
        #expect(stores.unused == nil)
        #expect(stores.orphansProblem != nil)
        #expect(stores.usageProblem == nil)
    }
}

@Suite
struct OwnerWriteGateTests {
    private let configWords = Words.permissionNotAllowedTo(Words.allowedTo(.configManage))

    @Test func aControlWithNoPermissionActsOnceTheMarfaAnswers() {
        #expect(OwnerWriteGate.blockedTip(for: .open, needs: [], grants: FixedGrants([])) == nil)
    }

    @Test func anUnansweringMarfaDisablesEveryControlWithTheOfflineLine() {
        let everything = FixedGrants.everything
        let offline: [OwnerPageAccess] = [.notAnswering(lastAnswered: nil), .opening, .noMarfa, .signedOut]
        for access in offline {
            let tipWithPermission = OwnerWriteGate.blockedTip(for: access, needs: [.configManage], grants: everything)
            let tipWithoutPermission = OwnerWriteGate.blockedTip(for: access, needs: [], grants: everything)
            #expect(tipWithPermission == Words.failureOffline.string)
            #expect(tipWithoutPermission == Words.failureOffline.string)
        }
    }

    /// The Storage page is gated by `instance.read`, but its switch needs `config.manage`, so only its own permission counts.
    @Test func aControlIsHeldToItsOwnPermissionNotThePagesPermission() {
        let configOnly = LentGrants(held: [.configManage], scopes: nil)
        let access = OwnerPageAccess.needsPermission(.instanceRead)
        #expect(OwnerWriteGate.blockedTip(for: access, needs: [.configManage], grants: configOnly) == nil)
        let readOnly = LentGrants(held: [.instanceRead], scopes: nil)
        #expect(OwnerWriteGate.blockedTip(for: .open, needs: [.configManage], grants: readOnly) == configWords)
    }

    @Test func aControlWithItsPermissionHeldIsEnabledAndOneWithoutItSaysWhy() {
        let held = LentGrants(held: [.instanceMaintain], scopes: nil)
        #expect(OwnerWriteGate.blockedTip(for: .open, needs: [.instanceMaintain], grants: held) == nil)
        let lacking = Words.permissionNotAllowedTo(Words.allowedTo(.instanceRead))
        #expect(OwnerWriteGate.blockedTip(for: .open, needs: [.instanceRead], grants: held) == lacking)
    }

    @Test func aControlNeedingTwoPermissionsIsEnabledOnlyWhenBothAreHeld() {
        let both = LentGrants(held: [.schemaWrite, .connectorsManage], scopes: nil)
        #expect(OwnerWriteGate.blockedTip(for: .open, needs: [.schemaWrite, .connectorsManage], grants: both) == nil)
        let schemaOnly = LentGrants(held: [.schemaWrite], scopes: nil)
        let connectorsWords = Words.permissionNotAllowedTo(Words.allowedTo(.connectorsManage))
        #expect(
            OwnerWriteGate.blockedTip(for: .open, needs: [.schemaWrite, .connectorsManage], grants: schemaOnly)
                == connectorsWords)
        let connectorsOnly = LentGrants(held: [.connectorsManage], scopes: nil)
        let schemaWords = Words.permissionNotAllowedTo(Words.allowedTo(.schemaWrite))
        #expect(
            OwnerWriteGate.blockedTip(for: .open, needs: [.schemaWrite, .connectorsManage], grants: connectorsOnly)
                == schemaWords)
    }

    /// With two permissions missing, the tip names the first one listed, so the words do not change between renders.
    @Test func aControlNamesTheFirstMissingPermissionInOrder() {
        let neither = LentGrants(held: [], scopes: nil)
        let schemaWords = Words.permissionNotAllowedTo(Words.allowedTo(.schemaWrite))
        #expect(
            OwnerWriteGate.blockedTip(for: .open, needs: [.schemaWrite, .connectorsManage], grants: neither)
                == schemaWords)
    }

    /// A sign-in that does not say what it holds allows the control: only a permission it is known to lack disables it.
    @Test func anUnknownGrantDoesNotDisableAControl() {
        let unknown = LentGrants(held: nil, scopes: nil)
        #expect(OwnerWriteGate.blockedTip(for: .open, needs: [.configManage], grants: unknown) == nil)
    }
}
