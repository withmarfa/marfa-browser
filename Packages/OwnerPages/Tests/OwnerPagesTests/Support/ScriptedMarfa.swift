import Foundation
import Marfa
import MarfaAPI
import MarfaTypes
import Network
import Synchronization
import Testing

/// A Marfa on the loopback address that answers each request from a script and keeps what it was sent, so a model's calls
/// go through the real transport and the typed calls decode real answers.
final class ScriptedMarfa: Sendable {
    struct Request: Sendable {
        let method: String
        let path: String
        let query: String
        let headers: [String: String]
        let body: Data

        var text: String { String(decoding: body, as: UTF8.self) }

        /// The body as JSON, or `nil` when there is none.
        var json: [String: Any]? { (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] }
    }

    struct Reply: Sendable {
        let status: Int
        let body: String
        let headers: [String: String]
        /// The body as bytes, which a reply that is not text sets, in place of `body`.
        var bytes: Data?

        static func ok(_ body: String) -> Reply { Reply(status: 200, body: body, headers: [:]) }

        static func status(_ status: Int, _ body: String) -> Reply { Reply(status: status, body: body, headers: [:]) }

        /// An answer that is bytes, such as an archive.
        static func file(_ bytes: Data) -> Reply { Reply(status: 200, body: "", headers: [:], bytes: bytes) }

        /// A refusal in the Marfa's shape.
        static func refusal(
            _ status: Int, _ code: String, _ message: String = "refused", details: String? = nil
        ) -> Reply {
            let detail = details.map { ",\"details\":\($0)" } ?? ""
            return Reply(
                status: status, body: "{\"error\":{\"code\":\"\(code)\",\"message\":\"\(message)\"\(detail)}}",
                headers: [:])
        }

        /// The connection goes before the answer, though the Marfa did what it was asked.
        static let lost = Reply(status: 0, body: "", headers: [:])

        /// The Marfa asking for a sign-in from the last 15 minutes before it does the act.
        static let recentSignInNeeded = Reply(
            status: 401,
            body:
                #"{"error":{"code":"insufficient_user_authentication","message":"sign in again","details":{"max_age":900}}}"#,
            headers: ["www-authenticate": #"Bearer error="insufficient_user_authentication", max_age="900""#])
    }

    typealias Handler = @Sendable (Request) -> Reply

    private let listener: NWListener
    private let connections = Mutex<[NWConnection]>([])
    private let log = Mutex<[Request]>([])
    let url: URL

    private init(listener: NWListener, url: URL) {
        self.listener = listener
        self.url = url
    }

    /// Every request received, in order.
    var requests: [Request] { log.withLock { $0 } }

    /// The requests that changed something.
    var writes: [Request] { requests.filter { $0.method != "GET" } }

    func requests(to path: String) -> [Request] { requests.filter { $0.path == path } }

    /// A server signed in with a key, as a key reaches the Marfa.
    func server(key: String = "mk_test") throws -> Server {
        try Server(url: url, key: key)
    }

    /// The address of a Marfa that was there and has gone, so a call fails as offline.
    ///
    /// Port 1 on the loopback address: every scripted Marfa listens on a port the system picks from its ephemeral range,
    /// so none can be there, and a call is refused at once. A stopped scripted Marfa's port would not do: tests run in
    /// parallel, and another one can be given that port and answer.
    static func gone() throws -> URL {
        try #require(URL(string: "http://127.0.0.1:1"))
    }

    static func start(handler: @escaping Handler) async throws -> ScriptedMarfa {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        let listener = try NWListener(using: parameters)
        let box = Box()
        listener.newConnectionHandler = { connection in
            guard let scripted = box.value else { return connection.cancel() }
            scripted.connections.withLock { $0.append(connection) }
            connection.start(queue: .global())
            scripted.read(connection, Data(), handler)
        }
        let port = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<UInt16, Error>) in
            listener.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    listener.stateUpdateHandler = nil
                    continuation.resume(returning: listener.port?.rawValue ?? 0)
                case .failed(let error):
                    listener.stateUpdateHandler = nil
                    continuation.resume(throwing: error)
                default: break
                }
            }
            listener.start(queue: .global())
        }
        let url = try #require(URL(string: "http://127.0.0.1:\(port)"))
        let scripted = ScriptedMarfa(listener: listener, url: url)
        box.value = scripted
        return scripted
    }

    func stop() {
        listener.cancel()
        for connection in connections.withLock({ $0 }) { connection.cancel() }
    }

    /// Stops listening and returns once the port is closed, so a call that follows is refused.
    ///
    /// Until the listener reports it is cancelled it still takes new connections and answers them, so a test that calls
    /// a stopped Marfa to see it offline waits for this first.
    func stopped() async {
        let listener = listener
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            listener.stateUpdateHandler = { state in
                guard case .cancelled = state else { return }
                listener.stateUpdateHandler = nil
                continuation.resume()
            }
            stop()
        }
    }

    private final class Box: @unchecked Sendable {
        private let held = Mutex<ScriptedMarfa?>(nil)
        var value: ScriptedMarfa? {
            get { held.withLock { $0 } }
            set { held.withLock { $0 = newValue } }
        }
    }

    // A request's body can arrive after its head, so reading goes on until the head and all of its body are in.
    private func read(_ connection: NWConnection, _ received: Data, _ handler: @escaping Handler) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 16) { [self] data, _, _, _ in
            let received = received + (data ?? Data())
            let text = String(decoding: received, as: UTF8.self)
            if data != nil {
                guard let end = text.range(of: "\r\n\r\n") else { return read(connection, received, handler) }
                let head = text[..<end.lowerBound]
                let length =
                    head.lowercased().components(separatedBy: "content-length:").dropFirst().first.flatMap {
                        Int($0.components(separatedBy: "\r\n")[0].trimmingCharacters(in: .whitespaces))
                    } ?? 0
                if received.count < text[..<end.upperBound].utf8.count + length {
                    return read(connection, received, handler)
                }
            }
            guard let end = text.range(of: "\r\n\r\n") else { return connection.cancel() }
            let lines = text[..<end.lowerBound].components(separatedBy: "\r\n")
            let first = lines[0].split(separator: " ")
            let target = first.dropFirst().first.map(String.init) ?? "/"
            let parts = target.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
            var headers: [String: String] = [:]
            for line in lines.dropFirst() {
                guard let colon = line.firstIndex(of: ":") else { continue }
                headers[line[..<colon].lowercased()] = line[line.index(after: colon)...]
                    .trimmingCharacters(in: .whitespaces)
            }
            let headSize = text[..<end.upperBound].utf8.count
            let request = Request(
                method: first.first.map(String.init) ?? "",
                path: String(parts.first ?? "").removingPercentEncoding ?? String(parts.first ?? ""),
                query: parts.count > 1 ? String(parts[1]) : "", headers: headers,
                body: received.dropFirst(headSize))
            log.withLock { $0.append(request) }
            let reply = handler(request)
            guard reply.status > 0 else { return connection.cancel() }
            var head = "HTTP/1.1 \(reply.status) Answered\r\ncontent-type: application/json\r\n"
            head += "x-marfa-contract: \(marfaContractVersion)\r\n"
            for (name, value) in reply.headers { head += "\(name): \(value)\r\n" }
            let body = reply.bytes ?? Data(reply.body.utf8)
            head += "content-length: \(body.count)\r\nconnection: close\r\n\r\n"
            connection.send(content: Data(head.utf8) + body, completion: .contentProcessed { _ in connection.cancel() })
        }
    }
}
