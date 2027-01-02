import AppKit
import BrowserDesign
import Foundation
import MarfaInstall
import SwiftUI
import TestSupport
import Testing

@testable import Setup

/// Draws This Mac in every state frames Y10 and Y10b draw, and the states they leave out, in light and dark, with no
/// window on the screen, so each can be set beside its frame on the canvas.
///
/// It runs only when `THIS_MAC_RENDER_DIR` names a folder to write to:
///
///     THIS_MAC_RENDER_DIR=/tmp/this-mac swift test --disable-keychain --filter ThisMacRenderTests
@Suite(.enabled(if: ProcessInfo.processInfo.environment["THIS_MAC_RENDER_DIR"] != nil))
@MainActor struct ThisMacRenderTests {
    @Test(arguments: [ColorScheme.light, .dark])
    func drawsEveryState(colorScheme: ColorScheme) throws {
        let folder = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["THIS_MAC_RENDER_DIR"]))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let running = try serverStatus(release: "0.0.133")
        let linked = try hostStatus(release: "0.4.2")
        let older = try hostStatus(release: "0.4.1")
        let elsewhere = try hostStatus(origin: "https://work.marfa.so")
        let stopped = try serverStatus(running: false, autostart: "off", release: "0.0.133")
        let notAnswering = try serverStatus(answering: false, release: "0.0.133")
        let upToDate = HostUpdateCheck(update: try hostUpdate(release: "0.4.2", newest: "0.4.2"), checkedAt: checkTime)
        let ready = HostUpdateCheck(update: try hostUpdate(release: "0.4.1", newest: "0.4.2"), checkedAt: checkTime)
        let available = ServerUpdate(release: "0.0.133", newest: "0.0.139", isAvailable: true, updatesItself: true)
        let unfinished = StillListed(id: "host-1", origin: "http://localhost:8613")
        let frames: [(String, @MainActor (LocalPrograms) -> Void)] = [
            (
                "Y10-This-Mac",
                {
                    $0.thisMacMarfa = .installed(running)
                    $0.connectorHost = .installed(older)
                    $0.hostCheck = ready
                }
            ),
            ("Y10b-1-Not-Installed", { $0.connectorHost = .notInstalled }),
            ("Y10b-2-Installing", { $0.connectorHost = .installing }),
            ("Y10b-3-Could-Not-Install", { $0.connectorHost = .failed(HostFailure(log: "the link has expired")) }),
            (
                "Y10b-4-Installed",
                {
                    $0.connectorHost = .installed(linked)
                    $0.hostCheck = upToDate
                }
            ),
            (
                "Y10b-5-Update-Ready",
                {
                    $0.connectorHost = .installed(older)
                    $0.hostCheck = ready
                }
            ),
            ("Y10b-6-Updating", { $0.connectorHost = .updating(older, to: "0.4.2") }),
            ("Y10b-7-Not-Checked", { $0.connectorHost = .proofUnavailable }),
            ("Y10b-8-Check-Failed", { $0.connectorHost = .proofFailed(HostFailure(log: hostProofFailed.reason)) }),
            ("Y10b-9-Not-Confirmed", { $0.connectorHost = .unconfirmed(.declined) }),
            (
                "Y10b-3b-Could-Not-Install-Still-Listed",
                {
                    $0.unfinishedHost = UnfinishedHost(
                        listed: unfinished, failure: HostFailure(log: "the link has expired"))
                    $0.connectorHost = .stillListed(unfinished)
                    $0.hostProblem = .notForgotten("The Marfa isn’t answering.")
                }
            ),
            (
                "Y10c-Host-Linked-Elsewhere",
                { $0.connectorHost = .installed(elsewhere) }
            ),
            (
                "Y10c-Host-Still-Listed",
                {
                    $0.connectorHost = .stillListed(StillListed(id: "host-1", origin: "http://localhost:8613"))
                }
            ),
            (
                "Y10c-Host-Still-Listed-Elsewhere",
                { $0.connectorHost = .stillListed(StillListed(id: "host-1", origin: "https://work.marfa.so")) }
            ),
            (
                "Y10c-Host-May-Be-Listed",
                { $0.connectorHost = .mayBeListed(StillListed(id: "host-1", origin: "http://localhost:8613")) }
            ),
            ("Y10c-Host-Not-This-Build", { _ in }),
            (
                "Y10d-Marfa-Stopped",
                {
                    $0.thisMacMarfa = .installed(stopped)
                    $0.connectorHost = .notInstalled
                }
            ),
            (
                "Y10d-Marfa-Not-Answering",
                {
                    $0.thisMacMarfa = .installed(notAnswering)
                    $0.connectorHost = .notInstalled
                }
            ),
            (
                "Y10d-Marfa-Update-Ready",
                {
                    $0.thisMacMarfa = .installed(running)
                    $0.serverUpdate = available
                    $0.connectorHost = .notInstalled
                }
            ),
            (
                "Y10d-Marfa-Updating",
                {
                    $0.thisMacMarfa = .working(foundMarfa(release: "0.0.133"), running, .updating(to: "0.0.139"))
                    $0.connectorHost = .notInstalled
                }
            ),
            (
                "Y10d-Marfa-Rolled-Back",
                {
                    $0.thisMacMarfa = .installed(running)
                    $0.marfaProblem = .rolledBack(release: "0.0.139", back: "0.0.133", reason: nil)
                    $0.connectorHost = .notInstalled
                }
            ),
            (
                "Y10d-Marfa-Removing",
                {
                    $0.thisMacMarfa = .working(foundMarfa(release: "0.0.133"), running, .removing)
                    $0.connectorHost = .notInstalled
                }
            ),
            (
                "Y10e-Marfa-Homebrew",
                {
                    $0.thisMacMarfa = .installed(foundMarfa(release: "0.0.133", isFromHomebrew: true), running)
                    $0.connectorHost = .notInstalled
                }
            ),
            (
                "Y10e-Marfa-Folder-Missing",
                {
                    $0.thisMacMarfa = .missing(foundMarfa(folder: "/Volumes/Work/marfa-server"))
                    $0.connectorHost = .notInstalled
                }
            ),
            (
                "Y10e-Marfa-Data-Kept",
                {
                    $0.thisMacMarfa = .removed(
                        foundMarfa(folder: "/Users/mira/Work/marfa").folder, served: true)
                    $0.connectorHost = .notInstalled
                }
            ),
            ("Y10d-No-Marfa", { $0.connectorHost = .notInstalled }),
        ]
        let name = colorScheme == .dark ? "dark" : "light"
        for (frame, arrange) in frames {
            let host: FakeHost? = frame == "Y10c-Host-Not-This-Build" ? nil : FakeHost()
            let programs = thisMac(marfa: FakeLocalMarfa(), host: host)
            programs.connectorHost = host == nil ? .notInstalled : .unknown
            arrange(programs)
            let control = FakeControl(
                frame.hasPrefix("Y10d-Marfa-Update") || frame == "Y10c-Host-Still-Listed"
                    ? "http://localhost:8613" : "https://mira.marfa.so")
            let page = ThisMacContent(
                programs: programs,
                context: context(frame.hasPrefix("Y10b") || frame == "Y10-This-Mac" ? FakeControl() : control),
                bridge: nil, question: .constant(nil))
            try write(page, to: folder.appending(path: "\(frame)-\(name).png"), in: colorScheme)
        }
    }

    private func write(_ view: some View, to url: URL, in colorScheme: ColorScheme) throws {
        try OffscreenRender.write(
            view.frame(width: PartSize.thisMacRender.width, height: PartSize.thisMacRender.height)
                .background(DesignColor.sheet),
            to: url, in: colorScheme)
    }
}

extension PartSize {
    /// The sheet the renders draw the page on: the canvas's sheet, less its sidebar.
    fileprivate static let thisMacRender = CGSize(width: 1_208, height: 660)
}
