import AppKit
import AppleBridgeControl
import BrowserCore
import Foundation
import MarfaInstall
import SwiftUI
import Synchronization
import TestSupport
import Testing

@testable import Setup

/// A connector host set up, changed or taken off in Terminal since This Mac read it.
private enum HostChange: CaseIterable {
    case anotherHost, anotherMarfa, anotherFolder, anotherRelease, unlinked, removed

    func status() throws -> ConnectorHostStatus? {
        switch self {
        case .anotherHost: try hostStatus(id: "host-2")
        case .anotherMarfa: try hostStatus(origin: "https://work.marfa.so")
        case .anotherFolder: try hostStatus(files: "/Users/mira/Connector Host")
        case .anotherRelease: try hostStatus(release: "0.4.3")
        case .unlinked: try hostStatus(linked: false)
        case .removed: nil
        }
    }
}

/// People set these programs up in Terminal too, so This Mac reads each again before it installs or removes it, and
/// whenever the app becomes active.
@MainActor @Suite(.timeLimit(.minutes(1))) struct ThisMacReadsAgainTests {
    @Test func installingOverAHostThatAppearedSinceThePageReadChangesNothing() async throws {
        let host = FakeHost()
        let control = FakeControl()
        let programs = thisMac(host: host)
        await programs.readThisMac(open: control)
        host.set { $0.status = try? hostStatus() }

        await programs.installHost(on: control, named: "Mira’s Mac")

        #expect(host.calls.isEmpty)
        #expect(control.state.withLock { $0.created }.isEmpty)
        #expect(programs.connectorHost == .installed(try hostStatus()))
        #expect(programs.changedSinceShown)
    }

    @Test(arguments: HostChange.allCases)
    fileprivate func removingAHostThatIsNoLongerTheOneShownChangesNothing(change: HostChange) async throws {
        let host = FakeHost()
        host.set { $0.status = try? hostStatus() }
        let control = FakeControl()
        let programs = thisMac(host: host)
        await programs.readThisMac(open: control)
        let now = try change.status()
        host.set { $0.status = now }

        await programs.removeHost(on: control)

        #expect(!host.calls.contains("remove"))
        #expect(control.state.withLock { $0.deleted }.isEmpty)
        #expect(programs.connectorHost == now.map { .installed($0) } ?? .stillListed(listed))
        #expect(programs.changedSinceShown)
    }

    private var listed: StillListed { StillListed(id: "host-1", origin: "http://localhost:8613") }

    @Test func aHostThatOnlyStoppedIsStillTheOneShown() async throws {
        let host = FakeHost()
        host.set { $0.status = try? hostStatus() }
        let control = FakeControl()
        let programs = thisMac(host: host)
        await programs.readThisMac(open: control)
        host.set { $0.status = try? hostStatus(running: false, dailyUpdates: false) }

        await programs.removeHost(on: control)

        #expect(host.calls.contains("remove"))
        #expect(control.state.withLock { $0.forgotten } == ["host-1"])
        #expect(!programs.changedSinceShown)
    }

    @Test func aPluginsPageRunsNothingOnAHostThatAppearedSinceItWasRead() async throws {
        let host = FakeHost()
        let control = FakeControl()
        let programs = thisMac(host: host)
        let mac = ThisMacHost(
            programs: programs, control: { control }, hostName: "Mira’s Mac", appName: "Marfa Browser")
        await mac.read()
        host.set { $0.status = try? hostStatus() }

        #expect(await mac.link(confirmingWith: nil) == nil)

        #expect(control.state.withLock { $0.created }.isEmpty)
        #expect(mac.need(of: ThisMacPlugin(host: nil))?.words == Words.thisMacChanged.string)
        #expect(await mac.link(confirmingWith: nil) == "host-1", "Asked again, with the host now shown.")
    }

    @Test func aFailedInstallStaysShownUntilAReadFindsSomethingElse() async throws {
        let host = FakeHost()
        host.set { $0.installFailure = InstallFailure(stage: .installing, kind: .refused, reason: "offline") }
        let control = FakeControl()
        let programs = thisMac(host: host)
        await programs.readThisMac(open: control)
        await programs.installHost(on: control, named: "Mira’s Mac")
        let failed = programs.connectorHost

        await programs.readThisMac(open: control)
        #expect(programs.connectorHost == failed, "Coming back from the log leaves Show Log and Try Again.")

        host.set { $0.status = try? hostStatus(id: "host-2") }
        await programs.readThisMac(open: control)
        #expect(programs.connectorHost == .installed(try hostStatus(id: "host-2")))
    }

    @Test func removingAMarfaThatIsNoLongerTheOneShownClosesAndRemovesNothing() async throws {
        let marfa = FakeLocalMarfa(status: .installed(try serverStatus()))
        let programs = thisMac(marfa: marfa)
        await programs.readThisMac(open: nil)
        let newer = try serverStatus(release: "0.0.140")
        marfa.set { $0.status = .installed(newer) }
        let closes = Closes()

        let removed = await programs.removeMarfa(closingFirst: context(closes: closes).closeOpenMarfa)

        #expect(!removed)
        #expect(closes.count == 0)
        #expect(marfa.calls.isEmpty)
        #expect(programs.thisMacMarfa == .installed(newer))
        #expect(programs.changedSinceShown)
    }

    @Test func setupInstallsNothingOverAMarfaItDidNotLeave() async throws {
        let marfa = FakeLocalMarfa(status: .installed(try serverStatus()))

        let result = await thisMac(marfa: marfa).installMarfa()

        #expect(marfa.calls.isEmpty)
        #expect(throws: LocalPrograms.StoppedInstall.self) { try result.get() }
        if case .failure(let stop) = result { #expect(stop.failure.reason == "This Mac already has a Marfa.") }
    }

    /// Its own, such as for a new setup link after a quit, installs again until something else changes it.
    @Test func setupInstallsAgainOverTheMarfaItLeftAfterAQuit() async throws {
        let records = try ScratchDefaults.make("ThisMacReadsAgainTests")
        let marfa = FakeLocalMarfa()
        let installed = try serverStatus()
        marfa.set { $0.installs = .installed(installed) }
        _ = await thisMac(marfa: marfa, records: records).installMarfa()

        _ = await thisMac(marfa: marfa, records: records).installMarfa()
        #expect(marfa.calls == ["install", "install"])

        let upgraded = try serverStatus(release: "0.0.140")
        marfa.set { $0.status = .installed(upgraded) }
        _ = await thisMac(marfa: marfa, records: records).installMarfa()
        #expect(marfa.calls == ["install", "install"])
    }

    /// Start fails before the server first serves, so no release is recorded; the server comes up afterwards.
    @Test func setupInstallsAgainOverItsOwnInstallThatNeverServed() async throws {
        let marfa = FakeLocalMarfa()
        let unserved = try serverStatus(running: false, release: nil)
        let refused = InstallFailure(stage: .starting, kind: .refused, reason: "the port is taken")
        marfa.set {
            $0.installs = .installed(unserved)
            $0.installFailure = refused
        }
        let programs = thisMac(marfa: marfa)
        _ = await programs.installMarfa()
        let served = try serverStatus()
        marfa.set {
            $0.status = .installed(served)
            $0.installs = nil
            $0.installFailure = nil
        }

        let again = await programs.installMarfa()

        #expect(marfa.calls == ["install", "install"])
        #expect(throws: Never.self) { try again.get() }
    }

    /// A read under way when a question opens can end beneath it, so the answer is held against what was asked about.
    @Test func removingTheHostDoesNothingOnceAReadShowsAnotherBeneathTheQuestion() async throws {
        let host = FakeHost()
        host.set { $0.status = try? hostStatus() }
        let control = FakeControl()
        let programs = thisMac(host: host)
        await programs.readThisMac(open: control)
        let asked = ThisMacPage.Asked(.removeHost, programs: programs, bridge: nil)
        let another = try hostStatus(id: "host-2")
        host.set { $0.status = another }
        await programs.readThisMac(open: control)

        await ThisMacPage.act(on: asked, programs: programs, context: context(control), bridge: nil)

        #expect(!host.calls.contains("remove"))
        #expect(control.state.withLock { $0.deleted }.isEmpty)
        #expect(programs.connectorHost == .installed(another))
        #expect(programs.changedSinceShown)
    }

    @Test(arguments: [ThisMacPage.Question.stopMarfa, .removeMarfa])
    func marfaIsLeftAloneOnceAReadShowsAnotherBeneathTheQuestion(question: ThisMacPage.Question) async throws {
        let marfa = FakeLocalMarfa(status: .installed(try serverStatus()))
        let programs = thisMac(marfa: marfa)
        await programs.readThisMac(open: nil)
        let asked = ThisMacPage.Asked(question, programs: programs, bridge: nil)
        let newer = try serverStatus(release: "0.0.140")
        marfa.set { $0.status = .installed(newer) }
        await programs.readThisMac(open: nil)
        let closes = Closes()

        await ThisMacPage.act(on: asked, programs: programs, context: context(closes: closes), bridge: nil)

        #expect(marfa.calls.isEmpty)
        #expect(closes.count == 0)
        #expect(programs.changedSinceShown)
    }

    @Test(arguments: [
        ThisMacPage.Question.turnOffBridge(1), .removeBridge, .replaceBridge, .revokeBridge(.appleReminders),
    ])
    func theBridgeIsLeftAloneOnceAReadShowsAnotherBeneathTheQuestion(question: ThisMacPage.Question) async {
        let carrier = FakeCarrier {
            $0.service = .on
            $0.build = "7"
            $0.approvals = [.appleReminders: Date(timeIntervalSince1970: 0)]
        }
        let bridge = AppleBridge(carrier: carrier, appName: "Marfa Browser")
        await bridge.read()
        let programs = thisMac()
        let asked = ThisMacPage.Asked(question, programs: programs, bridge: bridge)
        carrier.set { $0.build = "8" }
        await bridge.read()

        await ThisMacPage.act(on: asked, programs: programs, context: context(), bridge: bridge)

        #expect(carrier.calls.isEmpty)
        #expect(bridge.changedSinceShown)
    }

    @Test func turningOnABridgeThatIsNoLongerAsShownChangesNothing() async {
        let carrier = FakeCarrier()
        let bridge = AppleBridge(carrier: carrier, appName: "Marfa Browser")
        await bridge.read()
        carrier.set { $0.service = .carriedByAnother }

        await bridge.turnOn()

        #expect(carrier.calls.isEmpty)
        #expect(bridge.state == .carriedByAnother)
        #expect(bridge.changedSinceShown)
    }

    @Test func removingABridgeThatWasReplacedSinceItWasShownChangesNothing() async {
        let carrier = FakeCarrier {
            $0.service = .on
            $0.build = "7"
        }
        let bridge = AppleBridge(carrier: carrier, appName: "Marfa Browser")
        await bridge.read()
        carrier.set { $0.build = "8" }

        await bridge.remove()
        #expect(carrier.calls.isEmpty)
        #expect(bridge.changedSinceShown)

        await bridge.remove()
        #expect(carrier.calls == ["uninstall"], "The newer build is shown now.")
        #expect(!bridge.changedSinceShown)
    }

    @Test func thePageReadsAgainWhenTheAppBecomesActive() async throws {
        let host = FakeHost()
        let carrier = FakeCarrier()
        let programs = thisMac(host: host)
        let bridge = AppleBridge(carrier: carrier, appName: "Marfa Browser")
        let window = KeyWindow(
            contentRect: NSRect(x: 0, y: 0, width: 600, height: 800), styleMask: [.titled], backing: .buffered,
            defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(
            rootView: ThisMacPage(programs: programs, context: context(), bridge: bridge))
        defer { window.contentView = nil }
        try await settle(window) { programs.connectorHost == .notInstalled && bridge.state == .off }
        host.set { $0.status = try? hostStatus() }
        carrier.set { $0.service = .carriedByAnother }

        NotificationCenter.default.post(name: NSApplication.didBecomeActiveNotification, object: nil)

        let installed = try hostStatus()
        try await settle(window) {
            programs.connectorHost == .installed(installed) && bridge.state == .carriedByAnother
        }
    }

    @Test func aReadAskedForWhileOneRunsStartsNoSecondOne() async throws {
        let marfa = FakeLocalMarfa(status: .installed(try serverStatus()))
        let host = FakeHost()
        let control = FakeControl()
        let held = Gate()
        control.set { $0.held = held }
        let programs = thisMac(marfa: marfa, host: host)
        let first = Task { await programs.readThisMac(open: control) }
        try await reach { held.arrivals == 1 }

        let second = Task { await programs.readThisMac(open: control) }
        await afterPendingTasks()
        held.open()
        await first.value
        await second.value

        #expect(held.arrivals == 1)
        #expect(host.state.withLock { $0.statusReads } == 1)
    }
}
