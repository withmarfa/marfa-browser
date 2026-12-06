import AuthenticationServices
import BrowserCore
import Foundation
import Marfa
import Observation
import SwiftUI

/// One Marfa: the sign-in to it and the working copy of it.
///
/// An app makes a connection for each Marfa it shows and passes it down to what needs it. A connection holds no global
/// state and shares nothing with another, so an app can show one Marfa now and several later.
@MainActor
@Observable
public final class Connection {
    /// What the app is told about the Marfa it opened.
    public struct Instance: Sendable, Hashable {
        /// The instance ID, which names the working copy's folder.
        public let id: String
        public let name: String
        public let address: URL
    }

    /// Where a connection stands.
    public enum State: Sendable {
        /// Nothing has been tried.
        case idle
        /// The Marfa wants the person to sign in.
        case needsSignIn
        /// Signing in, or opening the copy.
        case connecting
        /// The copy is open.
        case open(Instance, WorkingCopy)
        /// The attempt failed; the text says why, for the person to read.
        case failed(String)
    }

    /// The calls that reach a Marfa and the disk, which a test replaces.
    public struct Services: Sendable {
        public var describe: @Sendable (Server) async throws -> InstanceDescription
        public var openCopy: @Sendable (_ store: URL, _ server: Server) async throws -> WorkingCopy
        /// What sends the writes of a copy.
        public var keeper: @Sendable (WorkingCopy) -> any CopyKeeping
        /// Sets the budget of the copy's cache of fetched files.
        public var setBudget: @Sendable (WorkingCopy, FileBudget) async throws -> Void
        /// The copy's queue, as a sign-out reads and empties it.
        public var queue: @Sendable (WorkingCopy) -> any QueueEditing

        public init(
            describe: @escaping @Sendable (Server) async throws -> InstanceDescription,
            openCopy: @escaping @Sendable (URL, Server) async throws -> WorkingCopy,
            keeper: @escaping @Sendable (WorkingCopy) -> any CopyKeeping = { PackageCopyKeeper(copy: $0) },
            setBudget: @escaping @Sendable (WorkingCopy, FileBudget) async throws -> Void = { copy, budget in
                _ = try await copy.blobs.setBudget(budget)
            },
            queue: @escaping @Sendable (WorkingCopy) -> any QueueEditing = { $0.queue }
        ) {
            self.describe = describe
            self.openCopy = openCopy
            self.keeper = keeper
            self.setBudget = setBudget
            self.queue = queue
        }

        public static let live = Services(
            describe: { try await $0.instanceDescription() },
            openCopy: { store, server in try await WorkingCopy.open(store: store, server: server) })
    }

    public let address: URL
    public private(set) var state: State = .idle
    /// The Marfa and the copy that are open, or `nil` while none is.
    ///
    /// It reads ``state``, so a view that reads it draws again when the copy opens, closes or is replaced.
    public var opened: (instance: Instance, copy: WorkingCopy)? {
        if case .open(let instance, let copy) = state { (instance, copy) } else { nil }
    }
    /// The server the open copy talks to, for the calls that need the Marfa itself, such as an owner's pages. `nil`
    /// while no copy is open.
    public private(set) var server: Server?
    /// Which of the owner's permissions the sign-in holds.
    ///
    /// Unknown for a key.
    public private(set) var permissions = OwnerPermissions.unknown

    private let method: SignInMethod
    private let stores: StoreLocation
    private let services: Services
    /// How much the copy's cache of fetched files may hold, set each time the copy opens; `nil` leaves the copy's own.
    private var fileCacheLimit: FileCacheLimit?
    private var kept: Authorization?
    private var verifying: Task<Void, Never>?

    /// - Parameter fileCacheLimit: How much the copy's cache of fetched files may hold. `nil` leaves the budget the copy
    ///   has.
    public init(
        address: URL, method: SignInMethod, stores: StoreLocation, services: Services = .live,
        fileCacheLimit: FileCacheLimit? = nil
    ) {
        self.address = address
        self.method = method
        self.stores = stores
        self.services = services
        self.fileCacheLimit = fileCacheLimit
    }

    /// A connection to the Marfa that `MARFA_API_URL` and `MARFA_API_KEY` name, or `nil` when neither is set.
    ///
    /// It signs in with the key and so reaches no keychain. One variable without the other throws.
    public static func fromEnvironment(
        _ environment: [String: String] = ProcessInfo.processInfo.environment, stores: StoreLocation,
        services: Services = .live, fileCacheLimit: FileCacheLimit? = nil
    ) throws(Server.EnvironmentError) -> Connection? {
        guard let server = try Server.fromEnvironment(environment) else { return nil }
        return Connection(
            address: server.url, method: .key(server.key), stores: stores, services: services,
            fileCacheLimit: fileCacheLimit)
    }

