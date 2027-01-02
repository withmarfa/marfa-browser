import AppKit
import BrowserDesign
import Foundation
import MarfaInstall
import SwiftUI
import TestSupport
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
        let refused = InstallFailure(
            stage: .downloading, kind: .proofFailed,
            reason: "Marfa release 0.0.157 has no proof of who made it that can be checked, so nothing was installed.")
        let running = try serverStatus()
        let unclaimed = try serverStatus(claimed: false)
        let stopped = try serverStatus(running: false)
        let older = try serverStatus(release: "0.0.150")
        let work = foundMarfa(folder: "/Users/mira/Work/marfa", name: "work")
        let homebrews = foundMarfa(isFromHomebrew: true)
        let homebrewsOlder = foundMarfa(release: "0.0.150", isFromHomebrew: true)
        let brew = "brew upgrade marfa && /opt/homebrew/bin/marfa server upgrade --dir /Users/mira/marfa-server"
        let command = HomebrewAnswer(
            reason: "Homebrew installed this Marfa's programs, so nothing was changed. To upgrade it, run: \(brew)",
            command: brew)
        let unread = foundMarfa(release: nil)
        let away = foundMarfa(folder: "/Volumes/Work/marfa-server", release: nil)
        let programMissing = InstallFailure(stage: .status, kind: .programsMissing(unread), reason: "")
        let outdated = InstallFailure(
            stage: .downloading, kind: .proofOutdated,
            reason: "The proof of Marfa release 0.0.199 names a key that this version does not know.")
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
            (
                "S11-Set-Up-This-Mac",
                { flow, _ in
                    flow.programs.thisMacMarfa = .notInstalled
                    flow.show(.thisMac)
                }
            ),
            (
                "S11b-Not-In-Applications",
                { flow, calls in
                    calls.inApplications = false
                    flow.programs.thisMacMarfa = .notInstalled
                    flow.show(.thisMac)
                }
            ),
            ("S11e-Looking", { flow, _ in flow.show(.thisMac) }),
            ("S11f-Found", { flow, _ in show(.installed(work, running), in: flow) }),
            ("S11g-Found-No-Owner", { flow, _ in show(.installed(unclaimed), in: flow) }),
            ("S11h-Found-Stopped", { flow, _ in show(.installed(stopped), in: flow) }),
            ("S11i-Found-Older", { flow, _ in show(.installed(older), in: flow) }),
            ("S11j-Found-Homebrew", { flow, _ in show(.installed(homebrews, running), in: flow) }),
            (
                "S11k-Found-Homebrew-Older",
                { flow, _ in show(.installed(homebrewsOlder, older), in: flow, howToUpdate: command) }
            ),
            (
                "S11p-Found-Cant-Start",
                { flow, _ in
                    flow.programs.marfaProblem = .startNeedsUpdate
                    show(.installed(stopped), in: flow)
                }
            ),
            (
                "S11q-Found-Homebrew-Cant-Start",
                { flow, _ in
                    flow.programs.marfaProblem = .startNeedsUpdate
                    show(.installed(homebrews, stopped), in: flow, howToUpdate: command)
                }
            ),
            (
                "S11l-Found-Program-Missing",
                { flow, _ in show(.unreadable(programMissing, unread), in: flow) }
            ),
            ("S11m-Found-Folder-Missing", { flow, _ in show(.missing(away), in: flow) }),
            ("S11n-Found-Unreadable", { flow, _ in show(.unreadable(starting, work), in: flow) }),
            ("S11o-Data-Kept", { flow, _ in show(.removed(work.folder, served: true), in: flow) }),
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
                        warnings: [
                            "The proof of who made Marfa release 0.0.157 could not be fetched, so its install script "
                                + "runs checked only against the release's own checksum file."
                        ])
                    flow.show(.installing)
                }
            ),
            ("S13-Install-Failed", { flow, _ in flow.show(.notInstalled(starting)) }),
            ("S13b-Not-Installed", { flow, _ in flow.show(.notInstalled(download)) }),
            (
                "S13c-Not-Checked",
                { flow, _ in flow.show(.proofUnavailable(marfaProofUnavailable, release: "0.0.157")) }
            ),
            ("S13d-Check-Failed", { flow, _ in flow.show(.notInstalled(refused)) }),
            ("S13e-Too-New-To-Check", { flow, _ in flow.show(.notInstalled(outdated)) }),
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
            ("S15-Ready", { flow, _ in flow.show(.ready(.init(made))) }),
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
        debug.programs.thisMacMarfa = .notInstalled
        debug.show(.thisMac)
        try write(
            SetupStepView(flow: debug, browser: FakeBrowser().open),
            to: folder.appending(path: "S11d-Debug-Not-In-Applications-\(name).png"), in: colorScheme)
        // A Debug build with no test folder set: Install is dimmed, and the long reason shows under the slot.
        let unset = flow(installer: nil, appName: "Marfa Browser Debug")
        unset.programs.thisMacMarfa = .notInstalled
        unset.show(.thisMac)
        try write(
            SetupStepView(flow: unset, browser: FakeBrowser().open),
            to: folder.appending(path: "S11c-Not-This-Build-\(name).png"), in: colorScheme)
        // At the largest text size on a short screen, the words and the slot scroll and the buttons stay in the window.
        let flow = flow(calls: Calls())
        flow.programs.thisMacMarfa = .notInstalled
        flow.show(.thisMac)
        try write(
            SetupStepView(flow: flow, browser: FakeBrowser().open).interfaceTextSize(24)
                .environment(\.setupWindowRoom, 700),
            to: folder.appending(path: "S11-24pt-Short-Screen-\(name).png"), in: colorScheme)
    }

    private func show(_ marfa: MarfaState, in flow: SetupFlow, howToUpdate: HomebrewAnswer? = nil) {
        flow.programs.thisMacMarfa = marfa
        flow.show(.thisMac, howToUpdate: howToUpdate)
    }

    /// Draws the view at the three interface text sizes.
    ///
    /// They are 11, 13 and 24 points, the least, the base and the most, so a part that does not follow the size shows. A name ends in its size, such as `S5-Sign-In-light-24pt.png`, except at 13.
    private func write(_ view: some View, to url: URL, in colorScheme: ColorScheme) throws {
        for textSize in OffscreenRender.textSizes {
            let host = OffscreenHost(view.interfaceTextSize(textSize), in: colorScheme)
            // The window measures its words as it lays out, and takes the height they need.
            for _ in 0..<2 {
                RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
                host.refit()
            }
            try host.write(to: OffscreenRender.url(url, at: textSize))
        }
    }
}
