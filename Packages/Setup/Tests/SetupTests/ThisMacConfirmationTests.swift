import BrowserCore
import Foundation
import Marfa
import MarfaAPI
import MarfaTypes
import Network
import Synchronization
import TestSupport
import Testing

@testable import Setup

/// The Marfa makes a connector host only for an owner who signed in lately, so an install on this Mac can ask them to
/// confirm it's them first.
@MainActor @Suite(.timeLimit(.minutes(1))) struct ThisMacConfirmationTests {
    /// This Mac with no host, one that installs, and a Marfa that asks to confirm the owner `challenges` times.
    private func ready(
        challenges: Int = 1, confirmFailure: ControlFailure? = nil, forgetLimitAtQuit: Duration = .seconds(5)
    ) async -> (programs: LocalPrograms, host: FakeHost, control: FakeControl) {
        let host = FakeHost()
        host.set { $0.installs = try? hostStatus() }
        let control = FakeControl()
        control.set {
            $0.challenges = challenges
            $0.confirmFailure = confirmFailure
        }
        let programs = thisMac(host: host, forgetLimitAtQuit: forgetLimitAtQuit)
        await programs.readThisMac(open: control)
        return (programs, host, control)
    }

    @Test func theHostIsMadeOnceTheOwnerConfirmsItIsThem() async throws {
        let (programs, host, control) = await ready()
        await programs.installHost(on: control, named: "Mira’s Mac")
        #expect(programs.connectorHost == .installed(try hostStatus()))
        #expect(control.state.withLock { $0.confirms } == 1)
        #expect(control.state.withLock { $0.created } == ["Mira’s Mac"])
        #expect(host.calls == ["install"])
    }

    @Test(arguments: [
        (confirmationDeclined, "Not installed, because you didn’t confirm it’s you."),
        (
            confirmationWithAKey,
            "Not installed. This needs the app you signed in with, not a key. Sign in again to install it."
        ),
    ])
    func anUnconfirmedOwnerInstallsNothingAndCanTryAgain(failure: ControlFailure, words: String) async throws {
        let (programs, host, control) = await ready(challenges: 2, confirmFailure: failure)
        let page = context(control)
        await programs.installHost(on: control, named: "Mira’s Mac")
        let row = rows(programs, page).host
        #expect(row.line == RowLine(words: words, needsYou: true))
        #expect(row.end == .buttons([RowButton(action: .declineInstall), RowButton(action: .tryAgain)]))
        #expect(programs.hostLog(open: control.address) == nil, "Nothing went wrong that a log could say.")
        #expect(control.state.withLock { $0.created }.isEmpty)
        #expect(host.calls.isEmpty)

        control.set { $0.confirmFailure = nil }
        await programs.installHost(on: control, named: "Mira’s Mac")
        #expect(programs.connectorHost == .installed(try hostStatus()))
    }

    @Test func cancelAfterAnUnconfirmedInstallShowsTheHostAsNotInstalled() async {
        let (programs, _, control) = await ready(confirmFailure: confirmationDeclined)
        await programs.installHost(on: control, named: "Mira’s Mac")
        programs.declineHostInstall(open: control.address)
        #expect(programs.connectorHost == .notInstalled)
    }

    @Test func aMarfaThatAsksAgainAfterTheOwnerConfirmedIsNotAskedForever() async {
        let (programs, host, control) = await ready(challenges: 2)
        await programs.installHost(on: control, named: "Mira’s Mac")
        #expect(control.state.withLock { $0.confirms } == 1)
        #expect(
            rows(programs, context(control)).host.line
                == RowLine(words: "Not installed. Your Marfa still needs you to confirm it’s you.", needsYou: true))
        #expect(host.calls.isEmpty)
    }

    @Test func aConfirmationThatCannotReachTheMarfaIsAFailedInstallWhoseLogSaysWhy() async {
        let (programs, host, control) = await ready(confirmFailure: ControlFailure(reason: "The Marfa is offline."))
        await programs.installHost(on: control, named: "Mira’s Mac")
        #expect(
            programs.hostLog(open: control.address)
                == HostFailure(log: "Your Marfa didn’t make a host for this Mac: The Marfa is offline."))
        #expect(host.calls.isEmpty)
    }

    /// The sign-in stays open in the browser until the owner ends it, whatever the app does.
    @Test func aQuitWhileTheSignInShowsEndsTheInstallAndMakesNothingOnceItEnds() async throws {
        let (programs, host, control) = await ready()
        let signIn = Gate()
        control.set { $0.confirmGate = signIn }
        let install = Task { await programs.installHost(on: control, named: "Mira’s Mac") }
        try await reach { signIn.arrivals == 1 }
        #expect(programs.quitQuestion?.title == "Stop installing the connector host and quit?")

        await programs.stopWork()
        await install.value
        #expect(!programs.isWorkingOnHost)
        #expect(programs.connectorHost == .unconfirmed(.declined))

        signIn.open()
        await afterPendingTasks()
        #expect(control.state.withLock { $0.created }.isEmpty)
        #expect(host.calls.isEmpty)
    }

    /// The Marfa makes the host it was asked for, so the app has to hear which it is to have it forgotten.
    @Test(arguments: [0, 1])
    func aQuitWhileTheMarfaMakesTheHostHasItForgottenAndInstallsNothing(challenges: Int) async throws {
        let (programs, host, control) = await ready(challenges: challenges)
        let answer = Gate()
        control.set { $0.createGate = answer }
        let install = Task { await programs.installHost(on: control, named: "Mira’s Mac") }
        try await reach { answer.arrivals == 1 }

        let quit = Task { await programs.stopWork() }
        await afterPendingTasks()
        answer.open()
        await quit.value
        await install.value

        #expect(control.state.withLock { $0.created } == ["Mira’s Mac"])
        #expect(control.state.withLock { $0.forgotten } == ["host-1"])
        #expect(host.calls.isEmpty)
        #expect(programs.unfinishedHost == nil)
    }

    @Test func aQuitBeforeTheMarfaAsksForASignInShowsNoneAndMakesNothing() async throws {
        let (programs, host, control) = await ready()
        let answer = Gate()
        control.set { $0.challengeGate = answer }
        let install = Task { await programs.installHost(on: control, named: "Mira’s Mac") }
        try await reach { answer.arrivals == 1 }

        let quit = Task { await programs.stopWork() }
        await afterPendingTasks()
        answer.open()
        await quit.value
        await install.value

        #expect(control.state.withLock { $0.confirms } == 0)
        #expect(control.state.withLock { $0.created }.isEmpty)
        #expect(host.calls.isEmpty)
    }

    @Test func aQuitStopsWaitingForAMarfaThatNeverSaysItMadeTheHost() async throws {
        let (programs, host, control) = await ready(challenges: 0, forgetLimitAtQuit: .milliseconds(50))
        let answer = Gate()
        control.set { $0.createGate = answer }
        let install = Task { await programs.installHost(on: control, named: "Mira’s Mac") }
        try await reach { answer.arrivals == 1 }

        await programs.stopWork()
        await install.value

        #expect(!programs.isWorkingOnHost)
        #expect(host.calls.isEmpty)
        #expect(
            programs.hostLog(open: control.address)
                == HostFailure(
                    log: "Your Marfa didn’t say whether it made a host for this Mac. If Hosts lists one that isn’t "
                        + "linked, remove it."))
        answer.open()
    }

    @Test func aQuitBeforeTheCreateIsSentSaysNoHostWasMade() async throws {
        let (programs, host, control) = await ready(challenges: 0)
        let release = Gate()
        host.set { $0.releaseGate = release }
        let install = Task { await programs.installHost(on: control, named: "Mira’s Mac") }
        try await reach { release.arrivals == 1 }

        await programs.stopWork()
        await install.value

        #expect(control.state.withLock { $0.created }.isEmpty)
        #expect(host.calls.isEmpty)
        #expect(
            programs.hostLog(open: control.address)
                == HostFailure(
                    log: "Your Marfa didn’t make a host for this Mac: You stopped this before it finished."))
    }

    @Test(arguments: [
        (2, nil, "The connector host wasn’t installed. Your Marfa still needs you to confirm it’s you."),
        (
            1, confirmationDeclined,
            "The connector host wasn’t installed, because you didn’t confirm it’s you."
        ),
        (
            1, confirmationWithAKey,
            "The connector host wasn’t installed. This needs the app you signed in with, not a key. Sign in again to "
                + "install it."
        ),
    ])
    func aPluginsPageSaysWhyNoHostWasInstalledAndTriesAgain(
        challenges: Int, failure: ControlFailure?, words: String
    ) async {
        let (programs, _, control) = await ready(challenges: challenges, confirmFailure: failure)
        let mac = ThisMacHost(
            programs: programs, control: { control }, hostName: "Mira’s Mac", appName: "Marfa Browser")
        #expect(await mac.link(confirmingWith: nil) == nil)
        #expect(mac.state == .failed(ThisMacHostFailure(hasLog: false, canTryAgain: true)))
        #expect(mac.need(of: ThisMacPlugin(host: nil)) == ThisMacNeed(.whereItRuns, words: words))
        #expect(await mac.link(confirmingWith: nil) == "host-1")
    }
}

