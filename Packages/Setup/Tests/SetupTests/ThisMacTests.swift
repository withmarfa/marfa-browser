import Foundation
import MarfaInstall
import Synchronization
import TestSupport
import Testing

@testable import Setup

/// Makes the next host install fail, and the host's state unreadable.
private func failInstallUnread(_ host: FakeHost) {
    host.set {
        $0.installFailure = InstallFailure(stage: .installing, kind: .refused, reason: "no service")
        $0.statusFailure = InstallFailure(stage: .status, kind: .refused, reason: "bad status file")
    }
}

/// The connector host's states, as frame Y10b draws them, and each way its work can fail.
@MainActor @Suite(.timeLimit(.minutes(1))) struct ConnectorHostTests {
    @Test func aHostNotInstalledOffersInstall() async {
        let programs = thisMac()
        let page = context()
        await programs.readThisMac(open: page.control)
        #expect(programs.connectorHost == .notInstalled)
        let row = rows(programs, page).host
        #expect(row.name == "Connector host")
        #expect(row.line == RowLine(words: "Not installed. It runs your plugins’ connectors on this Mac."))
        #expect(row.end == .buttons([RowButton(action: .install)]))
        #expect(!rows(programs, page).showsHostControls)
    }

    @Test func installMakesAHostNamedForThisMacAndRunsTheInstallerWithItsLinkInOneStep() async throws {
        let host = FakeHost()
        let gate = Gate()
        host.set {
            $0.gate = gate
            $0.installs = try? hostStatus()
        }
        let control = FakeControl()
        let programs = thisMac(host: host, arguments: ["--no-service"])
        let page = context(control)
        await programs.readThisMac(open: control)
        let install = Task { await programs.installHost(on: control, named: "Mira’s Mac") }
        try await reach { gate.arrivals == 1 }
        #expect(programs.connectorHost == .installing)
        #expect(rows(programs, page).host.end == .working("Installing"))
        #expect(rows(programs, page).host.line == RowLine(words: "It runs your plugins’ connectors on this Mac."))
        #expect(control.state.withLock { $0.created } == ["Mira’s Mac"])
        #expect(host.state.withLock { $0.links } == [control.state.withLock { $0.made.link }])
        #expect(host.state.withLock { $0.arguments } == [["--no-service"]])
        gate.open()
        await install.value
        #expect(programs.connectorHost == .installed(try hostStatus()))
        #expect(control.state.withLock { $0.deleted }.isEmpty)
    }

    @Test func leavingThePageDoesNotStopAnInstall() async throws {
        let host = FakeHost()
        let gate = Gate()
        host.set {
            $0.gate = gate
            $0.installs = try? hostStatus()
        }
        let control = FakeControl()
        let programs = thisMac(host: host)
        await programs.readThisMac(open: control)
        let page = Task { await programs.installHost(on: control, named: "Mira’s Mac") }
        try await reach { gate.arrivals == 1 }
        page.cancel()
        await afterPendingTasks()
        #expect(programs.connectorHost == .installing)
        #expect(programs.isWorkingOnHost)
        gate.open()
        await page.value
        #expect(programs.connectorHost == .installed(try hostStatus()))
        #expect(host.calls == ["install"])
    }

    @Test func aHostWhoseServiceIsStillStartingAfterItsInstallIsNotSaidToBeStopped() async throws {
        let host = FakeHost()
        host.set {
            $0.installs = try? hostStatus()
            $0.startingReads = .max
        }
        let control = FakeControl()
        let programs = thisMac(host: host)
        let page = context(control)
        await programs.readThisMac(open: control)
        await programs.installHost(on: control, named: "Mira’s Mac")
        #expect(programs.isStartingHost)
        #expect(rows(programs, page).host.line == RowLine(words: "Linked to your Marfa."))

        host.set { $0.startingReads = 0 }
        try await reach { !programs.isStartingHost }
        #expect(programs.connectorHost == .installed(try hostStatus()))
        #expect(rows(programs, page).host.line == RowLine(words: "Linked to your Marfa."))
    }

    @Test func removingAHostThatIsStillStartingEndsTheWait() async throws {
        let host = FakeHost()
        host.set {
            $0.installs = try? hostStatus()
            $0.startingReads = .max
        }
        let control = FakeControl()
        let programs = thisMac(host: host)
        await programs.readThisMac(open: control)
        await programs.installHost(on: control, named: "Mira’s Mac")
        let gate = Gate()
        host.set { $0.gate = gate }
        let removal = Task { await programs.removeHost(on: control) }
        try await reach { gate.arrivals == 1 }

        try await reach { !programs.isStartingHost }
        #expect(programs.connectorHost == .removing(try hostStatus(running: false)))
        gate.open()
        await removal.value
        #expect(programs.connectorHost == .notInstalled)
        #expect(control.state.withLock { $0.forgotten } == ["host-1"])
    }

    @Test func aLinkTheMarfaRefusesRunsNoInstallerAndSaysWhyInTheLog() async {
        let host = FakeHost()
        let control = FakeControl()
        control.set { $0.createFailure = ControlFailure(reason: "This sign-in can’t manage connectors.") }
        let programs = thisMac(host: host)
        let page = context(control)
        await programs.readThisMac(open: control)
        await programs.installHost(on: control, named: "Mira’s Mac")
        guard case .failed(let failure) = programs.connectorHost else {
            Issue.record("The host should have failed, not \(programs.connectorHost).")
            return
        }
        #expect(failure.log.contains("This sign-in can’t manage connectors."))
        #expect(!host.calls.contains("install"))
        let row = rows(programs, page).host
        #expect(row.line == RowLine(words: "It couldn’t be installed. The log says why.", needsYou: true))
        #expect(row.end == .buttons([RowButton(action: .showHostLog), RowButton(action: .tryAgain)]))
    }

    @Test func anInstallerFailureKeepsItsReasonAndTheMarfaForgetsTheHostItMade() async throws {
        let host = FakeHost()
        host.set {
            $0.installFailure = InstallFailure(
                stage: .installing, kind: .refused, exitStatus: 1, reason: "the link has expired\nask for a new one")
        }
        let control = FakeControl()
        let programs = thisMac(host: host)
        await programs.readThisMac(open: control)
        await programs.installHost(on: control, named: "Mira’s Mac")
        #expect(programs.connectorHost == .failed(HostFailure(log: "the link has expired\nask for a new one")))
        #expect(control.state.withLock { $0.deleted } == ["host-1"])
        let log = try #require(HostLog.write(HostFailure(log: "the link has expired\nask for a new one")))
        #expect(try String(contentsOf: log, encoding: .utf8) == "the link has expired\nask for a new one")
        try FileManager.default.removeItem(at: log)
    }

    @Test func aFailureAfterTheHostLinkedKeepsTheHostInTheMarfa() async throws {
        let host = FakeHost()
        let control = FakeControl()
        let programs = thisMac(host: host)
        await programs.readThisMac(open: control)
        // The run linked the host before it failed, so the host reports the Marfa's new host as its own.
        host.set {
            $0.status = try? hostStatus()
            $0.installFailure = InstallFailure(stage: .installing, kind: .refused, exitStatus: 1, reason: "no service")
        }
        await programs.installHost(on: control, named: "Mira’s Mac")
        #expect(control.state.withLock { $0.deleted }.isEmpty)
    }

    @Test func tryAgainInstallsAfterAFailure() async throws {
        let host = FakeHost()
        host.set { $0.installFailure = InstallFailure(stage: .installing, kind: .refused, reason: "offline") }
        let control = FakeControl()
        let programs = thisMac(host: host)
        await programs.readThisMac(open: control)
        await programs.installHost(on: control, named: "Mira’s Mac")
        host.set {
            $0.installFailure = nil
            $0.installs = try? hostStatus()
        }
        await programs.installHost(on: control, named: "Mira’s Mac")
        #expect(programs.connectorHost == .installed(try hostStatus()))
        #expect(control.state.withLock { $0.created.count } == 2)
    }

    // MARK: The release's proof

    @Test func aHostWhoseProofCannotBeDownloadedIsNotInstalledAndItsMarfaForgetsTheHostItMade() async throws {
        let host = FakeHost()
        host.set { $0.proof = .unavailable }
        let control = FakeControl()
        let programs = thisMac(host: host)
        let page = context(control)
        await programs.readThisMac(open: control)
        await programs.installHost(on: control, named: "Mira’s Mac")

        #expect(programs.connectorHost == .proofUnavailable)
        #expect(!host.calls.contains("install"))
        #expect(control.state.withLock { $0.forgotten } == ["host-1"])
        #expect(!programs.hasWorkToFinish)
        let row = rows(programs, page).host
        #expect(
            row.line
                == RowLine(
                    words: "Not installed, because the proof of who made it couldn’t be downloaded. Trying again "
                        + "usually works.",
                    needsYou: true))
        #expect(row.end == .buttons([RowButton(action: .declineInstall), RowButton(action: .tryAgain)]))
        #expect(!rows(programs, page).showsHostControls)
    }

    @Test func tryAgainAfterTheProofCouldNotBeDownloadedInstallsTheHostOnlyWithItsProof() async throws {
        let host = FakeHost()
        host.set {
            $0.proof = .unavailable
            $0.installs = try? hostStatus()
        }
        let control = FakeControl()
        let programs = thisMac(host: host)
        await programs.readThisMac(open: control)
        await programs.installHost(on: control, named: "Mira’s Mac")

        await programs.installHost(on: control, named: "Mira’s Mac")
        #expect(control.state.withLock { $0.created.count } == 2)
        #expect(programs.connectorHost == .proofUnavailable)
        #expect(!host.calls.contains("install"))

        host.set { $0.proof = .holds }
        await programs.installHost(on: control, named: "Mira’s Mac")
        #expect(programs.connectorHost == .installed(try hostStatus()))
        #expect(control.state.withLock { $0.forgotten } == ["host-1", "host-1"])
    }

    @Test func cancelAfterTheProofCouldNotBeDownloadedInstallsNothing() async throws {
        let host = FakeHost()
        host.set { $0.proof = .unavailable }
        let control = FakeControl()
        let programs = thisMac(host: host)
        await programs.readThisMac(open: control)
        await programs.installHost(on: control, named: "Mira’s Mac")

        programs.declineHostInstall(open: control.address)
        #expect(programs.connectorHost == .notInstalled)
        #expect(!host.calls.contains("install"))
        #expect(control.state.withLock { $0.created.count } == 1)
    }

    @Test func aHostWhoseProofFailsIsRefusedWithNoWayPast() async throws {
        let host = FakeHost()
        host.set { $0.proof = .fails }
        let control = FakeControl()
        let programs = thisMac(host: host)
        let page = context(control)
        await programs.readThisMac(open: control)
        await programs.installHost(on: control, named: "Mira’s Mac")

        #expect(programs.connectorHost == .proofFailed(HostFailure(log: hostProofFailed.reason)))
        #expect(control.state.withLock { $0.forgotten } == ["host-1"])
        let row = rows(programs, page).host
        #expect(
            row.line
                == RowLine(
                    words: "Not installed. The check of who made this release failed. If there’s an update to Marfa "
                        + "Browser, installing it and then trying again may help.",
                    needsYou: true))
        #expect(row.end == .buttons([RowButton(action: .showHostLog)]))

        await programs.installHost(on: control, named: "Mira’s Mac")
        #expect(control.state.withLock { $0.created.count } == 1)
    }

    @Test func aHostTheMarfaWouldNotForgetAfterItsProofFailedCanBeForgottenButNeverInstalledAgain() async throws {
        let host = FakeHost()
        host.set { $0.proof = .fails }
        let control = FakeControl()
        let notAnswering = ControlFailure(reason: "The Marfa isn’t answering.")
        control.set { $0.deleteFailures = [notAnswering, notAnswering] }
        let programs = thisMac(host: host)
        let page = context(control)
        await programs.readThisMac(open: control)
        await programs.installHost(on: control, named: "Mira’s Mac")

        #expect(programs.connectorHost == .stillListed(StillListed(id: "host-1", origin: "http://localhost:8613")))
        #expect(programs.shownHost(open: control.address) == .proofFailed(HostFailure(log: hostProofFailed.reason)))
        let row = rows(programs, page).host
        #expect(
            row.line
                == RowLine(
                    words: "Not installed. The check of who made this release failed. If there’s an update to Marfa "
                        + "Browser, installing it and then trying again may help.",
                    needsYou: true))
        let buttons = RowEnd.buttons([RowButton(action: .showHostLog), RowButton(action: .forgetHost)])
        #expect(row.end == buttons)

        await programs.installHost(on: control, named: "Mira’s Mac")
        #expect(control.state.withLock { $0.created.count } == 1)
        #expect(control.state.withLock { $0.deleted.count } == 1, "Install does nothing after a proof that failed.")

        let gate = Gate()
        control.set { $0.deleteGate = gate }
        let retry = Task { await programs.retryUnlisting(on: control) }
        try await reach { gate.arrivals == 1 }
        #expect(
            rows(programs, page).host
                == ProgramRow(
                    name: "Connector host", line: RowLine(words: "It runs your plugins’ connectors on this Mac."),
                    end: .working("Removing")))
        control.set { $0.deleteGate = nil }
        gate.open()
        await retry.value
        #expect(
            rows(programs, page).host
                == ProgramRow(
                    name: "Connector host",
                    line: RowLine(
                        words: "Your Marfa still lists the host from the last install. The Marfa isn’t answering.",
                        needsYou: true),
                    end: buttons))

        await programs.retryUnlisting(on: control)
        #expect(control.state.withLock { $0.forgotten } == ["host-1"])
        #expect(programs.connectorHost == .notInstalled)
        #expect(programs.hostProblem == nil)
    }

    @Test func anInstalledHostIsCheckedOnceAndSaysItIsUpToDate() async throws {
        let host = FakeHost()
        host.set { $0.status = try? hostStatus() }
        let programs = thisMac(host: host)
        let page = context()
        await programs.readThisMac(open: page.control)
        await programs.readThisMac(open: page.control)
        #expect(host.calls.filter { $0 == "check" }.count == 1)
        let row = rows(programs, page).host
        #expect(row.name == "Connector host 0.4.2")
        #expect(row.line == RowLine(words: "Linked to your Marfa. Up to date, checked today at \(checkedAt)."))
        #expect(row.end == .buttons([RowButton(action: .checkForUpdates)]))
        #expect(rows(programs, page).showsHostControls)
        #expect(rows(programs, page).dailyUpdates)
    }

    @Test func anUpdateReadyAddsUpdateBesideCheckForUpdates() async throws {
        let host = FakeHost()
        let ready = try hostUpdate(release: "0.4.1", newest: "0.4.2")
        host.set {
            $0.status = try? hostStatus(release: "0.4.1")
            $0.update = ready
        }
        let programs = thisMac(host: host)
        let page = context()
        await programs.readThisMac(open: page.control)
        let row = rows(programs, page).host
        #expect(row.name == "Connector host 0.4.1")
        #expect(row.line == RowLine(words: "Linked to your Marfa. Version 0.4.2 is available."))
        #expect(
            row.end == .buttons([RowButton(action: .checkForUpdates), RowButton(action: .updateHost, isMain: true)]))
    }

    @Test func updatingShowsTheReleaseItMovesToThenChecksAgain() async throws {
        let host = FakeHost()
        let gate = Gate()
        let ready = try hostUpdate(release: "0.4.1", newest: "0.4.2")
        let upToDate = try hostUpdate(release: "0.4.2", newest: "0.4.2")
        host.set {
            $0.status = try? hostStatus(release: "0.4.1")
            $0.update = ready
            $0.updates = try? hostStatus(release: "0.4.2")
        }
        let programs = thisMac(host: host)
        let page = context()
        await programs.readThisMac(open: page.control)
        host.set { $0.gate = gate }
        let update = Task { await programs.updateHost() }
        try await reach { gate.arrivals == 1 }
        let row = rows(programs, page).host
        #expect(row.name == "Connector host 0.4.1")
        #expect(row.line == RowLine(words: "Linked to your Marfa."))
        #expect(row.end == .working("Updating to 0.4.2"))
        host.set { $0.update = upToDate }
        gate.open()
        await update.value
        #expect(programs.connectorHost == .installed(try hostStatus(release: "0.4.2")))
        #expect(rows(programs, page).host.end == .buttons([RowButton(action: .checkForUpdates)]))
    }

    @Test func anUpdateThatFailsSaysWhyAndKeepsTheHost() async throws {
        let host = FakeHost()
        let ready = try hostUpdate(release: "0.4.1", newest: "0.4.2")
        host.set {
            $0.status = try? hostStatus(release: "0.4.1")
            $0.update = ready
            $0.updateFailure = InstallFailure(
                stage: .connectorHostUpdate, kind: .refused, reason: "the download did not match its checksum")
        }
        let programs = thisMac(host: host)
        let page = context()
        await programs.readThisMac(open: page.control)
        await programs.updateHost()
        let row = rows(programs, page).host
        #expect(row.line == RowLine(words: "It didn’t update. the download did not match its checksum", needsYou: true))
        #expect(programs.connectorHost == .installed(try hostStatus(release: "0.4.1")))
    }

    @Test func updateAutomaticallyTurnsTheDailyCheckOnAndOff() async throws {
        let host = FakeHost()
        host.set { $0.status = try? hostStatus(dailyUpdates: true) }
        let programs = thisMac(host: host)
        let page = context()
        await programs.readThisMac(open: page.control)
        await programs.setHostDailyUpdates(false)
        #expect(host.calls.contains("updates off"))
        #expect(!rows(programs, page).dailyUpdates)
        host.set {
            $0.dailyFailure = InstallFailure(stage: .connectorHostSettings, kind: .refused, reason: "read-only")
        }
        await programs.setHostDailyUpdates(true)
        #expect(!rows(programs, page).dailyUpdates)
        #expect(
            programs.hostProblem
                == .dailyUpdatesNotChanged(
                    InstallFailure(stage: .connectorHostSettings, kind: .refused, reason: "read-only")))
    }

    @Test func aHostLinkedToAnotherMarfaSaysSo() async throws {
        let host = FakeHost()
        host.set { $0.status = try? hostStatus(origin: "https://work.marfa.so") }
        let programs = thisMac(host: host)
        let page = context()
        await programs.readThisMac(open: page.control)
        #expect(
            rows(programs, page).host.line
                == RowLine(words: "Linked to work.marfa.so. Up to date, checked today at \(checkedAt)."))
    }

    @Test func removeUninstallsThenTheMarfaForgetsTheHost() async throws {
        let host = FakeHost()
        host.set { $0.status = try? hostStatus() }
        let control = FakeControl()
        let programs = thisMac(host: host)
        await programs.readThisMac(open: control)
        await programs.removeHost(on: control)
        #expect(host.calls.contains("remove"))
        #expect(control.state.withLock { $0.deleted } == ["host-1"])
        #expect(programs.connectorHost == .notInstalled)
    }

    @Test func aMarfaThatDoesNotForgetTheHostIsSaidAndAskedAgain() async throws {
        let host = FakeHost()
        host.set { $0.status = try? hostStatus() }
        let control = FakeControl()
        control.set { $0.deleteFailures = [ControlFailure(reason: "The Marfa isn’t answering.")] }
        let programs = thisMac(host: host)
        let page = context(control)
        await programs.readThisMac(open: control)
        await programs.removeHost(on: control)
        #expect(programs.connectorHost == .stillListed(StillListed(id: "host-1", origin: "http://localhost:8613")))
        #expect(programs.hostLog(open: control.address) == nil)
        let row = rows(programs, page).host
        #expect(row.line == RowLine(words: "Removed from this Mac, but your Marfa still lists it.", needsYou: true))
        #expect(row.end == .buttons([RowButton(action: .retryUnlisting, isMain: true)]))
        await programs.readThisMac(open: control)
        #expect(rows(programs, page).host == row)
        await programs.retryUnlisting(on: control)
        #expect(control.state.withLock { $0.deleted } == ["host-1", "host-1"])
        #expect(programs.connectorHost == .notInstalled)
    }

    @Test func aHostAlreadyGoneFromItsMarfaCountsAsForgotten() async throws {
        let host = FakeHost()
        host.set { $0.status = try? hostStatus() }
        let control = FakeControl()
        control.set { $0.deleteFailures = [ControlFailure(reason: "No connector host has that ID.", isNotFound: true)] }
        let programs = thisMac(host: host)
        await programs.readThisMac(open: control)
        await programs.removeHost(on: control)
        #expect(programs.connectorHost == .notInstalled)
    }

    @Test func aHostOfAnotherMarfaStaysListedThereAndThisMacSaysWhere() async throws {
        let host = FakeHost()
        host.set { $0.status = try? hostStatus(origin: "https://work.marfa.so") }
        let control = FakeControl()
        let programs = thisMac(host: host)
        let page = context(control)
        await programs.readThisMac(open: control)
        await programs.removeHost(on: control)
        #expect(control.state.withLock { $0.deleted }.isEmpty)
        let row = rows(programs, page).host
        #expect(row.line == RowLine(words: "Removed from this Mac. work.marfa.so still lists it.", needsYou: true))
        #expect(row.end == .buttons([RowButton(action: .install)]))
    }

    @Test func anUninstallThatFailsKeepsTheHostAndAsksTheMarfaNothing() async throws {
        let host = FakeHost()
        host.set {
            $0.status = try? hostStatus()
            $0.removeFailure = InstallFailure(stage: .removing, kind: .refused, reason: "launchctl refused")
        }
        let control = FakeControl()
        let programs = thisMac(host: host)
        let page = context(control)
        await programs.readThisMac(open: control)
        await programs.removeHost(on: control)
        #expect(control.state.withLock { $0.deleted }.isEmpty)
        #expect(programs.connectorHost == .installed(try hostStatus()))
        #expect(
            rows(programs, page).host.line == RowLine(words: "It wasn’t removed. launchctl refused", needsYou: true))
    }

    @Test func aHostInstallStoppedPartWayStillHasTheMarfaForgetTheHostItMade() async throws {
        let host = FakeHost()
        let gate = Gate()
        host.set { $0.gate = gate }
        let control = FakeControl()
        let programs = thisMac(host: host)
        await programs.readThisMac(open: control)
        let install = Task { await programs.installHost(on: control, named: "Mira’s Mac") }
        try await reach { gate.arrivals == 1 }
        await programs.stopWork()
        await install.value
        #expect(control.state.withLock { $0.forgotten } == ["host-1"])
        guard case .failed = programs.connectorHost else {
            Issue.record("A stopped install should read as failed, not \(programs.connectorHost).")
            return
        }
    }

    @Test func aHostTheMarfaWouldNotForgetAfterAFailedInstallShowsTheFailureThenThatTryAgainFoundItStillListed()
        async throws
    {
        let host = FakeHost()
        host.set { $0.installFailure = InstallFailure(stage: .installing, kind: .refused, reason: "offline") }
        let control = FakeControl()
        let notAnswering = ControlFailure(reason: "The Marfa isn’t answering.")
        control.set { $0.deleteFailures = [notAnswering, notAnswering] }
        let programs = thisMac(host: host)
        let page = context(control)
        await programs.readThisMac(open: control)
        await programs.installHost(on: control, named: "Mira’s Mac")
        #expect(programs.connectorHost == .stillListed(StillListed(id: "host-1", origin: "http://localhost:8613")))
        #expect(programs.hostLog(open: control.address) == HostFailure(log: "offline"))
        let failed = rows(programs, page).host
        #expect(failed.line == RowLine(words: "It couldn’t be installed. The log says why.", needsYou: true))
        #expect(failed.end == .buttons([RowButton(action: .showHostLog), RowButton(action: .tryAgain)]))
        await programs.readThisMac(open: control)
        #expect(rows(programs, page).host == failed, "A read keeps the failure while the Marfa lists the host.")

        host.set {
            $0.installFailure = nil
            $0.installs = try? hostStatus()
        }
        await programs.installHost(on: control, named: "Mira’s Mac")
        #expect(control.state.withLock { $0.created } == ["Mira’s Mac"], "No second host while the first is listed.")
        let stillListed = rows(programs, page).host
        #expect(
            stillListed.line
                == RowLine(
                    words: "Your Marfa still lists the host from the last install. The Marfa isn’t answering.",
                    needsYou: true))
        #expect(stillListed.end == failed.end)
        #expect(programs.hostLog(open: control.address) == HostFailure(log: "offline"))

        await programs.installHost(on: control, named: "Mira’s Mac")
        #expect(control.state.withLock { $0.forgotten } == ["host-1"])
        #expect(control.state.withLock { $0.created.count } == 2)
        #expect(programs.connectorHost == .installed(try hostStatus()))
        #expect(programs.hostProblem == nil)
    }

    @Test func aHostTheMarfaWouldNotForgetAfterItsProofCouldNotBeDownloadedShowsThatUntilCancel() async throws {
        let host = FakeHost()
        host.set { $0.proof = .unavailable }
        let control = FakeControl()
        let notAnswering = ControlFailure(reason: "The Marfa isn’t answering.")
        control.set { $0.deleteFailures = [notAnswering, notAnswering] }
        let programs = thisMac(host: host)
        let page = context(control)
        await programs.readThisMac(open: control)
        await programs.installHost(on: control, named: "Mira’s Mac")

        let listed = StillListed(id: "host-1", origin: "http://localhost:8613")
        #expect(programs.connectorHost == .stillListed(listed))
        #expect(programs.shownHost(open: control.address) == .proofUnavailable)
        let buttons = RowEnd.buttons([RowButton(action: .declineInstall), RowButton(action: .tryAgain)])
        #expect(rows(programs, page).host.end == buttons)

        await programs.installHost(on: control, named: "Mira’s Mac")
        #expect(programs.shownHost(open: control.address) == .proofUnavailable)
        #expect(
            rows(programs, page).host
                == ProgramRow(
                    name: "Connector host",
                    line: RowLine(
                        words: "Your Marfa still lists the host from the last install. The Marfa isn’t answering.",
                        needsYou: true),
                    end: buttons))

        programs.declineHostInstall(open: control.address)
        #expect(programs.hostProblem == nil)
        #expect(programs.shownHost(open: control.address) == .stillListed(listed))
        #expect(rows(programs, page).host.end == .buttons([RowButton(action: .retryUnlisting, isMain: true)]))
        #expect(control.state.withLock { $0.created.count } == 1)
    }

    @Test func aFailedInstallWhoseHostCannotBeReadForgetsNothingAndSaysTheMarfaMayStillListIt() async throws {
        let kept = try ScratchDefaults.make("LocalProgramsTests")
        let host = FakeHost()
        let control = FakeControl()
        let programs = thisMac(host: host, records: kept)
        let page = context(control)
        await programs.readThisMac(open: control)
        failInstallUnread(host)
        await programs.installHost(on: control, named: "Mira’s Mac")

        let listed = StillListed(id: "host-1", origin: "http://localhost:8613")
        #expect(control.state.withLock { $0.deleted }.isEmpty, "A host this Mac could not read may be linked here.")
        #expect(programs.connectorHost == .mayBeListed(listed))
        let row = rows(programs, page).host
        let words = "The install didn’t finish. Your Marfa may still list the connector host."
        #expect(row.line == RowLine(words: words, needsYou: true))
        #expect(row.end == .buttons([RowButton(action: .settleHost, isMain: true)]))

        host.set { $0.statusFailure = nil }
        let next = thisMac(host: host, records: kept)
        await next.readThisMac(open: control)
        #expect(next.connectorHost == .stillListed(listed), "The record outlives the app.")
    }

    @Test func tryAgainAfterAnUnreadHostKeepsAHostLinkedHere() async throws {
        let host = FakeHost()
        let control = FakeControl()
        let programs = thisMac(host: host, records: try ScratchDefaults.make("LocalProgramsTests"))
        await programs.readThisMac(open: control)
        failInstallUnread(host)
        await programs.installHost(on: control, named: "Mira’s Mac")
        host.set {
            $0.statusFailure = nil
            $0.status = try? hostStatus()
        }
        await programs.settleHost(on: control)
        #expect(control.state.withLock { $0.deleted }.isEmpty)
        #expect(programs.connectorHost == .installed(try hostStatus()))
    }

    @Test func aHostThatLinkedHereAfterAnUnfinishedInstallShowsAsRemovedOnceTakenOff() async throws {
        let host = FakeHost()
        let control = FakeControl()
        let programs = thisMac(host: host)
        let page = context(control)
        await programs.readThisMac(open: control)
        failInstallUnread(host)
        await programs.installHost(on: control, named: "Mira’s Mac")
        host.set {
            $0.statusFailure = nil
            $0.status = try? hostStatus()
        }
        await programs.settleHost(on: control)

        control.set { $0.deleteFailures = [ControlFailure(reason: "The Marfa isn’t answering.")] }
        await programs.removeHost(on: control)
        let listed = StillListed(id: "host-1", origin: "http://localhost:8613")
        #expect(programs.shownHost(open: control.address) == .stillListed(listed))
        #expect(
            rows(programs, page).host.line
                == RowLine(words: "Removed from this Mac, but your Marfa still lists it.", needsYou: true))
    }

    @Test func tryAgainAfterAnUnreadHostHasTheMarfaForgetAHostNotHere() async throws {
        let kept = try ScratchDefaults.make("LocalProgramsTests")
        let host = FakeHost()
        let control = FakeControl()
        let programs = thisMac(host: host, records: kept)
        await programs.readThisMac(open: control)
        failInstallUnread(host)
        await programs.installHost(on: control, named: "Mira’s Mac")
        await programs.settleHost(on: control)
        #expect(control.state.withLock { $0.deleted }.isEmpty, "A read that fails again still forgets nothing.")

        host.set { $0.statusFailure = nil }
        await programs.settleHost(on: control)
        #expect(control.state.withLock { $0.forgotten } == ["host-1"])
        #expect(programs.connectorHost == .notInstalled)
        let next = thisMac(host: host, records: kept)
        await next.readThisMac(open: control)
        #expect(next.connectorHost == .notInstalled)
    }

    @Test func aQuitStopsWaitingForAMarfaThatDoesNotAnswerAndKeepsTheHostListed() async throws {
        let kept = try ScratchDefaults.make("LocalProgramsTests")
        let host = FakeHost()
        let installGate = Gate()
        host.set { $0.gate = installGate }
        let control = FakeControl()
        let deleteGate = Gate()
        control.set { $0.deleteGate = deleteGate }
        let programs = thisMac(host: host, records: kept, forgetLimitAtQuit: .milliseconds(50))
        await programs.readThisMac(open: control)
        let install = Task { await programs.installHost(on: control, named: "Mira’s Mac") }
        try await reach { installGate.arrivals == 1 }

        let started = ContinuousClock.now
        await programs.stopWork()
        #expect(ContinuousClock.now - started < .seconds(3), "The quit waited on the Marfa.")
        await install.value
        #expect(deleteGate.arrivals == 1)
        #expect(control.state.withLock { $0.forgotten }.isEmpty)

        let next = thisMac(host: host, records: kept)
        await next.readThisMac(open: control)
        #expect(next.connectorHost == .stillListed(StillListed(id: "host-1", origin: "http://localhost:8613")))
        deleteGate.open()
    }

    @Test func installingAHostAfterOneStillListedElsewhereKeepsThatListing() async throws {
        let kept = try ScratchDefaults.make("LocalProgramsTests")
        let host = FakeHost()
        host.set { $0.status = try? hostStatus(origin: "https://work.marfa.so", id: "host-9") }
        let control = FakeControl()
        let programs = thisMac(host: host, records: kept)
        await programs.readThisMac(open: control)
        await programs.removeHost(on: control)
        let elsewhere = StillListed(id: "host-9", origin: "https://work.marfa.so")
        #expect(programs.connectorHost == .stillListed(elsewhere))

        host.set { $0.installs = try? hostStatus() }
        await programs.installHost(on: control, named: "Mira’s Mac")
        #expect(programs.connectorHost == .installed(try hostStatus()))
        await programs.removeHost(on: control)
        #expect(control.state.withLock { $0.forgotten } == ["host-1"])
        #expect(programs.connectorHost == .stillListed(elsewhere), "The other Marfa still lists its host.")

        let next = thisMac(host: host, records: kept)
        await next.readThisMac(open: control)
        #expect(next.connectorHost == .stillListed(elsewhere))
    }

    @Test func readingALinkedHostWritesItsRecordOnlyWhenItChanges() async throws {
        let kept = try CountingRecords.make("LocalProgramsTests")
        let host = FakeHost()
        host.set { $0.status = try? hostStatus() }
        let control = FakeControl()
        let programs = thisMac(host: host, records: kept)
        for _ in 0..<3 { await programs.readThisMac(open: control) }
        #expect(kept.writes(of: LocalPrograms.hostRecordsKey) == 1)
    }

    @Test func aHostStillListedIsShownAgainAfterTheAppQuitsUntilItsMarfaForgetsIt() async throws {
        let kept = try ScratchDefaults.make("LocalProgramsTests")
        let host = FakeHost()
        host.set { $0.status = try? hostStatus() }
        let control = FakeControl()
        control.set { $0.deleteFailures = [ControlFailure(reason: "The Marfa isn’t answering.")] }
        let first = thisMac(host: host, records: kept)
        await first.readThisMac(open: control)
        await first.removeHost(on: control)
        let listed = HostState.stillListed(StillListed(id: "host-1", origin: "http://localhost:8613"))
        #expect(first.connectorHost == listed)

        let second = thisMac(host: host, records: kept)
        await second.readThisMac(open: control)
        #expect(second.connectorHost == listed)
        await second.retryUnlisting(on: control)
        #expect(second.connectorHost == .notInstalled)

        let third = thisMac(host: host, records: kept)
        await third.readThisMac(open: control)
        #expect(third.connectorHost == .notInstalled)
    }

    @Test func removingAHostWhoseStateCannotBeReadHasItsMarfaForgetIt() async throws {
        let kept = try ScratchDefaults.make("LocalProgramsTests")
        let host = FakeHost()
        host.set { $0.status = try? hostStatus() }
        let control = FakeControl()
        let programs = thisMac(host: host, records: kept)
        await programs.readThisMac(open: control)
        host.set { $0.statusFailure = InstallFailure(stage: .status, kind: .refused, reason: "bad status file") }
        await programs.readThisMac(open: control)
        guard case .unreadable = programs.connectorHost else {
            Issue.record("The host should read as unreadable, not \(programs.connectorHost).")
            return
        }
        host.set { $0.statusFailure = nil }
        await programs.removeHost(on: control)
        #expect(host.calls.contains("remove"))
        #expect(control.state.withLock { $0.forgotten } == ["host-1"])
        #expect(programs.connectorHost == .notInstalled)
    }

    @Test func removingAHostThisMacNeverReadSaysItsMarfaMayStillListIt() async throws {
        let host = FakeHost()
        host.set { $0.statusFailure = InstallFailure(stage: .status, kind: .refused, reason: "bad status file") }
        let control = FakeControl()
        let programs = thisMac(host: host, records: try ScratchDefaults.make("LocalProgramsTests"))
        let page = context(control)
        await programs.readThisMac(open: control)
        host.set { $0.statusFailure = nil }
        await programs.removeHost(on: control)
        #expect(host.calls.contains("remove"))
        #expect(control.state.withLock { $0.deleted }.isEmpty)
        #expect(
            rows(programs, page).host.line
                == RowLine(words: "Removed from this Mac. Your Marfa may still list it.", needsYou: true))
    }

    @Test func aBuildForTestingNeverRemovesAHostWhileThePersonsOwnHostRuns() async throws {
        let host = FakeHost()
        host.set { $0.status = try? hostStatus() }
        let control = FakeControl()
        let programs = thisMac(host: host, personsHostIsLoaded: true)
        let page = context(control)
        await programs.readThisMac(open: control)
        await programs.removeHost(on: control)
        #expect(!host.calls.contains("remove"))
        #expect(control.state.withLock { $0.deleted }.isEmpty)
        #expect(programs.connectorHost == .installed(try hostStatus()))
        #expect(
            rows(programs, page).host.line
                == RowLine(
                    words: "This build doesn’t remove a connector host while your own connector host runs.",
                    needsYou: true))
    }

    @Test func aJobLaunchdDoesNotHaveIsNotLoaded() async {
        #expect(!(await LaunchJob.isLoaded("so.marfa.test.\(UUID().uuidString)")))
    }

    @Test func aBuildWithNoTestHomeOffersNoInstall() async {
        let programs = thisMac(host: nil)
        let page = context()
        await programs.readThisMac(open: page.control)
        let row = rows(programs, page).host
        #expect(
            row.line
                == RowLine(words: "Not installed. This build installs it only into a test folder, and none is set."))
        #expect(row.end == .buttons([RowButton(action: .install, isEnabled: false)]))
    }

    @Test func aDebugBuildInstallsTheHostOnlyIntoTheTestHomeWithNoService() throws {
        #expect(LocalPrograms.testHostConfiguration(environment: [:]) == nil)
        let configuration = try #require(
            LocalPrograms.testHostConfiguration(environment: ["MARFA_INSTALL_TEST_HOME": "/Users/mira/.mi-abc/home"]))
        #expect(
            configuration.connectorHost.path(percentEncoded: false)
                == "/Users/mira/.mi-abc/home/.local/bin/marfa-connector-host")
        #expect(configuration.requireReleaseProof)
        let programs = LocalPrograms.inTestRoot(environment: ["MARFA_INSTALL_TEST_HOME": "/Users/mira/.mi-abc/home"])
        #expect(programs.hostArguments == ["--no-service"])
        #expect(programs.canInstallHost)
        #expect(!LocalPrograms.inTestRoot(environment: [:]).canInstallHost)
        #expect(LocalPrograms.inTestRoot(environment: [:]).serverFolder == nil)
    }
}