    /// Opens the copy with the sign-in already kept, or says the person has to sign in.
    ///
    /// For a Marfa the app has opened before, the copy opens at once and the Marfa is asked who it is afterwards, so the
    /// app works offline. The first time, it waits for the Marfa.
    public func open() async {
        guard !isConnecting else { return }
        if case .open = state { return }
        state = .connecting
        do {
            switch method {
            case .key(let key):
                permissions = .unknown
                try await openCopy(with: try Server(url: address, key: key))
            case .browser:
                guard let credential = try authorization()?.credential() else {
                    state = .needsSignIn
                    return
                }
                permissions = OwnerPermissions(credential: credential)
                try await openCopy(with: try Server(url: address, credential: credential))
            }
        } catch {
            fail(error)
        }
    }

    /// Signs in through the browser, then opens the copy.
    ///
    /// A key connection has nothing to sign in to.
    public func signIn(using session: WebAuthenticationSession) async {
        await signIn { authorization in try await authorization.signIn(using: session) }
    }

    func signIn(performing signIn: (Authorization) async throws -> Credential) async {
        guard !isConnecting, let authorization = try? authorization() else { return }
        state = .connecting
        do {
            let credential = try await signIn(authorization)
            permissions = OwnerPermissions(credential: credential)
            try await openCopy(with: try Server(url: address, credential: credential))
        } catch SignInError.canceled {
            state = .needsSignIn
        } catch {
            fail(error)
        }
    }

    /// Ends the sign-in, so the person has to sign in again, and drops no text or write without telling the person.
    ///
    /// It asks every text field to save, then reads the writes the Marfa has not taken and, if there are any it has not
    /// asked about, asks `decide` what to do: send them, keep them in the copy, discard what
    /// ``SignOutQuestion/discards`` names, or stay signed in. After a send it reads the queue again and asks again about
    /// any write the person was not told would stay as it now stands. After a discard it reads the queue again before
    /// any text field saves, and asks again when a write is left that the person was not told would stay as it now
    /// stands, or when the queue holds the Marfa's answer to a write the person chose to discard. It saves the text
    /// fields once more just before it closes the copy, so text typed while the person chose is kept. A field that
    /// cannot keep its text stops the sign-out.
    ///
    /// After Keep on This Mac or a discard it also reads the queue again, and asks again when the Marfa took a write
    /// the person chose to keep while they chose, such as one a send the browser window started carried.
    ///
    /// What the person is told is what the queue holds at that read. The copy can send a write that a discard freed,
    /// such as one that waited on a create whose earlier send reached the Marfa, before that read. A write the Marfa
    /// took is told about only while the queue still holds its answer: a document that saved the write clears the
    /// answer once it sees it, and the write then counts as discarded, or is not mentioned if the person chose to keep
    /// it. A write that a send already under way carries after the last read, up to the moment the copy closes, is
    /// still counted in ``SignOutResult/signedOut(kept:discarded:)``'s `kept`, although the Marfa has it.
    ///
    /// - Parameters:
    ///   - text: Every text field that writes Marfa data.
    ///   - decide: Called with the writes the Marfa has not taken, and again with those left after a send, a discard, or
    ///     a keep the Marfa took a write of.
    public func signOut(
        flushing text: UnsavedText, deciding decide: @MainActor (_ question: SignOutQuestion) async -> UnsentChoice
    ) async -> SignOutResult {
        var leftInCopy = 0
        var discarded = 0
        /// The writes the person agreed to leave in the copy, each as it stood when they agreed.
        var agreed: [String: HeldWrite.Standing] = [:]
        reading: while true {
            let report = await text.flushAll()
            guard report.canProceed else { return .stayedSignedIn(.textNotKept(report)) }
            guard case .open(_, let copy) = state else { break }
            let queue = services.queue(copy)
            do {
                let unsent = HeldWrite.unsent(in: try await queue.all())
                leftInCopy = unsent.count
                guard unsent.contains(where: { agreed[$0.id] != $0.standing }) else { break }
                var question = SignOutQuestion(writes: unsent)
                while true {
                    switch await decide(question) {
                    case .stay:
                        return .stayedSignedIn(.chose)
                    case .sendFirst:
                        await services.keeper(copy).sendWrites()
                        continue reading
                    case .keepCopy, .signOut:
                        agreed = Self.standings(of: question.writes)
                        let after = try await queue.all()
                        let sentWhileKept = Self.taken(of: question.writes, in: after)
                        guard sentWhileKept > 0 else { continue reading }
                        question = SignOutQuestion(writes: HeldWrite.unsent(in: after), sentWhileKept: sentWhileKept)
                    case .discard:
                        let taking = question.discards
                        let taken = try await Self.discard(taking, in: queue)
                        discarded += taken
                        let after = try await queue.all()
                        let left = HeldWrite.unsent(in: after)
                        let takingIDs = Set(taking.map(\.id))
                        let kept = question.writes.filter { !takingIDs.contains($0.id) }
                        agreed = Self.standings(of: kept)
                        let sentInstead = Self.taken(of: taking, in: after)
                        let sentWhileKept = Self.taken(of: kept, in: after)
                        guard
                            taken == 0 || sentInstead > 0 || sentWhileKept > 0
                                || left.contains(where: { agreed[$0.id] != $0.standing })
                        else { continue reading }
                        question = SignOutQuestion(
                            writes: left, retry: taken == 0 ? .nothingDiscarded : .changed, sentInstead: sentInstead,
                            sentWhileKept: sentWhileKept)
                    }
                }
            } catch {
                return .stayedSignedIn(.failed(Self.reason(for: error)))
            }
        }
        await closeCopy()
        state = .connecting
        do {
            _ = try await authorization()?.signOut()
            permissions = .unknown
            state = self.kept == nil ? .idle : .needsSignIn
            return .signedOut(kept: leftInCopy, discarded: discarded)
        } catch {
            fail(error)
            return .stayedSignedIn(.failed(Self.reason(for: error)))
        }
    }

