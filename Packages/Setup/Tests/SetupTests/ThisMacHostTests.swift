import BrowserCore
import Foundation
import MarfaInstall
import Synchronization
import TestSupport
import Testing

@testable import Setup

private let installFailed = ThisMacHostState.failed(ThisMacHostFailure(hasLog: true, canTryAgain: true))

/// The connector host as a plugin's page asks for it: its state for the open Marfa, what a plugin needs of it, and
/// Run on This Mac's link.
@MainActor @Suite(.timeLimit(.minutes(1))) struct ThisMacHostTests {
    private func helper(_ programs: LocalPrograms, _ control: FakeControl) -> ThisMacHost {
        ThisMacHost(programs: programs, control: { control }, hostName: "Mira’s Mac", appName: "Marfa Browser")
    }

    @Test func aHostLinkedToTheOpenMarfaIsAnsweredWithoutAnInstall() async throws {
        let host = FakeHost()
        host.set { $0.status = try? hostStatus() }
        let control = FakeControl()
        let mac = helper(thisMac(host: host), control)
        #expect(mac.state == .unknown)

        #expect(await mac.link(confirmingWith: nil) == "host-1")

        #expect(mac.state == .linked("host-1"))
        #expect(!host.calls.contains("install"))
        #expect(control.state.withLock { $0.created }.isEmpty)
    }

    @Test func withNoHostItInstallsOneNamedForThisMacAndAnswersItsID() async throws {
        let host = FakeHost()
        host.set { $0.installs = try? hostStatus() }
        let control = FakeControl()
        let mac = helper(thisMac(host: host), control)
        await mac.read()
        #expect(mac.state == .canInstall)

        #expect(await mac.link(confirmingWith: nil) == "host-1")

        #expect(control.state.withLock { $0.created } == ["Mira’s Mac"])
        #expect(host.calls == ["install"])
    }

    @Test func anInstallUnderWayIsWaitedForAndNeverStartedTwice() async throws {
        let host = FakeHost()
        let gate = Gate()
        host.set {
            $0.gate = gate
            $0.installs = try? hostStatus()
        }
        let control = FakeControl()
        let programs = thisMac(host: host)
        let mac = helper(programs, control)
        await mac.read()
        let fromThisMac = Task { await programs.installHost(on: control, named: "Mira’s Mac") }
        try await reach { gate.arrivals == 1 }
        #expect(mac.state == .installing)

        let fromThePage = Task { await mac.link(confirmingWith: nil) }
        await afterPendingTasks()
        gate.open()

        #expect(await fromThePage.value == "host-1")
        await fromThisMac.value
        #expect(control.state.withLock { $0.created } == ["Mira’s Mac"])
        #expect(host.calls == ["install"])
    }

    @Test func aFailedInstallAnswersNothingAndIsANeedOnlyOfAPluginNoHostRuns() async throws {
        let host = FakeHost()
        host.set { $0.installFailure = InstallFailure(stage: .installing, kind: .refused, reason: "offline") }
        let mac = helper(thisMac(host: host), FakeControl())
        await mac.read()

        #expect(await mac.link(confirmingWith: nil) == nil)

        #expect(mac.state == installFailed)
        #expect(
            mac.need(of: ThisMacPlugin(host: nil))
                == ThisMacNeed(.whereItRuns, words: "The connector host couldn’t be installed. The log says why."))
        #expect(mac.need(of: ThisMacPlugin(host: "host-2")) == nil)
    }

    @Test func aFailedInstallWhoseHostTheMarfaStillListsIsStillAFailureThatTryAgainSaysIsStillListed() async throws {
        let host = FakeHost()
        host.set { $0.installFailure = InstallFailure(stage: .installing, kind: .refused, reason: "offline") }
        let control = FakeControl()
        let notAnswering = ControlFailure(reason: "The Marfa isn’t answering.")
        control.set { $0.deleteFailures = [notAnswering, notAnswering] }
        let mac = helper(thisMac(host: host), control)
        await mac.read()

        #expect(await mac.link(confirmingWith: nil) == nil)

        #expect(mac.state == installFailed)
        #expect(
            mac.need(of: ThisMacPlugin(host: nil))
                == ThisMacNeed(.whereItRuns, words: "The connector host couldn’t be installed. The log says why."))

        #expect(await mac.link(confirmingWith: nil) == nil)

        #expect(mac.state == installFailed)
        #expect(
            mac.need(of: ThisMacPlugin(host: nil))
                == ThisMacNeed(
                    .whereItRuns,
                    words: "The connector host wasn’t installed, because your Marfa still lists the one from the last "
                        + "install. The Marfa isn’t answering."))
        #expect(control.state.withLock { $0.created.count } == 1)
    }

    @Test func aHostWhoseProofCannotBeDownloadedIsAFailureToTryAgainWithNoLog() async throws {
        let host = FakeHost()
        host.set { $0.releaseFailure = hostProofUnavailable }
        let control = FakeControl()
        let mac = helper(thisMac(host: host), control)
        await mac.read()

        #expect(await mac.link(confirmingWith: nil) == nil)

        #expect(mac.state == .failed(ThisMacHostFailure(hasLog: false, canTryAgain: true)))
        #expect(
            mac.need(of: ThisMacPlugin(host: nil))
                == ThisMacNeed(
                    .whereItRuns,
                    words: "The connector host wasn’t installed, because the proof of who made it couldn’t be "
                        + "downloaded. Trying again usually works."))
        host.set {
            $0.releaseFailure = nil
            $0.installs = try? hostStatus()
        }
        #expect(await mac.link(confirmingWith: nil) == "host-1")
        #expect(control.state.withLock { $0.created.count } == 1)
    }

    @Test func aHostWhoseProofFailsIsAFailureThatIsNeverTriedAgain() async throws {
        let host = FakeHost()
        host.set { $0.releaseFailure = hostProofFailed }
        let control = FakeControl()
        let mac = helper(thisMac(host: host), control)
        await mac.read()

        #expect(await mac.link(confirmingWith: nil) == nil)

        #expect(mac.state == .failed(ThisMacHostFailure(hasLog: true, canTryAgain: false)))
        #expect(
            mac.need(of: ThisMacPlugin(host: nil))
                == ThisMacNeed(
                    .whereItRuns,
                    words: "The connector host wasn’t installed, because the check of who made this release failed. "
                        + "If there’s an update to Marfa Browser, installing it and then trying again may help."))
        host.set { $0.releaseFailure = nil }
        #expect(await mac.link(confirmingWith: nil) == nil)
        #expect(control.state.withLock { $0.created }.isEmpty)
    }

    @Test func aStoppedHostIsANeedOnlyOfThePluginsItRuns() async throws {
        let host = FakeHost()
        host.set { $0.status = try? hostStatus(running: false) }
        let mac = helper(thisMac(host: host), FakeControl())
        await mac.read()

        #expect(
            mac.need(of: ThisMacPlugin(host: "host-1"))
                == ThisMacNeed(.onThisMac, words: "The connector host on this Mac isn’t running."))
        #expect(mac.need(of: ThisMacPlugin(host: "host-2")) == nil)
        #expect(mac.need(of: ThisMacPlugin(host: nil)) == nil)
    }

    /// The host's install script returns once launchd has its service, a moment before the host first runs.
    @Test func aHostInstalledWhileItsServiceStartsIsReadAgainUntilItRuns() async throws {
        let host = FakeHost()
        host.set {
            $0.installs = try? hostStatus()
            $0.startingReads = 3
        }
        let programs = thisMac(host: host)
        let mac = helper(programs, FakeControl())
        await mac.read()
        let plugin = ThisMacPlugin(host: "host-1")

        #expect(await mac.link(confirmingWith: nil) == "host-1")

        #expect(mac.need(of: plugin) == nil)
        try await reach { !programs.isStartingHost }
        #expect(programs.connectorHost == .installed(try hostStatus()))
        #expect(mac.need(of: plugin) == nil)
        // The read before Run on This Mac, the one before the install, the install's own, then one each time the
        // service had not started.
        #expect(host.state.withLock { $0.statusReads } == 6)
    }

    @Test func aHostWhoseServiceNeverStartsIsANeedOnceThisMacStopsWaiting() async throws {
        let host = FakeHost()
        host.set {
            $0.installs = try? hostStatus()
            $0.startingReads = .max
        }
        let programs = thisMac(host: host, hostStartLimit: .milliseconds(100))
        let mac = helper(programs, FakeControl())
        await mac.read()
        let plugin = ThisMacPlugin(host: "host-1")

        #expect(await mac.link(confirmingWith: nil) == "host-1")

        await until { mac.need(of: plugin) != nil }
        #expect(mac.need(of: plugin) == ThisMacNeed(.onThisMac, words: "The connector host on this Mac isn’t running."))
        #expect(!programs.isStartingHost)
        // One read at most each poll interval, 1 ms here.
        #expect(host.state.withLock { $0.statusReads } <= 102)
    }

    @Test func aHostWhoseStateCannotBeReadWhileItStartsStopsTheWait() async throws {
        let host = FakeHost()
        host.set {
            $0.installs = try? hostStatus()
            $0.startingReads = .max
        }
        let programs = thisMac(host: host)
        let mac = helper(programs, FakeControl())
        await mac.read()

        #expect(await mac.link(confirmingWith: nil) == "host-1")
        host.set { $0.statusFailure = InstallFailure(stage: .status, kind: .refused, reason: "bad status file") }

        try await reach { !programs.isStartingHost }
        guard case .unreadable = programs.connectorHost else {
            Issue.record("A host that can't be read should say so, not \(programs.connectorHost).")
            return
        }
        #expect(mac.state == .unknown)
    }

    @Test func aHostLinkedToAnotherMarfaSaysWhereAndInstallsNothing() async throws {
        let host = FakeHost()
        host.set { $0.status = try? hostStatus(origin: "https://mira.marfa.so") }
        let control = FakeControl()
        let mac = helper(thisMac(host: host), control)

        #expect(await mac.link(confirmingWith: nil) == nil)

        #expect(mac.state == .linkedToAnother("mira.marfa.so"))
        #expect(control.state.withLock { $0.created }.isEmpty)
        #expect(!host.calls.contains("install"))
    }

    @Test func aHostThatNeedsThePersonOrABuildWithNoHostSaysWhy() async throws {
        let unlinked = FakeHost()
        unlinked.set { $0.status = try? hostStatus(linked: false, origin: nil) }
        let needsYou = helper(thisMac(host: unlinked), FakeControl())
        await needsYou.read()
        #expect(needsYou.state == .unavailable("The connector host on this Mac needs you. See This Mac."))

        let noHost = helper(thisMac(host: nil), FakeControl())
        await noHost.read()
        #expect(
            noHost.state
                == .unavailable("Not installed. This build installs it only into a test folder, and none is set."))
        #expect(await noHost.link(confirmingWith: nil) == nil)
    }

    @Test func aHostThisMarfaStillListsIsInstalledAgain() {
        let address = URL(string: "http://localhost:8613")!
        let here = StillListed(id: "host-0", origin: "http://localhost:8613")
        let elsewhere = StillListed(id: "host-0", origin: "https://mira.marfa.so")
        #expect(ThisMacHost.state(of: .stillListed(here), canInstall: true, open: address) == .canInstall)
        #expect(
            ThisMacHost.state(of: .stillListed(elsewhere), canInstall: true, open: address)
                == .unavailable("The connector host on this Mac needs you. See This Mac."))
    }

    /// The Apple bridge serves the Marfa this Mac's host is linked to, so a host being removed still says which Marfa
    /// that is, and one that can't be read is not known yet.
    @Test func aHostBeingRemovedOrUnreadIsNeverTakenToBeFreeOfAnotherMarfa() throws {
        let address = URL(string: "http://localhost:8613")!
        let needsYou = ThisMacHostState.unavailable("The connector host on this Mac needs you. See This Mac.")
        let elsewhere = try hostStatus(origin: "https://mira.marfa.so")
        #expect(
            ThisMacHost.state(of: .removing(elsewhere), canInstall: true, open: address)
                == .linkedToAnother("mira.marfa.so"))
        #expect(ThisMacHost.state(of: .removing(try hostStatus()), canInstall: true, open: address) == needsYou)

        let unreadable = InstallFailure(stage: .status, kind: .refused, exitStatus: 1, reason: "no status")
        #expect(ThisMacHost.state(of: .unreadable(unreadable), canInstall: true, open: address) == .unknown)
        #expect(ThisMacHost.state(of: .removing(nil), canInstall: true, open: address) == .unknown)
        let unfinishedElsewhere = StillListed(id: "host-0", origin: "https://mira.marfa.so")
        #expect(ThisMacHost.state(of: .mayBeListed(unfinishedElsewhere), canInstall: true, open: address) == .unknown)
        let unfinishedHere = StillListed(id: "host-0", origin: "http://localhost:8613")
        #expect(ThisMacHost.state(of: .mayBeListed(unfinishedHere), canInstall: true, open: address) == needsYou)
    }
}