/// What This Mac asks of the Marfa open in the window, as it goes to the server.
@Suite(.timeLimit(.minutes(1))) struct ServerControlTests {
    private let instance = "0190b2f0-0000-7000-8000-000000000001"

    @Test func everyChangeNamesTheMarfaTheWindowOpened() async throws {
        let marfa = try await LoopbackMarfa.start(status: 409, code: "instance_changed")
        defer { marfa.stop() }
        let control = ServerControl(
            server: try Server(url: marfa.url, key: "mk_test"), address: marfa.url, instanceID: instance)
        let refused = ControlFailure(reason: "A different Marfa answers at this address. Nothing was changed.")

        await #expect(throws: refused) { try await control.createConnectorHost(named: "Mira’s Mac") }
        await #expect(throws: refused) { try await control.deleteConnectorHost(id: "host-1") }
        await #expect(throws: refused) { try await control.startUpdate() }
        await #expect(throws: refused) {
            try await control.changeConnectorSettings(["port": .remove], ofPlugin: "apple-notes")
        }

        #expect(
            marfa.requests.map(\.line) == [
                "POST /connector-hosts", "DELETE /connector-hosts/host-1", "POST /update",
                "PATCH /plugins/apple-notes/connector/settings",
            ])
        #expect(marfa.requests.allSatisfy { $0.instance == instance })
    }

    @Test(arguments: [(404, "connector_host_not_found", false), (403, "forbidden", nil)])
    func aMarfaLacksAHostOnlyWhenItSaysSo(status: Int, code: String, hasHost: Bool?) async throws {
        let marfa = try await LoopbackMarfa.start(status: status, code: code)
        defer { marfa.stop() }
        let control = ServerControl(
            server: try Server(url: marfa.url, key: "mk_test"), address: marfa.url, instanceID: instance)
        #expect(await (try? control.hasConnectorHost(id: "host-1")) == hasHost)
    }

    @Test func aMarfaThatWantsANewerSignInAsksToConfirmAndAKeyCannot() async throws {
        let marfa = try await LoopbackMarfa.start(status: 401, code: "insufficient_user_authentication")
        defer { marfa.stop() }
        let control = ServerControl(
            server: try Server(url: marfa.url, key: "mk_test"), address: marfa.url, instanceID: instance)
        let asked = await #expect(throws: ControlFailure.self) {
            try await control.createConnectorHost(named: "Mira’s Mac")
        }
        #expect(asked?.unconfirmed == .needed)
        let confirmed = await #expect(throws: ControlFailure.self) { try await control.confirmSignIn(using: nil) }
        #expect(confirmed?.unconfirmed == .keySignIn)
    }
}