    /// Each of `writes` as it stands now, by ID.
    private static func standings(of writes: [HeldWrite]) -> [String: HeldWrite.Standing] {
        Dictionary(writes.map { ($0.id, $0.standing) }, uniquingKeysWith: { first, _ in first })
    }

    /// How many of `writes` the Marfa took, as far as `queue` still holds its answer.
    private static func taken(of writes: [HeldWrite], in queue: [QueuedWrite]) -> Int {
        let ids = Set(writes.map(\.id))
        return queue.count { ids.contains($0.id) && !HeldWrite.isUnsent($0) }
    }

    /// Takes out `writes`, and answers how many writes left the queue.
    ///
    /// Each write the copy set aside is withdrawn, which refuses the writes waiting on it; then every refused one is
    /// discarded. A withdraw that takes nothing is tried once more, since the copy answers nothing when it changed while
    /// it read. A row write leaves with its whole batch, so a write already gone counts as taken. A withdrawn create whose
    /// earlier send reached the Marfa leaves the queue as accepted, and the writes that waited on it go on, so the caller
    /// reads the queue again rather than trusting `writes`.
    private static func discard(_ writes: [HeldWrite], in queue: any QueueEditing) async throws -> Int {
        let targets = Set(writes.map(\.id))
        var gone = Set<String>()
        for write in writes where write.own == .held && !gone.contains(write.id) {
            guard var withdrawn = try await absentAsGone(write.id, { try await queue.withdraw(write.id) }) else {
                gone.insert(write.id)
                continue
            }
            if withdrawn.isEmpty {
                withdrawn = try await absentAsGone(write.id, { try await queue.withdraw(write.id) }) ?? [write.id]
            }
            gone.formUnion(withdrawn)
        }
        var progressed = true
        while progressed {
            progressed = false
            for write in try await queue.all() where targets.contains(write.id) && !gone.contains(write.id) {
                guard case .refused? = write.verdict else { continue }
                guard try await absentAsGone(write.id, { try await queue.discard(write.id) }) ?? true else { continue }
                gone.insert(write.id)
                progressed = true
            }
        }
        return gone.count
    }

    /// The result of `call` on the write `id`, or `nil` when the queue no longer holds that write.
    private static func absentAsGone<Result>(
        _ id: String, _ call: () async throws -> Result
    ) async throws -> Result? {
        do {
            return try await call()
        } catch MarfaError.notFound(code: "queued_write_not_found", _, _) {
            return nil
        }
    }

    /// Sets how much the copy's cache of fetched files may hold: on the open copy now, which trims it at once, and each
    /// time the copy opens. `nil` leaves the budget the copy has.
    ///
    /// A limit set while the copy opens is set once it opens.
    public func setFileCacheLimit(_ limit: FileCacheLimit?) async {
        fileCacheLimit = limit
        guard case .open(_, let copy) = state else { return }
        await applyFileCacheLimit(to: copy)
    }

