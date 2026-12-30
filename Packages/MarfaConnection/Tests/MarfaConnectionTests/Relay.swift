import Foundation
import Network
import Synchronization

/// Carries one connection's traffic to a test Marfa, so a test can take the Marfa away from that connection alone and
/// give it back.
final class Relay: Sendable {
    let url: URL
    private let listener: NWListener
    private let state = Mutex<(isCut: Bool, open: [NWConnection])>((false, []))

    /// - Parameter marfa: A Marfa reached over plain HTTP at a port the address names.
    static func start(to marfa: URL) async throws -> Relay {
        guard let host = marfa.host(), let port = marfa.port, let port = NWEndpoint.Port("\(port)") else {
            throw URLError(.badURL)
        }
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        let listener = try NWListener(using: parameters)
        let (states, state) = AsyncStream.makeStream(of: NWListener.State.self)
        listener.stateUpdateHandler = { state.yield($0) }
        listener.newConnectionHandler = { $0.forceCancel() }
        listener.start(queue: .global())
        for await state in states {
            if case .failed(let error) = state { throw error }
            if state == .ready { break }
        }
        guard let own = listener.port, let url = URL(string: "http://127.0.0.1:\(own)") else {
            throw URLError(.badURL)
        }
        let relay = Relay(url: url, listener: listener)
        listener.newConnectionHandler = { [weak relay] inbound in
            relay?.admit(inbound, to: NWConnection(host: NWEndpoint.Host(host), port: port, using: .tcp))
        }
        return relay
    }

    private init(url: URL, listener: NWListener) {
        self.url = url
        self.listener = listener
    }

    /// Closes every open connection and refuses new ones until ``mend()``.
    func cut() {
        let open = state.withLock { state in
            defer { state = (true, []) }
            return state.open
        }
        for connection in open { connection.forceCancel() }
    }

    func mend() {
        state.withLock { $0.isCut = false }
    }

    func stop() {
        cut()
        listener.cancel()
    }

    private func admit(_ inbound: NWConnection, to outbound: NWConnection) {
        let isAdmitted = state.withLock { state in
            if !state.isCut { state.open += [inbound, outbound] }
            return !state.isCut
        }
        guard isAdmitted else { return inbound.forceCancel() }
        inbound.start(queue: .global())
        outbound.start(queue: .global())
        Self.pump(from: inbound, to: outbound)
        Self.pump(from: outbound, to: inbound)
    }

    private static func pump(from source: NWConnection, to sink: NWConnection) {
        source.receive(minimumIncompleteLength: 1, maximumLength: 1 << 16) { data, _, isComplete, error in
            sink.send(content: data, completion: .idempotent)
            if isComplete || error != nil {
                sink.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .idempotent)
            } else {
                pump(from: source, to: sink)
            }
        }
    }
}
