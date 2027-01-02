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

    @Test func aHostRemovedInTerminalIsForgottenOnceItsMarfaSaysItHasNone() async throws {
        let host = FakeHost()
        host.set { $0.status = try? hostStatus() }
        let control = FakeControl()
        let programs = thisMac(host: host)
        await programs.readThisMac(open: control)
        host.set { $0.status = nil }

        control.set { $0.hasHost = .failure(ControlFailure(reason: "The Marfa isn’t answering.")) }
        await programs.readThisMac(open: control)
        #expect(programs.connectorHost == .stillListed(listed), "Nothing is known, so the record stays.")

        control.set { $0.hasHost = .success(false) }
        await programs.readThisMac(open: control)
        #expect(programs.connectorHost == .notInstalled)
        #expect(programs.hostRecords.isEmpty)
        #expect(control.state.withLock { $0.deleted }.isEmpty)
    }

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
        let newer = try serverStatus(release: "0.0.193")
        marfa.set { $0.status = .installed(newer) }
        let closes = Closes()

        let removed = await programs.removeMarfa(closingFirst: context(closes: closes).closeOpenMarfa)

        #expect(!removed)
        #expect(closes.count == 0)
        #expect(marfa.calls.isEmpty)
        #expect(programs.thisMacMarfa == .installed(newer))
        #expect(programs.changedSinceShown)
    }

    @Test func setupInstallsNothingOverAMarfaThatAppearedSinceItLooked() async throws {
        let marfa = FakeLocalMarfa()
        let programs = thisMac(marfa: marfa)
        await programs.readMarfa()
        marfa.set { $0.status = (try? serverStatus()).map { .installed($0) } ?? .notInstalled }

        let result = await programs.installMarfa()

        #expect(marfa.calls.isEmpty)
        guard case .failure(let stop) = result else {
            Issue.record("Setup installed over a Marfa.")
            return
        }
        #expect(stop.failure.kind == .marfaChanged)
        #expect(programs.thisMacMarfa == .installed(try serverStatus()))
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
        let newer = try serverStatus(release: "0.0.193")
        marfa.set { $0.status = .installed(newer) }
        await programs.readThisMac(open: nil)
        let closes = Closes()

        await ThisMacPage.act(on: asked, programs: programs, context: context(closes: closes), bridge: nil)

        #expect(marfa.calls.isEmpty)
        #expect(closes.count == 0)
        #expect(programs.changedSinceShown)
    }

    @Test(arguments: [
        ThisMacPage.Question.turnOffBridge(1), .removeBridge, .revokeBridge(.appleReminders),
    ])
    func theBridgeIsLeftAloneOnceAReadShowsAnotherBeneathTheQuestion(question: ThisMacPage.Question) async {
        let manager = FakeManager {
            $0.service = .on
            $0.build = "7"
            $0.approvals = [.appleReminders: Date(timeIntervalSince1970: 0)]
        }
        let bridge = AppleBridge(manager: manager, appName: "Marfa Browser")
        await bridge.read()
        let programs = thisMac()
        let asked = ThisMacPage.Asked(question, programs: programs, bridge: bridge)
        manager.set { $0.build = "8" }
        await bridge.read()

        await ThisMacPage.act(on: asked, programs: programs, context: context(), bridge: bridge)

        #expect(manager.calls.isEmpty)
        #expect(bridge.changedSinceShown)
    }

    @Test func updatingTheHostReadsTheBridgeItUpdatedAgain() async {
        let manager = FakeManager { $0.build = "7" }
        let bridge = AppleBridge(manager: manager, appName: "Marfa Browser")
        await bridge.read()
        manager.set { $0.build = "8" }

        await ThisMacPage.updateHost(programs: thisMac(), bridge: bridge)

        #expect(bridge.shown == .bridge(.off, build: "8"))
    }

    @Test func turningOnABridgeThatIsNoLongerAsShownChangesNothing() async {
        let manager = FakeManager()
        let bridge = AppleBridge(manager: manager, appName: "Marfa Browser")
        await bridge.read()
        manager.set { $0.service = .anotherProgram }

        await bridge.turnOn()

        #expect(manager.calls.isEmpty)
        #expect(bridge.state == .anotherProgram)
        #expect(bridge.changedSinceShown)
        #expect(bridge.problem == Words.thisMacChanged.string)
        #expect(bridge.rowProblem == nil, "This Mac says it in an alert.")
    }

    @Test func removingABridgeThatWasReplacedSinceItWasShownChangesNothing() async {
        let manager = FakeManager {
            $0.service = .on
            $0.build = "7"
        }
        let bridge = AppleBridge(manager: manager, appName: "Marfa Browser")
        await bridge.read()
        manager.set { $0.build = "8" }

        await bridge.remove()
        #expect(manager.calls.isEmpty)
        #expect(bridge.changedSinceShown)

        await bridge.remove()
        #expect(manager.calls == ["uninstall"], "The newer build is shown now.")
        #expect(!bridge.changedSinceShown)
    }

    @Test func thePageReadsAgainWhenTheAppBecomesActive() async throws {
        let host = FakeHost()
        let manager = FakeManager()
        let programs = thisMac(host: host)
        let bridge = AppleBridge(manager: manager, appName: "Marfa Browser")
        let window = KeyWindow(
            contentRect: NSRect(x: 0, y: 0, width: 600, height: 800), styleMask: [.titled], backing: .buffered,
            defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(
            rootView: ThisMacPage(programs: programs, context: context(), bridge: bridge))
        defer { window.contentView = nil }
        try await settle(window) { programs.connectorHost == .notInstalled && bridge.state == .off }
        host.set { $0.status = try? hostStatus() }
        manager.set { $0.service = .anotherProgram }

        NotificationCenter.default.post(name: NSApplication.didBecomeActiveNotification, object: nil)

        let installed = try hostStatus()
        try await settle(window) {
            programs.connectorHost == .installed(installed) && bridge.state == .anotherProgram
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
