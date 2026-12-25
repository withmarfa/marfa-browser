import AppKit
import BrowserDesign
import Marfa
import MarfaAPI
import SwiftUI
import Synchronization
import TestSupport
import Testing

@testable import OwnerPages

/// The Add Host sheet's content in a real window that is made but never shown, there while the Hosts page would present
/// it.
@MainActor @Suite(.serialized, .timeLimit(.minutes(1)))
struct HostLinkSheetTests {
    @MainActor @Observable final class Page {
        let connectors: ConnectorsModel
        var addingHost = true
        /// Whether the window still shows the page at all.
        var isOpen = true

        init(connectors: ConnectorsModel) { self.connectors = connectors }

        var showsSheet: Binding<Bool> {
            HostLinkSheet.isShown(
                connectors, addingHost: Binding(get: { self.addingHost }, set: { self.addingHost = $0 }))
        }
    }

    private struct Content: View {
        @Bindable var page: Page

        var body: some View {
            if page.isOpen, page.showsSheet.wrappedValue {
                HostLinkSheet(connectors: page.connectors, addingHost: $page.addingHost)
            }
        }
    }

    private struct Rig {
        let page: Page
        let window: NSWindow
        let server: ScriptedMarfa

        var hostReads: Int { server.requests(to: "/connector-hosts").count { $0.method == "GET" } }

        @MainActor func close() {
            window.close()
            server.stop()
        }
    }

    /// The sheet with "Laptop" typed, over a Marfa whose hosts the page has read once.
    private func open(
        _ marfa: HostMarfa, confirm: (@MainActor (UInt64) async throws(MarfaError) -> Void)? = nil
    ) async throws -> Rig {
        NSWindow.turnOnAccessibility()
        let server = try await ScriptedMarfa.start { marfa.answer($0) }
        let page = Page(
            connectors: ConnectorsModel(
                context: OwnerContext(
                    server: try server.server(), grants: FixedGrants.everything, instanceID: PluginFixtures.instance,
                    confirm: confirm)))
        await page.connectors.reloadHosts()
        page.connectors.hostName = "Laptop"
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 600, height: 400), styleMask: [.titled], backing: .buffered,
            defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: Content(page: page))
        try await settle(window) { window.shows(BrowserDesign.Words.add.string) }
        return Rig(page: page, window: window, server: server)
    }

    /// What takes the sheet away but its Cancel: Escape, which sets the binding the page presents it with, and Close
    /// Marfa or a sign-out, which take the page away.
    enum Dismissal: CaseIterable {
        case escape, closeMarfa
    }

    @Test(arguments: Dismissal.allCases)
    func aSheetTakenAwayWhileTheOwnerConfirmsMakesNoHost(_ dismissal: Dismissal) async throws {
        let marfa = HostMarfa(challenges: true)
        let confirming = Gate()
        let rig = try await open(marfa) { _ throws(MarfaError) in
            await confirming.wait()
            marfa.challenges.withLock { $0 = false }
        }
        defer { rig.close() }
        try rig.window.press(BrowserDesign.Words.add.string)
        try await reach { confirming.arrivals == 1 }

        switch dismissal {
        case .escape: rig.page.showsSheet.wrappedValue = false
        case .closeMarfa: rig.page.isOpen = false
        }
        try await settle(rig.window) { !rig.window.shows(BrowserDesign.Words.add.string) }
        confirming.open()

        // The page reads the hosts again once the add has ended, whether or not it made one.
        try await reach { rig.hostReads == 2 }
        #expect(marfa.names == ["Studio Mac", "Server"])
        #expect(rig.server.writes.count == 1)
        #expect(rig.page.connectors.link == nil)
    }

    @Test func escapeDropsTheNameTypedAndTheFailureShown() async throws {
        let marfa = HostMarfa(challenges: true)
        let rig = try await open(marfa)
        defer { rig.close() }
        #expect(!(await rig.page.connectors.addHost(confirmingWith: nil)))
        #expect(rig.page.connectors.problem != nil)

        rig.page.showsSheet.wrappedValue = false

        #expect(!rig.page.addingHost)
        #expect(rig.page.connectors.problem == nil)
        #expect(!rig.page.connectors.hasUnsavedDraft)
    }

    @Test func theLinkReplacesTheNameInTheSheetUntilDone() async throws {
        let marfa = HostMarfa()
        let rig = try await open(marfa)
        defer { rig.close() }

        try rig.window.press(BrowserDesign.Words.add.string)
        try await settle(rig.window) { rig.page.connectors.link != nil && !rig.page.addingHost }

        #expect(rig.window.shows(Words.linkFor("Laptop")))
        #expect(rig.page.connectors.hosts.map(\.name).contains("Laptop"))
        #expect(!rig.page.connectors.hasUnsavedDraft)

        try rig.window.press(BrowserDesign.Words.done.string)
        try await settle(rig.window) { !rig.window.shows(Words.linkFor("Laptop")) }
        #expect(rig.page.connectors.link == nil)
    }
}