/// A Marfa on the loopback address that refuses every request the same way and keeps what each one named.
private final class LoopbackMarfa: Sendable {
    struct Request: Sendable {
        /// The method and the path.
        let line: String
        /// The Marfa the request is meant for.
        let instance: String?
    }

    let url: URL
    private let listener: NWListener
    private let log: Log

    private final class Log: Sendable {
        let requests = Mutex<[Request]>([])
    }

    var requests: [Request] { log.requests.withLock { $0 } }

    private init(url: URL, listener: NWListener, log: Log) {
        self.url = url
        self.listener = listener
        self.log = log
    }

    static func start(status: Int, code: String) async throws -> LoopbackMarfa {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        let listener = try NWListener(using: parameters)
        let log = Log()
        let body = #"{"error":{"code":"\#(code)","message":"refused","details":{"max_age":900}}}"#
        let answer = """
            HTTP/1.1 \(status) Refused\r
            content-type: application/json\r
            www-authenticate: Bearer error="\(code)", max_age="900"\r
            x-marfa-contract: \(marfaContractVersion)\r
            content-length: \(body.utf8.count)\r
            connection: close\r
            \r
            \(body)
            """
        listener.newConnectionHandler = { connection in
            connection.start(queue: .global())
            connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 16) { data, _, _, _ in
                let lines = String(decoding: data ?? Data(), as: UTF8.self).components(separatedBy: "\r\n")
                let named = lines.first { $0.lowercased().hasPrefix("x-marfa-instance-id:") }
                let request = Request(
                    line: lines[0].split(separator: " ").prefix(2).joined(separator: " "),
                    instance: named?.split(separator: " ").last.map(String.init))
                log.requests.withLock { $0.append(request) }
                connection.send(content: Data(answer.utf8), completion: .contentProcessed { _ in connection.cancel() })
            }
        }
        let port = await withCheckedContinuation { (continuation: CheckedContinuation<UInt16?, Never>) in
            listener.stateUpdateHandler = { state in
                switch state {
                case .ready: continuation.resume(returning: listener.port?.rawValue)
                case .failed: continuation.resume(returning: nil)
                default: return
                }
                listener.stateUpdateHandler = nil
            }
            listener.start(queue: .global())
        }
        let url = try #require(port.flatMap { URL(string: "http://127.0.0.1:\($0)") })
        return LoopbackMarfa(url: url, listener: listener, log: log)
    }

    func stop() { listener.cancel() }
}
