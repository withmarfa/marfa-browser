import AppKit
import BrowserDesign
import Foundation
import MarfaInstall
import SwiftUI
import Testing

@testable import Setup

/// Draws every step of the setup window to a picture, in light and dark, with no window on the screen, so each can be
/// set beside its frame on the canvas.
///
/// It runs only when `SETUP_RENDER_DIR` names a folder to write to:
///
///     SETUP_RENDER_DIR=/tmp/setup swift test --disable-keychain --filter SetupRenderTests
@Suite(.enabled(if: ProcessInfo.processInfo.environment["SETUP_RENDER_DIR"] != nil))
@MainActor struct SetupRenderTests {
    @Test(arguments: [ColorScheme.light, .dark])
    func drawsEveryStep(colorScheme: ColorScheme) throws {
        let folder = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["SETUP_RENDER_DIR"]))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let mira = try url("https://mira.marfa.so")
        let made = try report()
        let starting = InstallFailure(
            stage: .starting, kind: .refused, exitStatus: 1,
            reason: "the server did not answer on port 8613\nsee the log", code: "install")
        let download = InstallFailure(
            stage: .downloading, kind: .network, reason: "The install script could not be downloaded.")
        let frames: [(String, @MainActor (SetupFlow, Calls) -> Void)] = [
            ("S5-Sign-In", { flow, _ in flow.show(.signIn) }),
            ("S6-Sign-In-Typed", { flow, _ in flow.show(.signIn, address: "mira.marfa.so") }),
            ("S6b-Checking", { flow, _ in flow.show(.signIn, address: "mira.marfa.so", isChecking: true) }),
            (
                "S7-Claim-Already-Owned",
                { flow, _ in flow.show(.allow, visitedHost: "mira.marfa.so", foundOwner: true) }
            ),
            ("S7-Sign-In-Waiting", { flow, _ in flow.show(.allow, visitedHost: "mira.marfa.so") }),
            (
                "S7b-Opening-Page-Again",
                { flow, _ in flow.show(.allow, visitedHost: "mira.marfa.so", isReopening: true) }
            ),
            (
                "S8-Sign-In-Not-Found",
                { flow, _ in
                    flow.show(
                        .signIn, address: "mira.marfa.s",
                        refusal: .init(words: Words.refusalNoMarfa(flow.appName), needsChange: true))
                }
            ),
            (
                "S9-Sign-In-Refused",
                { flow, _ in
                    flow.show(
                        .signIn, address: "mira.marfa.so",
                        refusal: .init(words: Words.refusalNotAllowed(flow.appName), needsChange: false))
                }
            ),
            (
                "S9f-Still-Opening",
                { flow, _ in
                    flow.show(
                        .signIn, address: "mira.marfa.so",
                        refusal: .init(words: Words.refusalBusy.string, needsChange: false))
                }
            ),
            (
                "S9b-Cant-Reach",
                { flow, _ in
                    flow.show(
                        .signIn, address: "mira.marfa.so",
                        refusal: .init(words: Words.refusalCantReach.string, needsChange: false))
                }
            ),
            (
                "S9c-Other-Address",
                { flow, _ in
                    flow.show(
                        .signIn, address: "marfa.local",
                        refusal: .init(words: Words.refusalOtherAddress("mira.marfa.so"), needsChange: true))
                }
            ),
            (
                "S9d-Too-Old",
                { flow, _ in
                    flow.show(
                        .signIn, address: "mira.marfa.so",
                        refusal: .init(words: Words.refusalTooOld("0.0.129", oldest: "0.0.130"), needsChange: true))
                }
            ),
            (
                "S9e-Sign-In-Ended",
                { flow, _ in flow.show(.signIn, address: "mira.marfa.so", knownAddress: "mira.marfa.so") }
            ),
            ("S10-Set-Up", { flow, _ in flow.show(.setUp) }),
            ("S11-Set-Up-This-Mac", { flow, _ in flow.show(.thisMac) }),
            (
                "S11b-Not-In-Applications",
                { flow, calls in
                    calls.inApplications = false
                    flow.show(.thisMac)
                }
            ),
            (
                "S12-Installing",
                { flow, _ in
                    flow.programs.show(.installing(.starting))
                    flow.show(.installing)
                }
            ),
            (
                "S12b-Installing-Warning",
                { flow, _ in
                    flow.programs.show(
                        .installing(.installing),
                        warnings: ["Could not check who made this release: gh and cosign are not installed."])
                    flow.show(.installing)
                }
            ),
            ("S13-Install-Failed", { flow, _ in flow.show(.notInstalled(starting)) }),
            ("S13b-Not-Installed", { flow, _ in flow.show(.notInstalled(download)) }),
            (
                "S14-Claim-This-Mac",
                { flow, _ in
                    flow.show(
                        .chooseOwner, visitedHost: "localhost:8613",
                        request: .setupLink(address: made.address, link: made.address))
                }
            ),
            (
                "S14b-Claim-Elsewhere-Waiting",
                { flow, _ in
                    flow.show(.chooseOwner, visitedHost: "mira.marfa.so", request: .signIn(address: mira))
                }
            ),
            ("S15-Ready", { flow, _ in flow.show(.ready(made)) }),
            ("S16-Claim-Elsewhere", { flow, _ in flow.show(.claim, address: "mira.marfa.so") }),
            (
                "S17-Claim-No-Address",
                { flow, _ in
                    flow.show(
                        .claim, address: "mira.marfa.so",
                        refusal: .init(words: Words.refusalNoAddressYet.string, needsChange: true))
                }
            ),
        ]
        let name = colorScheme == .dark ? "dark" : "light"
        for (frame, arrange) in frames {
            let calls = Calls()
            let flow = flow(calls: calls)
            arrange(flow, calls)
            try write(
                SetupStepView(flow: flow, browser: FakeBrowser().open),
                to: folder.appending(path: "\(frame)-\(name).png"),
                in: colorScheme)
        }
        // A Debug build outside Applications, under its own name: Install is dimmed and the reason shows.
        let debugCalls = Calls()
        debugCalls.inApplications = false
        let debug = flow(calls: debugCalls, appName: "Marfa Browser Debug")
        debug.show(.thisMac)
        try write(
            SetupStepView(flow: debug, browser: FakeBrowser().open),
            to: folder.appending(path: "S11d-Debug-Not-In-Applications-\(name).png"), in: colorScheme)
        // A Debug build with no test folder set: Install is dimmed, and the long reason shows under the slot.
        let unset = flow(installer: nil, appName: "Marfa Browser Debug")
        unset.show(.thisMac)
        try write(
            SetupStepView(flow: unset, browser: FakeBrowser().open),
            to: folder.appending(path: "S11c-Not-This-Build-\(name).png"), in: colorScheme)
        // At the largest text size on a short screen, the words and the slot scroll and the buttons stay in the window.
        let flow = flow(calls: Calls())
        flow.show(.thisMac)
        try write(
            SetupStepView(flow: flow, browser: FakeBrowser().open).interfaceTextSize(24)
                .environment(\.setupWindowRoom, 700),
            to: folder.appending(path: "S11-24pt-Short-Screen-\(name).png"), in: colorScheme)
    }

    /// Draws the view at the three interface text sizes.
    ///
    /// They are 11, 13 and 24 points, the least, the base and the most, so a part that does not follow the size shows. A name ends in its size, such as `S5-Sign-In-light-24pt.png`, except at 13.
    private func write(_ view: some View, to url: URL, in colorScheme: ColorScheme) throws {
        for textSize in [11, 13, 24] as [CGFloat] {
            let host = NSHostingView(
                rootView: view.environment(\.colorScheme, colorScheme).environment(\.controlActiveState, .key)
                    .environment(\.locale, Locale(identifier: "en_GB")).interfaceTextSize(textSize))
            host.appearance = NSAppearance(named: colorScheme == .dark ? .darkAqua : .aqua)
            host.frame = NSRect(origin: .zero, size: host.fittingSize)
            // A window that is never ordered onto the screen, so that the system's own controls draw.
            let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: true)
            window.contentView = host
            host.layoutSubtreeIfNeeded()
            // The window measures its words as it lays out, and takes the height they need.
            for _ in 0..<2 {
                RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
                host.frame = NSRect(origin: .zero, size: host.fittingSize)
                host.layoutSubtreeIfNeeded()
            }
            let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            let name = url.deletingPathExtension().lastPathComponent + (textSize == 13 ? "" : "-\(Int(textSize))pt")
            try #require(bitmap.representation(using: .png, properties: [:])).write(
                to: url.deletingLastPathComponent().appending(path: name).appendingPathExtension("png"))
        }
    }
}
