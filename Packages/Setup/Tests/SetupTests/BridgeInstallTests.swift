import Foundation
import MarfaInstall
import TestSupport
import Testing

@testable import Setup

/// Has the connector host on this Mac install the Apple bridge, as turning the bridge on does when there is none.
@MainActor struct BridgeInstallTests {
    private static func failure(_ kind: InstallFailure.Kind, _ reason: String = "Why.") -> InstallFailure {
        InstallFailure(stage: .bridge, kind: kind, reason: reason)
    }

    private func install(_ programs: LocalPrograms) async -> BridgeFailure? {
        do throws(BridgeFailure) {
            try await programs.installBridge()
            return nil
        } catch {
            return error
        }
    }

    private func host(_ change: (inout FakeHost.State) -> Void = { _ in }) throws -> FakeHost {
        let host = FakeHost()
        let status = try hostStatus()
        host.set {
            $0.status = status
            change(&$0)
        }
        return host
    }

    @Test func aHostThatIsTooOldIsUpdatedFirst() async throws {
        let newer = try hostStatus(release: "0.4.3")
        let host = try host {
            $0.bridgeFailures = [Self.failure(.hostTooOld)]
            $0.updates = newer
        }
        let programs = thisMac(host: host)
        #expect(await install(programs) == nil)
        #expect(host.calls == ["install bridge", "update", "install bridge"])
        #expect(programs.connectorHost == .installed(newer))
    }

    @Test(arguments: [
        ("It did not start here.", BridgeFailure.hostNotUpdated("It did not start here.")),
        ("fetch failed: getaddrinfo ENOTFOUND github.com. Nothing was changed.", .noConnection),
    ])
    func aHostThatDoesNotUpdateInstallsNoBridge(reason: String, expected: BridgeFailure) async throws {
        let host = try host {
            $0.bridgeFailures = [Self.failure(.hostTooOld)]
            $0.updateFailure = Self.failure(.refused, reason)
        }
        let programs = thisMac(host: host)
        #expect(await install(programs) == expected)
        #expect(host.calls == ["install bridge", "update"])
        #expect(programs.connectorHost == .installed(try hostStatus()))
    }

    @Test(arguments: [
        (InstallFailure.Kind.refused, "fetch failed: getaddrinfo ENOTFOUND github.com.", BridgeFailure.noConnection),
        (.refused, "Another command is installing it.", .notInstalled("Another command is installing it.")),
        (.bridgeUnsupported, "Why.", .needsNewerMacOS),
        (.bridgePutBack, "Why.", .putBack),
        (.bridgeRefused, "Why.", .refused("Why.")),
    ])
    func whyItWasNotInstalledIsKept(kind: InstallFailure.Kind, reason: String, expected: BridgeFailure) async throws {
        let host = try host { $0.bridgeFailures = [Self.failure(kind, reason)] }
        #expect(await install(thisMac(host: host)) == expected)
        #expect(host.calls == ["install bridge"])
    }

    @Test func aHostTakenOffInTerminalIsNoLongerShown() async throws {
        let host = try host()
        let programs = thisMac(host: host)
        await programs.readThisMac(open: nil)
        host.set { $0.status = nil }
        #expect(await install(programs) == .noHost)
        #expect(!host.calls.contains("install bridge"))
        if case .installed = programs.connectorHost { Issue.record("The host is still shown.") }
    }

    /// A host that has a newer release of itself, with This Mac having read that it has.
    private func readyToUpdate(
        hasBridge: Bool, _ change: (inout FakeHost.State) -> Void = { _ in }
    ) async throws -> (FakeHost, LocalPrograms) {
        let ready = try hostUpdate(release: "0.4.2", newest: "0.4.3")
        let newer = try hostStatus(release: "0.4.3")
        let host = try host {
            $0.update = ready
            $0.updates = newer
            change(&$0)
        }
        let programs = thisMac(host: host, hasBridge: hasBridge)
        await programs.readThisMac(open: nil)
        return (host, programs)
    }

    @Test func updatingTheHostInstallsTheNewestBridgeToo() async throws {
        let (host, programs) = try await readyToUpdate(hasBridge: true)
        await programs.updateHost()
        #expect(host.calls.filter { $0 != "check" } == ["update", "install bridge"])
        #expect(!programs.hasWorkToFinish)
    }

    @Test func updatingTheHostOfAMacWithNoBridgeInstallsNone() async throws {
        let (host, programs) = try await readyToUpdate(hasBridge: false)
        await programs.updateHost()
        #expect(host.calls.filter { $0 != "check" } == ["update"])
    }

    @Test func aHostThatDidNotUpdateLeavesTheBridgeAlone() async throws {
        let (host, programs) = try await readyToUpdate(hasBridge: true) {
            $0.updateFailure = Self.failure(.refused)
        }
        await programs.updateHost()
        #expect(host.calls.filter { $0 != "check" } == ["update"])
    }

    @Test func aBridgeThatDoesNotUpdateLeavesTheHostUpdated() async throws {
        let (host, programs) = try await readyToUpdate(hasBridge: true) {
            $0.bridgeFailures = [Self.failure(.refused)]
        }
        await programs.updateHost()
        #expect(host.calls.contains("install bridge"))
        #expect(programs.connectorHost == .installed(try hostStatus(release: "0.4.3")))
        #expect(programs.hostProblem == nil)
    }

    @Test(.timeLimit(.minutes(1))) func aQuitAsksFirstThenStopsTheInstall() async throws {
        let gate = Gate()
        let host = try host { $0.gate = gate }
        let programs = thisMac(host: host)
        let installing = Task { await install(programs) }
        try await reach { gate.arrivals == 1 }
        #expect(programs.quitQuestion?.title == Words.quitBridgeInstallTitle.string)
        #expect(await install(programs) == .hostBusy)
        await programs.stopWork()
        #expect(await installing.value == .cancelled)
        #expect(!programs.hasWorkToFinish)
    }
}
