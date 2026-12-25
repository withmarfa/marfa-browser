import AppKit
import BrowserCore
import Foundation
import Marfa
import MarfaAPI
import SwiftUI
import Synchronization
import TestSupport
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

    /// The Update button of the Overview, in a real window that is made but never shown.
    @Test func anUpdateAnotherMarfaRefusesSaysWhyAndTheStatusStays() async throws {
        let scripted = try await ScriptedMarfa.start { request in
            switch (request.method, request.path) {
            case ("GET", "/overview"): .ok(overview)
            case ("GET", "/update"): .ok(updateStatus(available: true))
            case ("POST", "/update") where request.headers["x-marfa-instance-id"] == instance:
                .refusal(409, "instance_changed")
            default: .refusal(404, "not_found")
            }
        }
        defer { scripted.stop() }
        let surface = OwnerSurface(
            server: try scripted.server(), held: [.instanceRead, .instanceMaintain], scopes: nil, instanceID: instance,
            clientID: nil, instanceHost: "marfa.test", unsaved: nil, navigation: NavigationHub(),
            sync: RenderSync(state: .connected), types: { [] }, heldTypes: { [] }, typeCounts: { _ in [:] },
            tags: { TagReading(tags: [], completeness: .complete) }, itemTitles: { _ in [:] }, folders: NoFolders(),
            thisMacHost: FakeThisMacHost(), bridge: FakeBridge(), signOut: {}, signInAgain: { _ in })
        await surface.models.overview.reload()
        NSWindow.turnOnAccessibility()
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 900, height: 1200), styleMask: [.titled], backing: .buffered,
            defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView = NSHostingView(rootView: surface.pane(for: .overview))
        try await settle(window) { window.shows(Words.actionUpdate.string) }

        try window.press(Words.actionUpdate.string)

        try await settle(window) { window.shows(Words.failureInstanceChanged.string) }
        #expect(window.shows(Words.actionUpdate.string), "The release still waits.")
    }
}