    /// Closes the copy and leaves the sign-in as it is.
    public func close() async {
        await closeCopy()
        state = .idle
    }

    /// Waits for the check of the Marfa's identity that follows an open from what the app remembers.
    func settled() async {
        await verifying?.value
    }

    private var isConnecting: Bool {
        if case .connecting = state { true } else { false }
    }

    /// The sign-in for a browser connection, made once; `nil` for a key.
    private func authorization() throws(SignInError) -> Authorization? {
        if let kept { return kept }
        guard case .browser(let client, let keychain, let service) = method else { return nil }
        let made = try Authorization(server: address, client: client, keychain: keychain, service: service)
        kept = made
        return made
    }

    private func fail(_ error: any Error) {
        if let error = error as? SignInError, error == .notSignedIn {
            state = .needsSignIn
        } else {
            state = .failed(Self.reason(for: error))
        }
    }

    /// The words to show the person for `error`: the package's own for its errors, which a bare `localizedDescription`
    /// would hide behind a generic phrase.
    public nonisolated static func reason(for error: any Error) -> String {
        if let error = error as? any LocalizedError, let text = error.errorDescription { return text }
        switch error {
        case let error as SignInError: return error.description
        case let error as Server.EnvironmentError: return error.description
        case let error as Server.AddressError: return error.description
        case let error as StoreLocation.Failure: return error.description
        default: break
        }
        return error.localizedDescription
    }

    private func closeCopy() async {
        verifying?.cancel()
        verifying = nil
        server = nil
        if case .open(_, let copy) = state { await copy.close() }
    }

    private func openCopy(with server: Server) async throws {
        defer { if case .open = state { self.server = server } }
        if let remembered = stores.knownInstance(at: address) {
            let copy = try await services.openCopy(try stores.store(forInstance: remembered.id), server)
            await applyFileCacheLimit(to: copy)
            state = .open(Instance(id: remembered.id, name: remembered.name, address: address), copy)
            verify(copy, with: server, against: remembered)
            return
        }
        let description: InstanceDescription
        do {
            description = try await services.describe(server)
        } catch {
            let host = address.host() ?? address.absoluteString
            throw FirstOpenFailure(host: host, reason: Self.reason(for: error))
        }
        let store = try stores.store(forInstance: description.instanceId)
        let copy = try await services.openCopy(store, server)
        await applyFileCacheLimit(to: copy)
        try? stores.remember(.init(id: description.instanceId, name: description.name), at: address)
        state = .open(Instance(id: description.instanceId, name: description.name, address: address), copy)
    }

    /// Sets the cache budget the person chose, and sets it again while the choice changes before the copy answers, so
    /// a limit chosen while the copy opens, or while an earlier limit is set, is the one the copy is left with.
    ///
    /// A copy that cannot take it keeps the budget it has, and opens anyway.
    private func applyFileCacheLimit(to copy: WorkingCopy) async {
        var applied: FileCacheLimit?
        while let limit = fileCacheLimit, limit != applied {
            let budget = limit.bytes.map { FileBudget.bytes(bytes: UInt64(clamping: $0)) } ?? .keepAll
            try? await services.setBudget(copy, budget)
            applied = limit
        }
    }

    /// Asks the Marfa who it is, and closes the copy if it is not the one the app remembers at this address.
    private func verify(_ copy: WorkingCopy, with server: Server, against remembered: StoreLocation.KnownInstance) {
        let describe = services.describe
        verifying = Task { [weak self] in
            guard let description = try? await describe(server), !Task.isCancelled else { return }
            await self?.finishVerifying(copy, remembered: remembered, description: description)
        }
    }

    private func finishVerifying(
        _ copy: WorkingCopy, remembered: StoreLocation.KnownInstance, description: InstanceDescription
    ) async {
        guard case .open(let instance, let current) = state, current === copy else { return }
        if description.instanceId != remembered.id {
            try? stores.forget(address: address)
            server = nil
            let host = address.host() ?? address.absoluteString
            state = .failed(
                "\(host) is now a different Marfa from the one the app opened before, so its copy was closed. "
                    + "Try again to open the Marfa that is there now.")
            await copy.close()
        } else if description.name != remembered.name {
            try? stores.remember(.init(id: remembered.id, name: description.name), at: address)
            state = .open(Instance(id: instance.id, name: description.name, address: address), copy)
        }
    }
}

/// The first open of a Marfa needs the Marfa to answer, and it did not.
private struct FirstOpenFailure: LocalizedError {
    let host: String
    let reason: String

    var errorDescription: String? {
        "The app has not opened \(host) before, so it needs to reach it first. \(reason)"
    }
}
