import AppKit
import BrowserCore
import BrowserDesign
import SwiftUI
import Testing

import enum Marfa.Tier

@testable import BrowserShell

/// Draws the status popover and the lists the polish pass fixed, to pictures, as ``ShellRenderTests`` does.
///
///
///     BROWSER_SHELL_RENDER_DIR=/tmp/status swift test --disable-keychain --filter StatusRenderTests
@Suite(.enabled(if: ProcessInfo.processInfo.environment["BROWSER_SHELL_RENDER_DIR"] != nil))
@MainActor struct StatusRenderTests {
    @Test(arguments: [ColorScheme.light, .dark])
    func drawsThePopoverAndTheFixedLists(colorScheme: ColorScheme) async throws {
        let folder = URL(
            fileURLWithPath: try #require(ProcessInfo.processInfo.environment["BROWSER_SHELL_RENDER_DIR"]))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = colorScheme == .dark ? "dark" : "light"

        let refused = HeldChange(
            id: "r1", itemID: "a2", itemTitle: "Monstera on the landing", itemType: "core.note", what: "Text",
            standing: .refused, reason: "Not accepted: Species is required", canSendAgain: false, canOpen: true,
            text: KeptText(title: "Monstera", body: "Water weekly."))
        let blocked = HeldChange(
            id: "r2", itemID: "a0", itemTitle: "Packing list for Lisbon", itemType: "core.note", what: "Text",
            standing: .refused, reason: "Could not be sent. It will be tried again.", canSendAgain: true, canOpen: true,
            text: KeptText(body: "Passport"))
        let waiting = (0..<7).map {
            HeldChange(
                id: "w\($0)", itemID: "a\($0)", itemTitle: "Waiting item \($0)", itemType: "core.note", what: "Tag",
                standing: .waiting, reason: nil)
        }
        let cases: [(String, [HeldChange], ChangeCounts, CatchUp?, SyncStatus?)] = [
            ("N1-Catching-Up", [], .none, CatchUp(have: 1240, expected: 4812), .catchingUp),
            ("N3-Refused", [refused, blocked], ChangeCounts(refused: 2), nil, nil),
            ("V5b-Waiting", waiting, ChangeCounts(unsent: 7), nil, nil),
            (
                "V5b-Refused-And-Waiting-Offline", [refused] + waiting, ChangeCounts(unsent: 7, refused: 1), nil,
                .offline
            ),
        ]
        for (page, held, counts, catchUp, status) in cases {
            let changes = RenderChanges(counts: counts, catchUp: catchUp, held: held)
            let rig = try RenderRig(world: RenderWorld.rows, place: .home, changes: changes)
            await rig.marfa.catalog.read()
            let view = StatusPanel(model: rig.model, status: status, held: held)
                .background(DesignColor.panel)
            try write(
                view, size: NSSize(width: 380, height: 520),
                to: folder.appending(path: "\(page)-\(name).png"), in: colorScheme)
        }

        try await page("K01-Home-Footer", at: .home, folder: folder, name: name, colorScheme: colorScheme)
        try await page("A01-Collection", at: .collection("c1"), folder: folder, name: name, colorScheme: colorScheme)
        try await page("N7-Empty-List", at: .tag("nothing"), folder: folder, name: name, colorScheme: colorScheme)
        try await page("K06-Folded-List", at: .allItems, folder: folder, name: name, colorScheme: colorScheme) {
            $0.services.preferences.itemOpening = .besideList
            $0.open("a2")
        }
        let folded: [(String, Place)] = [
            ("K06-Folded-Collection", .collection("c1")), ("K06-Folded-Type", .type("core.note")),
        ]
        for (page, place) in folded {
            try await self.page(page, at: place, folder: folder, name: name, colorScheme: colorScheme) {
                $0.services.preferences.itemOpening = .besideList
                $0.open("a2")
            }
        }
    }

    private func page(
        _ page: String, at place: Place, folder: URL, name: String, colorScheme: ColorScheme,
        change: (ShellModel) -> Void = { _ in }
    ) async throws {
        let rig = try RenderRig(world: RenderWorld.rows, place: place, host: "mira.marfa.so")
        await rig.marfa.catalog.read()
        rig.model.sync()
        change(rig.model)
        rig.model.page.placeItem?.prefetch(0..<1)
        if let listing = rig.model.page.listing { listing.prefetch(0..<min(listing.count, 60)) }
        try write(
            PageView(model: rig.model, homeAttention: { AnyView(EmptyView()) }), size: ShellRenderTests.size,
            to: folder.appending(path: "\(page)-\(name).png"), in: colorScheme)
    }

    private func write(_ view: some View, size: NSSize, to url: URL, in colorScheme: ColorScheme) throws {
        for textSize in RenderTextSize.all {
            let host = NSHostingView(
                rootView: view.frame(width: size.width, height: size.height)
                    .environment(\.colorScheme, colorScheme).environment(\.controlActiveState, .key)
                    .environment(\.locale, Locale(identifier: "en_GB")).interfaceTextSize(textSize))
            host.appearance = NSAppearance(named: colorScheme == .dark ? .darkAqua : .aqua)
            host.frame = NSRect(origin: .zero, size: size)
            let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: true)
            window.contentView = host
            host.layoutSubtreeIfNeeded()
            let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            try #require(bitmap.representation(using: .png, properties: [:])).write(
                to: RenderTextSize.url(url, at: textSize))
        }
    }

}

/// Changes held and counted as given, for drawing the popover.
@MainActor
@Observable
final class RenderChanges: ChangeReading {
    let counts: ChangeCounts
    let catchUp: CatchUp?
    let lastCaughtUp: Date? = RenderWorld.at(0.1)
    private let held: [HeldChange]

    init(counts: ChangeCounts = .none, catchUp: CatchUp? = nil, held: [HeldChange] = []) {
        self.counts = counts
        self.catchUp = catchUp
        self.held = held
    }

    func heldChanges() async throws -> [HeldChange] { held }
    func sendAgain(_ id: String) async -> String? { nil }
}
