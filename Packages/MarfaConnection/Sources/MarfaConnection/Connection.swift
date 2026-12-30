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
        /// The copy is open, and the driver keeps it in step with the Marfa.
        case open(Instance, CopyDriver)
        /// The attempt failed; the text says why, for the person to read.
        case failed(String)
    }

    /// The calls that reach a Marfa and the disk, which a test replaces.
    public struct Services: Sendable {
        public var describe: @Sendable (Server) async throws -> InstanceDescription
        public var openCopy: @Sendable (_ store: URL, _ server: Server) async throws -> WorkingCopy
        /// Sets the budget of the copy's cache of fetched files.
        public var setBudget: @Sendable (WorkingCopy, FileBudget) async throws -> Void
        /// Ends a sign-in at the Marfa and in the keychain, and says whether the Marfa confirmed it.
        public var endSignIn: @Sendable (Authorization) async throws -> SignOutOutcome
        /// Gives the open copy's driver a new sign-in.
        public var useServer: @Sendable (CopyDriver, Server) async throws -> Void
        /// Downloads everything the open copy holds again.
        public var downloadAgain: @Sendable (CopyDriver) async throws -> Void
        /// Empties the open copy and downloads everything from the start, which keeps every change not sent.
        public var startOver: @Sendable (CopyDriver) async throws -> Void

        public init(
            describe: @escaping @Sendable (Server) async throws -> InstanceDescription,
            openCopy: @escaping @Sendable (URL, Server) async throws -> WorkingCopy,
            setBudget: @escaping @Sendable (WorkingCopy, FileBudget) async throws -> Void = { copy, budget in
                _ = try await copy.blobs.setBudget(budget)
            },
            endSignIn: @escaping @Sendable (Authorization) async throws -> SignOutOutcome = { try await $0.signOut() },
            useServer: @escaping @Sendable (CopyDriver, Server) async throws -> Void = { try await $0.use($1) },
            downloadAgain: @escaping @Sendable (CopyDriver) async throws -> Void = { try await $0.downloadAgain() },
            startOver: @escaping @Sendable (CopyDriver) async throws -> Void = { try await $0.hydrate($0.hydration) }
        ) {
            self.describe = describe
            self.openCopy = openCopy
            self.setBudget = setBudget
            self.endSignIn = endSignIn
            self.useServer = useServer
            self.downloadAgain = downloadAgain
            self.startOver = startOver
        }

        public static let live = Services(
            describe: { try await $0.instanceDescription() },
            openCopy: { store, server in try await WorkingCopy.open(store: store, server: server) })
    }

    public let address: URL
    public private(set) var state: State = .idle
    /// The Marfa that is open, its copy, and the driver that keeps the copy in step and takes every write, or `nil`
    /// while none is.
    ///
    /// It reads ``state``, so a view that reads it draws again when the copy opens, closes or is replaced.
    public var opened: (instance: Instance, copy: WorkingCopy, driver: CopyDriver)? {
        if case .open(let instance, let driver) = state { (instance, driver.copy, driver) } else { nil }
    }
    /// The store file of the open copy, or `nil` while none is open.
    public var openedStore: URL? {
        opened.flatMap { try? stores.store(forInstance: $0.instance.id) }
    }
    /// The server the open copy talks to, for the calls that need the Marfa itself, such as an owner's pages. `nil`
    /// while no copy is open.
    public private(set) var server: Server?
    /// Which of the owner's permissions the sign-in holds.
    ///
    /// Unknown for a key.
    public private(set) var permissions = OwnerPermissions.unknown
    /// The OAuth client of the browser sign-in the Marfa is reached with, which records the Marfa makes carry as their
    /// maker. `nil` for a key, which has no client.
    public private(set) var clientID: String?
    /// The release the open Marfa runs, or `nil` until it has said.
    public private(set) var version: String?
    /// Whether Allow More is under way, from when its browser opens until the copy has the new sign-in.
    public private(set) var isAllowingMore = false
    /// Whether a sign-out is under way.
    public private(set) var isSigningOut = false
    /// How the download ``downloadAgain(registering:)`` started stands.
    var download: DownloadAgain { copyDownload.state }
    /// Whether the connection signs in with a key rather than through the browser.
    public var usesKey: Bool {
        if case .key = method { true } else { false }
    }

    private let method: SignInMethod
    private let stores: StoreLocation
    private let services: Services
    /// How much the copy's cache of fetched files may hold, set each time the copy opens; `nil` leaves the copy's own.
    private var fileCacheLimit: FileCacheLimit?
    private var kept: Authorization?
    private var verifying: Task<Void, Never>?
    private let copyDownload = CopyDownload()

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
                clientID = nil
                try await openCopy(with: try Server(url: address, key: key))
            case .browser:
                guard let credential = try authorization()?.credential() else {
                    state = .needsSignIn
                    return
                }
                permissions = OwnerPermissions(credential: credential)
                clientID = credential.clientID
                try await openCopy(with: try Server(url: address, credential: credential))
            }
        } catch {
            fail(error)
        }
    }

    /// How a sign-in through the browser ended.
    public enum SignInResult: Sendable, Hashable {
        /// The copy is open: the owner allowed the app, or the copy was open already and no sign-in started.
        case opened
        /// The browser was closed, or the sign-in was canceled, before the owner answered.
        case canceled
        /// The owner chose Don't Allow.
        case denied
        /// Another sign-in or open is under way, or a key connection has nothing to sign in to, so nothing happened.
        case busy
        /// The sign-in or the open failed, for the reason given.
        case failed(String)
    }

    /// Signs in through the browser, then opens the copy.
    ///
    /// A key connection has nothing to sign in to, and an open copy starts no sign-in.
    @discardableResult
    public func signIn(using session: WebAuthenticationSession) async -> SignInResult {
        await signIn { authorization in try await authorization.signIn(using: session) }
    }

    /// Signs in through a new Marfa's one-time setup link, so the person chooses the owner and allows the app in one
    /// visit to the browser, then opens the copy.
    ///
    /// The link must be at this connection's address.
    @discardableResult
    public func signIn(throughSetupLink link: URL, using session: WebAuthenticationSession) async -> SignInResult {
        await signIn { authorization in try await authorization.signIn(throughSetupLink: link, using: session) }
    }

    func signIn(performing signIn: (Authorization) async throws -> Credential) async -> SignInResult {
        if opened != nil { return .opened }
        guard !isConnecting, let authorization = try? authorization() else { return .busy }
        state = .connecting
        do {
            let credential = try await signIn(authorization)
            permissions = OwnerPermissions(credential: credential)
            clientID = credential.clientID
            try await openCopy(with: try Server(url: address, credential: credential))
            return .opened
        } catch SignInError.canceled {
            state = .needsSignIn
            return .canceled
        } catch is CancellationError {
            state = .needsSignIn
            return .canceled
        } catch SignInError.denied {
            state = .needsSignIn
            return .denied
        } catch {
            fail(error)
            if case .failed(let reason) = state { return .failed(reason) }
            return .failed(Self.reason(for: error))
        }
    }

    /// Signs in again through the browser, so the owner can allow what the sign-in left out, and gives the open copy the
    /// new sign-in.
    ///
    /// The copy stays open, with every write it holds. Closing the browser leaves everything as it was. Before the copy
    /// takes the new sign-in every text field saves, so no save meets the change. When the copy is no longer open once
    /// the browser returns, the new sign-in stays kept, as any sign-in does when the copy closes, and the copy uses it
    /// when it opens again. When the copy closes while it takes the new sign-in, the connection says so. A key
    /// connection, one with no copy open, or one signing out has nothing to do, and a sign-out is refused until this
    /// ends.
    ///
    /// - Parameter text: Every text field that writes Marfa data.
    public func allowMore(using session: WebAuthenticationSession, flushing text: UnsavedText) async throws {
        try await allowMore(flushing: text) { authorization in try await authorization.signIn(using: session) }
    }

    func allowMore(
        flushing text: UnsavedText, performing signIn: (Authorization) async throws -> Credential
    ) async throws {
        guard !isAllowingMore, !isSigningOut, case .open = state, let authorization = try authorization() else {
            return
        }
        isAllowingMore = true
        defer { isAllowingMore = false }
        let credential: Credential
        do {
            credential = try await signIn(authorization)
        } catch SignInError.canceled {
            return
        }
        guard case .open(_, let driver) = state else { return }
        let server = try Server(url: address, credential: credential)
        // No one reads this report, so it tells no field that the person has heard of its text.
        _ = await text.flushAll(reportShown: false)
        // The copy takes a new sign-in only once a download has ended, and refuses every write until then.
        await cancelDownload()
        do {
            try await services.useServer(driver, server)
        } catch {
            if await Self.isClosed(driver.copy) { closed(driver, failing: Words.accountAllowMoreClosed.string) }
            throw error
        }
        guard case .open(_, let current) = state, current === driver else { return }
        // The permissions and the client change with the server, so a failed switch keeps the sign-in it had.
        permissions = OwnerPermissions(credential: credential)
        clientID = credential.clientID
        self.server = server
    }

    /// Ends the sign-in, so the person has to sign in again, and drops no text or write without telling the person.
    ///
    /// The copy's driver runs the sign-out. Each round asks every text field to save, then reads the writes the Marfa
    /// has not taken and, if there are any the person has not answered for as they now stand, asks `decide` what to do,
    /// with each write where the driver says it stands (``CopyDriver/standings(of:)``): send them, keep them in the
    /// copy, discard what ``SignOutQuestion/discards`` names, or stay signed in. After a send it asks again about what
    /// is left. After Keep on This Mac or a discard it runs one more round, and asks again when a write stands
    /// differently from what the person was told, or when the Marfa took a write the person chose to discard. A field
    /// that cannot keep its text stops the sign-out, and so does a choice to stay; either way the copy stays open and
    /// its driver goes on sending. While Allow More is under way the person stays signed in.
    ///
    /// Then the copy closes, the connection stops saying a copy is open, and the sign-in ends. The copy's store stays on
    /// this Mac with what is left in it, which goes after the next sign-in to this Marfa.
    ///
    /// With no copy open there is no driver to say where a write stands, so nothing is asked: every text field saves,
    /// the sign-in ends, and the store keeps every write. The result counts the unsent writes the store holds, when it
    /// can be read.
    ///
    /// - Parameters:
    ///   - text: Every text field that writes Marfa data.
    ///   - decide: Called with the writes the Marfa has not taken, and again whenever what is left needs telling.
    public func signOut(
        flushing text: UnsavedText,
        deciding decide: @MainActor @Sendable (_ question: SignOutQuestion) async -> UnsentChoice
    ) async -> SignOutResult {
        guard !isAllowingMore else { return .stayedSignedIn(.failed(Words.signOutAllowingMore.string)) }
        isSigningOut = true
        defer { isSigningOut = false }
        await cancelDownload()
        guard case .open(let instance, let driver) = state else {
            let report = await text.flushAll(reportShown: true)
            guard report.canProceed else { return .stayedSignedIn(.textNotKept(report)) }
            return await endSignIn(kept: await keptWithoutACopy(), discarded: 0)
        }
        let store: URL
        do {
            store = try stores.store(forInstance: instance.id)
        } catch {
            return .stayedSignedIn(.failed(Self.reason(for: error)))
        }
        let creates = DiscardedCreates()
        let result: CopyDriver.SignOutResult
        do {
            // The sign-in ends here, not in the driver, so the copy it closed is not shown as open meanwhile.
            result = try await driver.signOut(
                store: store, using: nil, removingStore: false,
                savingTextWith: { @MainActor in
                    let report = await text.flushAll(reportShown: true)
                    guard report.canProceed else { throw TextNotKept(report: report) }
                    await creates.settle(in: driver.copy)
                },
                deciding: { question in
                    await creates.settle(in: driver.copy)
                    let asked = SignOutQuestion(
                        question, standings: driver.standings(of: question.writes), host: instance.address.host())
                    let choice = await decide(asked)
                    let decision = asked.decision(for: choice)
                    if case .discard(let ids) = decision {
                        creates.expect(discarding: ids, from: question.writes)
                    }
                    return decision
                })
        } catch let error as TextNotKept {
            return .stayedSignedIn(.textNotKept(error.report))
        } catch {
            guard await Self.isClosed(driver.copy) else { return .stayedSignedIn(.failed(Self.reason(for: error))) }
            let reason = Self.signOutReason(for: error)
            closed(driver, failing: reason)
            return .stayedSignedIn(.failed(reason))
        }
        switch result {
        case .signedOut(let unsent, let discarded, let removed, _):
            closed(driver)
            return await endSignIn(kept: removed ? 0 : unsent, discarded: discarded, reached: creates.reached)
        case .canceled:
            return .stayedSignedIn(.chose)
        case .unsentChanged:
            let reason = Words.signOutUnsentChanged.string
            closed(driver, failing: reason)
            return .stayedSignedIn(.failed(reason))
        }
    }

    /// How many unsent writes the store of the Marfa last opened here holds, or 0 when there is none or it cannot be
    /// read, as while another copy writes it.
    private func keptWithoutACopy() async -> Int {
        guard let known = stores.knownInstance(at: address), let store = try? stores.store(forInstance: known.id),
            let held = try? await WorkingCopy.unsentWrites(in: store)
        else { return 0 }
        return held.writes.count
    }

    /// Ends the sign-in once no copy is open.
    private func endSignIn(kept: Int, discarded: Int, reached: [ReachedItem] = []) async -> SignOutResult {
        state = .connecting
        do {
            var outcome = SignOutOutcome.endedAtServer
            if let authorization = try authorization() { outcome = try await services.endSignIn(authorization) }
            return finishSignOut(
                kept: kept, discarded: discarded, reached: reached, endedAtMarfa: outcome != .notConfirmed)
        } catch {
            fail(error)
            return .stayedSignedIn(.failed(Self.reason(for: error)))
        }
    }

    private func finishSignOut(kept: Int, discarded: Int, reached: [ReachedItem], endedAtMarfa: Bool) -> SignOutResult {
        permissions = .unknown
        version = nil
        state = self.kept == nil ? .idle : .needsSignIn
        return .signedOut(kept: kept, discarded: discarded, reached: reached, endedAtMarfa: endedAtMarfa)
    }

    /// Whether `copy` has closed: a sign-out that fails once it has closed the copy leaves it closed.
    private static func isClosed(_ copy: WorkingCopy) async -> Bool {
        do {
            _ = try await copy.status()
            return false
        } catch MarfaError.closed {
            return true
        } catch {
            return false
        }
    }

    /// Forgets `driver` once its copy has closed, if it is still the open one.
    ///
    /// With `reason` the connection fails with those words, which keeps the window from opening the copy again at once;
    /// without, it goes idle.
    private func closed(_ driver: CopyDriver, failing reason: String? = nil) {
        guard case .open(_, let current) = state, current === driver else { return }
        verifying?.cancel()
        verifying = nil
        server = nil
        if let reason { state = .failed(reason) } else { state = .idle }
    }

    /// Starts downloading everything the open copy holds again, unless a download runs, a sign-in or a sign-out is under
    /// way, or no copy is open.
    ///
    /// The package keeps every change not sent, also when the download is canceled or the app quits. ``download`` says
    /// how it stands.
    ///
    /// - Parameter text: Where the download is registered as work, so a quit cancels it first.
    func downloadAgain(registering text: UnsavedText) {
        guard case .open(_, let driver) = state, !isAllowingMore, !isSigningOut else { return }
        copyDownload.start(
            of: driver.copy, registering: text,
            download: { [services] in try await services.downloadAgain(driver) },
            startOver: { [services] in try await services.startOver(driver) })
    }

    /// Cancels the download and waits for it to end, as everything that closes the copy or changes its sign-in does
    /// first: the driver waits for a download to end.
    func cancelDownload() async {
        await copyDownload.cancel()
    }

    /// Sets how much the copy's cache of fetched files may hold: on the open copy now, which trims it at once, and each
    /// time the copy opens. `nil` leaves the budget the copy has.
    ///
    /// A limit set while the copy opens is set once it opens.
    public func setFileCacheLimit(_ limit: FileCacheLimit?) async {
        fileCacheLimit = limit
        guard case .open(_, let driver) = state else { return }
        await applyFileCacheLimit(to: driver.copy)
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

    /// The words for a sign-out that failed once its copy had closed: a closed copy says so in sign-out words, not in
    /// those of a write that was refused.
    private nonisolated static func signOutReason(for error: any Error) -> String {
        if case MarfaError.closed = error { return Words.signOutCopyClosed.string }
        return reason(for: error)
    }

    /// The words to show the person for `error`: the package's own for its errors, which a bare `localizedDescription`
    /// would hide behind a generic phrase.
    public nonisolated static func reason(for error: any Error) -> String {
        switch error {
        case let error as SignInError: return error.description
        case let error as Server.EnvironmentError: return error.description
        case let error as Server.AddressError: return error.description
        case let error as StoreLocation.Failure: return error.description
        default: return ErrorWords.reason(for: error)
        }
    }

    private func closeCopy() async {
        verifying?.cancel()
        verifying = nil
        server = nil
        await cancelDownload()
        if case .open(_, let driver) = state { await driver.close() }
    }

    private func openCopy(with server: Server) async throws {
        defer { if case .open = state { self.server = server } }
        if let remembered = stores.knownInstance(at: address) {
            let store = try stores.store(forInstance: remembered.id)
            let copy = try await LaunchSignposts.openingCopy { try await services.openCopy(store, server) }
            await applyFileCacheLimit(to: copy)
            let driver = CopyDriver(copy: copy, hydrating: .everything)
            state = .open(Instance(id: remembered.id, name: remembered.name, address: address), driver)
            verify(driver, copy: copy, with: server, against: remembered)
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
        version = description.version
        try? stores.remember(.init(id: description.instanceId, name: description.name), at: address)
        state = .open(
            Instance(id: description.instanceId, name: description.name, address: address),
            CopyDriver(copy: copy, hydrating: .everything))
    }

    /// Sets the cache budget the person chose, and sets it again while the choice changes before the copy answers, so
    /// a limit chosen while the copy opens, or while an earlier limit is set, is the one the copy is left with.
    ///
    /// A copy that cannot take it keeps the budget it has, and opens anyway.
    private func applyFileCacheLimit(to copy: WorkingCopy) async {
        var applied: FileCacheLimit?
        while let limit = fileCacheLimit, limit != applied {
            let budget: FileBudget =
                switch limit {
                case .automatic: .default
                case .unlimited: .keepAll
                case .gigabytes(let count): .bytes(bytes: UInt64(clamping: count) * 1_000_000_000)
                }
            try? await services.setBudget(copy, budget)
            applied = limit
        }
    }

    /// Asks the Marfa who it is, and closes the copy if it is not the one the app remembers at this address.
    ///
    /// When the Marfa cannot be asked, such as when the Mac is offline at launch, it asks again each time the copy's
    /// connection changes to one that is not offline, until the Marfa answers or the copy closes.
    private func verify(
        _ driver: CopyDriver, copy: WorkingCopy, with server: Server, against remembered: StoreLocation.KnownInstance
    ) {
        let describe = services.describe
        let updates = copy.updates()
        verifying = Task { [weak self] in
            var description = try? await describe(server)
            var last: CopyConnection?
            if description == nil {
                for await update in updates {
                    if Task.isCancelled { return }
                    let connection = update.connection
                    if connection == .closed { return }
                    defer { last = connection }
                    // A copy with no server to follow gives no sign that the Marfa answers, so it does not prompt a second ask.
                    guard connection != last, connection != .local, MarfaAccount.reach(connection) == .reachable else {
                        continue
                    }
                    description = try? await describe(server)
                    if description != nil { break }
                }
            }
            guard let description, !Task.isCancelled else { return }
            await self?.finishVerifying(driver, remembered: remembered, description: description)
        }
    }

    private func finishVerifying(
        _ driver: CopyDriver, remembered: StoreLocation.KnownInstance, description: InstanceDescription
    ) async {
        guard case .open(let instance, let current) = state, current === driver else { return }
        version = description.version
        if description.instanceId != remembered.id {
            try? stores.forget(address: address)
            server = nil
            version = nil
            let host = address.host() ?? address.absoluteString
            state = .failed(Words.connectionDifferentMarfa(host))
            await cancelDownload()
            await driver.close()
            return
        }
        if description.name != remembered.name {
            try? stores.remember(.init(id: remembered.id, name: description.name), at: address)
            state = .open(Instance(id: instance.id, name: description.name, address: address), driver)
        }
        // The core refuses a drain to another instance, so a queue is never sent to a different Marfa. The driver also
        // sends after a write, when the app resigns, when the Mac wakes and when the network returns; this sends a
        // queue an earlier run left without waiting for one of those.
        await driver.sendNow()
    }
}

/// The first open of a Marfa needs the Marfa to answer, and it did not.
private struct FirstOpenFailure: LocalizedError {
    let host: String
    let reason: String

    var errorDescription: String? {
        Words.connectionFirstOpen(host, reason: reason)
    }
}

/// A text field could not keep its text, so the sign-out stops.
private struct TextNotKept: Error {
    let report: FlushReport
}
