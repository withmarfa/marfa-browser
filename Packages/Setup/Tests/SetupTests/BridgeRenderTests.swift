import AppKit
import AppleBridgeControl
import BrowserCore
import BrowserDesign
import Foundation
import SwiftUI
import TestSupport
import Testing

@testable import Setup

/// Draws This Mac's Apple Bridge section and each step of the walk-through, in light and dark at each text size, with
/// no window on the screen.
///
/// It runs only when `THIS_MAC_RENDER_DIR` names a folder to write to:
///
///     THIS_MAC_RENDER_DIR=/tmp/this-mac swift test --disable-keychain --filter BridgeRenderTests
@Suite(.enabled(if: ProcessInfo.processInfo.environment["THIS_MAC_RENDER_DIR"] != nil))
@MainActor struct BridgeRenderTests {
    private static let approvedAt = Date(timeIntervalSince1970: 1_797_000_000)

    @Test(arguments: [ColorScheme.light, .dark])
    func drawsThisMacWithTheBridge(colorScheme: ColorScheme) async throws {
        let folder = try Self.folder()
        let granted: [BridgePermission: PermissionState] = [
            .fullDiskAccess: .granted, .remindersFullAccess: .addOnly, .notesShortcut: .notAsked,
            .notesControl: .granted,
        ]
        let frames: [(String, (inout FakeCarrier.State) -> Void)] = [
            (
                "Y11-Bridge-On",
                {
                    $0.service = .on
                    $0.reading = reading(permissions: granted)
                    $0.answers = [
                        .appleReminders: .available(changesWait: true),
                        .appleNotes: .unavailable(.shortcut, message: "Add the shortcut."),
                    ]
                }
            ),
            (
                "Y11-Bridge-Port-In-Use",
                {
                    $0.service = .on
                    $0.reading = reading(.portInUse(port: 47219, byBridge: false))
                }
            ),
            ("Y11-Bridge-Off-Approved", { $0.service = .off }),
            ("Y11-Bridge-Login-Items", { $0.service = .turnedOffInLoginItems }),
            (
                "Y11-Bridge-Port-Not-Told",
                {
                    $0.service = .on
                    $0.reading = reading(permissions: granted)
                }
            ),
        ]
        for (frame, arrange) in frames {
            let carrier = FakeCarrier {
                $0.approvals = [.appleReminders: Self.approvedAt, .appleNotes: Self.approvedAt]
                arrange(&$0)
            }
            let bridge = AppleBridge(carrier: carrier, appName: "Marfa Browser")
            await bridge.read()
            let programs = thisMac(marfa: FakeLocalMarfa(), host: FakeHost())
            if frame == "Y11-Bridge-Port-Not-Told" {
                programs.connectorHost = .installed(try hostStatus(origin: "https://mira.marfa.so"))
                await bridge.tellPort(bridge.port, to: nil, onHost: nil)
            } else {
                programs.connectorHost = .installed(try hostStatus(release: "0.4.2"))
            }
            let page = ThisMacContent(
                programs: programs, context: context(FakeControl()), bridge: bridge, question: .constant(nil))
            try Self.draw(page, frame, folder, colorScheme, size: NSSize(width: 1_208, height: 1_400))
        }
    }

    @Test(arguments: [ColorScheme.light, .dark])
    func drawsEachStepOfTheWalkThrough(colorScheme: ColorScheme) async throws {
        let folder = try Self.folder()
        let frames: [(String, BridgePlugin, (inout FakeCarrier.State) -> Void)] = [
            ("W1-Turn-On", .appleReminders, { $0.service = .off }),
            (
                "W2-Full-Disk-Access", .appleReminders,
                {
                    $0.service = .on
                    $0.reading = reading(permissions: [.fullDiskAccess: .notAsked])
                }
            ),
            (
                "W3-Reminders", .appleReminders,
                {
                    $0.service = .on
                    $0.reading = reading(permissions: [.fullDiskAccess: .granted, .remindersFullAccess: .addOnly])
                }
            ),
            (
                "W4-Approve", .appleReminders,
                {
                    $0.service = .on
                    $0.reading = reading(permissions: [.fullDiskAccess: .granted, .remindersFullAccess: .granted])
                }
            ),
            (
                "W5-Ready", .appleReminders,
                {
                    $0.service = .on
                    $0.reading = reading(permissions: [.fullDiskAccess: .granted, .remindersFullAccess: .granted])
                    $0.approvals = [.appleReminders: Self.approvedAt]
                }
            ),
            (
                "W-Music-Sign-In", .appleMusic,
                {
                    $0.service = .on
                    $0.reading = reading(permissions: [.mediaLibrary: .granted])
                }
            ),
        ]
        for (frame, plugin, arrange) in frames {
            let carrier = FakeCarrier(arrange)
            let bridge = AppleBridge(carrier: carrier, appName: "Marfa Browser")
            await bridge.read()
            let request = ThisMacBridgeWalkThrough(
                plugin: plugin.rawValue, title: "Apple \(plugin.app.displayName)", readOnly: false, hasHost: true,
                needsApproval: frame != "W5-Ready", cannotApprove: nil, approve: {}, showThisMac: {}, close: {})
            try Self.drawSheet(bridge.walkThrough(request), frame, folder, colorScheme)
        }
    }

    /// Draws a sheet at each text size, at the size SwiftUI gives it with room to spare, as the system's sheet does.
    private static func drawSheet(_ view: some View, _ frame: String, _ folder: URL, _ colorScheme: ColorScheme)
        throws
    {
        let url = folder.appending(path: "\(frame)-\(colorScheme == .dark ? "dark" : "light").png")
        for textSize in OffscreenRender.textSizes {
            let content = view.interfaceTextSize(textSize).background(DesignColor.sheet)
            let size = NSHostingController(rootView: content.environment(\.locale, Locale(identifier: "en_GB")))
                .sizeThatFits(in: NSSize(width: 4_000, height: 4_000))
            try OffscreenRender.write(content, to: OffscreenRender.url(url, at: textSize), in: colorScheme, size: size)
        }
    }

    private static func folder() throws -> URL {
        let folder = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["THIS_MAC_RENDER_DIR"]))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private static func draw(
        _ view: some View, _ frame: String, _ folder: URL, _ colorScheme: ColorScheme, size: NSSize? = nil
    ) throws {
        let name = colorScheme == .dark ? "dark" : "light"
        try OffscreenRender.writeAtEachTextSize(
            to: folder.appending(path: "\(frame)-\(name).png"), in: colorScheme, size: size
        ) { view.interfaceTextSize($0).background(DesignColor.sheet) }
    }
}