/// Marfa on this Mac: its row, stopping and starting, its own update, and removing it.
@MainActor @Suite(.timeLimit(.minutes(1))) struct ThisMacsMarfaTests {
    @Test func noMarfaOnThisMacLeavesItsSectionOut() async {
        let programs = thisMac()
        await programs.readThisMac(open: FakeControl())
        #expect(programs.thisMacMarfa == .notInstalled)
        #expect(rows(programs, context()).marfa == nil)
    }

    @Test func aRemovedMarfaThatKeptItsDataLeavesItsSectionOut() async {
        let programs = thisMac(marfa: FakeLocalMarfa(status: .removedKeepingData))
        await programs.readThisMac(open: FakeControl())
        #expect(rows(programs, context()).marfa == nil)
    }

    @Test func aRunningMarfaSaysWhatIsTrueAndOffersStop() async throws {
        let programs = thisMac(marfa: FakeLocalMarfa(status: .installed(try serverStatus())))
        let page = context(FakeControl("https://mira.marfa.so"))
        await programs.readThisMac(open: page.control)
        let row = try #require(rows(programs, page).marfa)
        #expect(row.name == "Marfa 0.0.137")
        #expect(row.line == RowLine(words: "Running. It starts when you log in, and only this Mac can reach it."))
        #expect(row.end == .buttons([RowButton(action: .stop)]))
        #expect(rows(programs, page).marfaFiles == "In marfa-server, in your home folder.")
        #expect(rows(programs, page).canRemoveMarfa)
    }

    @Test(arguments: [
        (
            true, false, "on", "local",
            "Running, but not answering. It starts when you log in, and only this Mac can reach it."
        ),
        (false, false, "off", "local", "Stopped. It doesn’t start when you log in. Only this Mac can reach it."),
        (
            true, true, "on", "tailscale",
            "Running. It starts when you log in, and other devices reach it at mac.tail.ts.net."
        ),
    ])
    func eachStateHasItsLine(running: Bool, answering: Bool, autostart: String, access: String, line: String)
        async throws
    {
        let status = try serverStatus(
            running: running, answering: answering, autostart: autostart, access: access,
            address: access == "local" ? "http://localhost:8613" : "https://mac.tail.ts.net")
        let programs = thisMac(marfa: FakeLocalMarfa(status: .installed(status)))
        let page = context(FakeControl("https://mira.marfa.so"))
        await programs.readThisMac(open: page.control)
        #expect(try #require(rows(programs, page).marfa).line == RowLine(words: line))
        #expect(try #require(rows(programs, page).marfa).end == .buttons([RowButton(action: running ? .stop : .start)]))
    }

    @Test func stopShowsStoppingThenStartIsOffered() async throws {
        let marfa = FakeLocalMarfa(status: .installed(try serverStatus()))
        let gate = Gate()
        let programs = thisMac(marfa: marfa)
        let page = context(FakeControl("https://mira.marfa.so"))
        await programs.readThisMac(open: page.control)
        marfa.set { $0.gate = gate }
        let stop = Task { await programs.stopMarfa() }
        try await reach { gate.arrivals == 1 }
        #expect(try #require(rows(programs, page).marfa).end == .working("Stopping"))
        #expect(!rows(programs, page).canRemoveMarfa)
        gate.open()
        await stop.value
        #expect(try #require(rows(programs, page).marfa).end == .buttons([RowButton(action: .start)]))
        await programs.startMarfa()
        #expect(marfa.calls == ["stop", "start"])
        #expect(try #require(rows(programs, page).marfa).end == .buttons([RowButton(action: .stop)]))
    }

    @Test func aStopThatFailsSaysWhy() async throws {
        let marfa = FakeLocalMarfa(status: .installed(try serverStatus()))
        marfa.set { $0.stopFailure = InstallFailure(stage: .stop, kind: .refused, reason: "launchctl refused\nmore") }
        let programs = thisMac(marfa: marfa)
        let page = context(FakeControl("https://mira.marfa.so"))
        await programs.readThisMac(open: page.control)
        await programs.stopMarfa()
        #expect(
            try #require(rows(programs, page).marfa).line
                == RowLine(words: "It didn’t stop. launchctl refused", needsYou: true))
    }

    @Test func updatesAreOfferedOnlyWhenTheOpenMarfaIsThisMacs() async throws {
        let available = ServerUpdate(release: "0.0.137", newest: "0.0.139", isAvailable: true, updatesItself: true)
        let other = FakeControl("https://mira.marfa.so")
        other.set { $0.reads = [.success(available)] }
        let programs = thisMac(marfa: FakeLocalMarfa(status: .installed(try serverStatus())))
        await programs.readThisMac(open: other)
        #expect(programs.serverUpdate == nil)
        #expect(try #require(rows(programs, context(other)).marfa).end == .buttons([RowButton(action: .stop)]))

        let own = FakeControl("http://127.0.0.1:8613")
        own.set { $0.reads = [.success(available)] }
        await programs.readThisMac(open: own)
        let row = try #require(rows(programs, context(own)).marfa)
        #expect(row.line == RowLine(words: "Running. Version 0.0.139 is available."))
        #expect(row.end == .buttons([RowButton(action: .stop), RowButton(action: .update, isMain: true)]))
    }

    @Test func anUpdateShowsUpdatingUntilTheServerSaysItFinishedThroughADroppedConnection() async throws {
        let control = FakeControl()
        let before = ServerUpdate.Finished(
            outcome: .succeeded, release: "0.0.137", finishedAt: checkTime.addingTimeInterval(-86_400))
        let ready = ServerUpdate(
            release: "0.0.137", newest: "0.0.139", isAvailable: true, updatesItself: true, last: before)
        let moving = ServerUpdate(
            release: "0.0.137", newest: "0.0.139", isAvailable: true, updatesItself: true, isMoving: true,
            movingTo: "0.0.139", last: before)
        let done = ServerUpdate(
            release: "0.0.139", newest: "0.0.139", isAvailable: false, updatesItself: true,
            last: .init(outcome: .succeeded, release: "0.0.139", finishedAt: checkTime))
        control.set {
            $0.reads = [.success(ready)]
            $0.started = .success(moving)
        }
        let programs = thisMac(marfa: FakeLocalMarfa(status: .installed(try serverStatus())))
        let page = context(control)
        await programs.readThisMac(open: control)
        let held = Gate()
        control.set {
            $0.reads = [
                .success(moving), .failure(ControlFailure(reason: "offline")),
                .failure(ControlFailure(reason: "offline")), .success(done),
            ]
            $0.held = held
        }
        let update = Task { await programs.updateMarfa(using: control) }
        try await reach { held.arrivals == 1 }
        #expect(try #require(rows(programs, page).marfa).end == .working("Updating to 0.0.139"))
        held.open()
        await update.value
        #expect(programs.marfaProblem == nil)
        #expect(programs.serverUpdate == done)
        #expect(control.state.withLock { $0.startCount } == 1)
    }

    @Test func anUpdateThatRollsBackSaysSoWithTheLog() async throws {
        let control = FakeControl()
        let ready = ServerUpdate(release: "0.0.137", newest: "0.0.139", isAvailable: true, updatesItself: true)
        let back = ServerUpdate(
            release: "0.0.137", newest: "0.0.139", isAvailable: true, updatesItself: true,
            last: .init(outcome: .rolledBack, release: "0.0.139", finishedAt: checkTime, reason: "health check failed"))
        control.set {
            $0.reads = [.success(ready)]
            $0.started = .success(ready)
        }
        let programs = thisMac(marfa: FakeLocalMarfa(status: .installed(try serverStatus())))
        let page = context(control)
        await programs.readThisMac(open: control)
        control.set { $0.reads = [.success(back)] }
        await programs.updateMarfa(using: control)
        #expect(
            programs.marfaProblem == .rolledBack(release: "0.0.139", back: "0.0.137", reason: "health check failed"))
        let row = try #require(rows(programs, page).marfa)
        #expect(
            row.line
                == RowLine(words: "The update to 0.0.139 didn’t finish, so it went back to 0.0.137.", needsYou: true))
        #expect(row.end.buttons?.first == RowButton(action: .showMarfaLog))
    }

    @Test func anUpdateTheServerRefusesSaysWhy() async throws {
        let control = FakeControl()
        let ready = ServerUpdate(release: "0.0.137", newest: "0.0.139", isAvailable: true, updatesItself: true)
        control.set {
            $0.reads = [.success(ready)]
            $0.started = .failure(ControlFailure(reason: "No newer release is ready."))
        }
        let programs = thisMac(marfa: FakeLocalMarfa(status: .installed(try serverStatus())))
        await programs.readThisMac(open: control)
        await programs.updateMarfa(using: control)
        #expect(programs.marfaProblem == .updateRefused("No newer release is ready."))
    }

    @Test func anUpdateUnderWayWhenThePageOpensIsFollowed() async throws {
        let control = FakeControl()
        let moving = ServerUpdate(
            release: "0.0.137", newest: "0.0.139", isAvailable: true, updatesItself: true, isMoving: true,
            movingTo: "0.0.139")
        let done = ServerUpdate(
            release: "0.0.139", newest: "0.0.139", isAvailable: false, updatesItself: true,
            last: .init(outcome: .succeeded, release: "0.0.139", finishedAt: checkTime))
        control.set { $0.reads = [.success(moving), .success(moving), .success(done)] }
        let programs = thisMac(marfa: FakeLocalMarfa(status: .installed(try serverStatus())))
        await programs.readThisMac(open: control)
        #expect(programs.isWorkingOnMarfa)
        try await reach { !programs.isWorkingOnMarfa }
        #expect(programs.serverUpdate == done)
        #expect(programs.marfaProblem == nil)
    }

    @Test func removingTheOpenMarfaClosesItFirstThenRemovesItKeepingItsData() async throws {
        let marfa = FakeLocalMarfa(status: .installed(try serverStatus()))
        let programs = thisMac(marfa: marfa)
        let closes = Closes()
        let page = context(FakeControl(), closes: closes)
        await programs.readThisMac(open: page.control)
        let removed = await programs.removeMarfa(closingFirst: page.closeOpenMarfa)
        #expect(removed)
        #expect(closes.count == 1)
        #expect(marfa.calls == ["remove"])
        #expect(programs.thisMacMarfa == .notInstalled)
        #expect(rows(programs, page).marfa == nil)
    }

    @Test func aMarfaThatCannotBeClosedIsNotRemoved() async throws {
        let marfa = FakeLocalMarfa(status: .installed(try serverStatus()))
        let programs = thisMac(marfa: marfa)
        let closes = Closes()
        closes.problem = "“Shopping” could not be saved."
        let page = context(FakeControl(), closes: closes)
        await programs.readThisMac(open: page.control)
        let removed = await programs.removeMarfa(closingFirst: page.closeOpenMarfa)
        #expect(!removed)
        #expect(marfa.calls.isEmpty)
        #expect(programs.thisMacMarfa == .installed(try serverStatus()))
        #expect(
            try #require(rows(programs, page).marfa).line
                == RowLine(words: "It wasn’t removed. “Shopping” could not be saved.", needsYou: true))
    }

    @Test func aMarfaOthersReachIsThisMacsWhenTheWindowOpensItOnLoopbackAtItsPort() async throws {
        let marfa = FakeLocalMarfa(
            status: .installed(try serverStatus(access: "tailnet", address: "https://mira.tail1234.ts.net")))
        let programs = thisMac(marfa: marfa)
        await programs.readThisMac(open: nil)
        #expect(rows(programs, context(FakeControl("http://localhost:8613"))).isOpenMarfaThisMacs)
        #expect(rows(programs, context(FakeControl("http://127.0.0.1:8613"))).isOpenMarfaThisMacs)
        #expect(!rows(programs, context(FakeControl("http://localhost:9000"))).isOpenMarfaThisMacs)
        #expect(!rows(programs, context(FakeControl("https://work.marfa.so"))).isOpenMarfaThisMacs)
    }

    @Test func aMarfaWhoseStateCannotBeReadIsClosedFirstWhenTheOpenOneIsOnLoopback() async throws {
        let marfa = FakeLocalMarfa()
        marfa.set { $0.statusFailure = InstallFailure(stage: .status, kind: .refused, reason: "bad status") }
        let programs = thisMac(marfa: marfa)
        await programs.readThisMac(open: nil)
        #expect(rows(programs, context(FakeControl("http://localhost:8613"))).isOpenMarfaThisMacs)
        #expect(!rows(programs, context(FakeControl("https://work.marfa.so"))).isOpenMarfaThisMacs)
    }

    @Test func setupInstallsWithoutWaitingForAnUpdateThisMacFollows() async throws {
        let control = FakeControl()
        let moving = ServerUpdate(
            release: "0.0.137", newest: "0.0.139", isAvailable: true, updatesItself: true, isMoving: true,
            movingTo: "0.0.139")
        control.set { $0.reads = [.success(moving)] }
        let programs = thisMac(marfa: FakeLocalMarfa(status: .installed(try serverStatus())))
        await programs.readThisMac(open: control)
        #expect(programs.isWorkingOnMarfa)
        _ = await programs.installMarfa()
        #expect(programs.isWorkingOnMarfa, "Setup's install waited for the update to end.")
        await programs.stopWork()
    }

    @Test func whileMarfaIsRemovedTheSetupWindowWaits() async throws {
        let marfa = FakeLocalMarfa(status: .installed(try serverStatus()))
        let gate = Gate()
        let programs = thisMac(marfa: marfa)
        await programs.readThisMac(open: nil)
        marfa.set { $0.gate = gate }
        let remove = Task { await programs.removeMarfa() }
        try await reach { gate.arrivals == 1 }
        #expect(programs.isRemovingMarfa)
        #expect(try #require(rows(programs, context()).marfa).end == .working("Removing"))
        gate.open()
        _ = await remove.value
        #expect(!programs.isRemovingMarfa)
    }
}

/// What a quit asks while This Mac's work is under way.
@MainActor @Suite(.timeLimit(.minutes(1))) struct ThisMacQuitTests {
    @Test func aQuitDuringAHostInstallAsksAndStoppingTheWorkWaitsForIt() async throws {
        let host = FakeHost()
        let gate = Gate()
        host.set { $0.gate = gate }
        let control = FakeControl()
        let programs = thisMac(host: host)
        await programs.readThisMac(open: control)
        let install = Task { await programs.installHost(on: control, named: "Mira’s Mac") }
        try await reach { gate.arrivals == 1 }
        #expect(programs.hasWorkToFinish)
        #expect(programs.quitQuestion?.title == "Stop installing the connector host and quit?")
        #expect(programs.isWorkingOnHost)
        await programs.stopWork()
        #expect(!programs.isWorkingOnHost)
        await install.value
        guard case .failed = programs.connectorHost else {
            Issue.record("A stopped install should read as not installed, not \(programs.connectorHost).")
            return
        }
    }

    @Test func aQuitDuringStopOrAnUpdateOfTheServerAsksNothing() async throws {
        let marfa = FakeLocalMarfa(status: .installed(try serverStatus()))
        let gate = Gate()
        let programs = thisMac(marfa: marfa)
        await programs.readThisMac(open: nil)
        marfa.set { $0.gate = gate }
        let stop = Task { await programs.stopMarfa() }
        try await reach { gate.arrivals == 1 }
        #expect(!programs.hasWorkToFinish)
        #expect(programs.quitQuestion == nil)
        gate.open()
        await stop.value
    }

    @Test func aQuitDuringARemovalAsksAboutIt() async throws {
        let marfa = FakeLocalMarfa(status: .installed(try serverStatus()))
        let gate = Gate()
        let programs = thisMac(marfa: marfa)
        await programs.readThisMac(open: nil)
        marfa.set { $0.gate = gate }
        let remove = Task { await programs.removeMarfa() }
        try await reach { gate.arrivals == 1 }
        #expect(programs.quitQuestion?.title == "Stop removing Marfa and quit?")
        gate.open()
        _ = await remove.value
    }
}

extension RowEnd {
    var buttons: [RowButton]? {
        if case .buttons(let buttons) = self { return buttons }
        return nil
    }
}
