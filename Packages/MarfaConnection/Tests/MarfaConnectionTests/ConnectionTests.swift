import BrowserCore
import Foundation
import Marfa
import MarfaTesting
import Synchronization
import TestSupport
import Testing

@testable import MarfaConnection

/// What the stand-ins for the Marfa and the disk were asked.
private final class Calls: Sendable {
    private let describes = Mutex(0)
    private let stores = Mutex<[URL]>([])
    private let answer: Mutex<Result<InstanceDescription, any Error>>

    init(instanceID: String = firstInstance, name: String = "Home") {
        answer = Mutex(.success(Self.description(instanceID: instanceID, name: name)))
    }

    private let budgets = Mutex<[FileBudget]>([])

    var describeCount: Int { describes.withLock { $0 } }
    var budgetsSet: [FileBudget] { budgets.withLock { $0 } }
    var storesOpened: [URL] { stores.withLock { $0 } }

    static func description(instanceID: String, name: String) -> InstanceDescription {
        InstanceDescription(name: name, version: "0.0.1", instanceId: instanceID, contract: 1, features: [])
    }

    /// What the Marfa answers from now on.
    func answers(_ result: Result<InstanceDescription, any Error>) {
        answer.withLock { $0 = result }
    }

    func services(
        openCopy failure: (any Error)? = nil,
        opening fake: FakeCopy? = nil,
        setBudget: (@Sendable (WorkingCopy, FileBudget) async throws -> Void)? = nil
    ) -> Connection.Services {
        Connection.Services(
            describe: { [self] _ in
                describes.withLock { $0 += 1 }
                return try answer.withLock { $0 }.get()
            },
            openCopy: { [self] store, _ in
                if let failure { throw failure }
                stores.withLock { $0.append(store) }
                return fake?.copy ?? WorkingCopy.fake().copy
            },
            setBudget: setBudget ?? { [self] _, budget in budgets.withLock { $0.append(budget) } })
    }
}

/// Budget calls that the test holds until it releases them by their place in the order they started.
private final class HeldBudgets: Sendable {
    private struct State {
        var started: [FileBudget] = []
        var finished: [FileBudget] = []
        var released: Set<Int> = []
        var waiting: [Int: CheckedContinuation<Void, Never>] = [:]
    }

    private let holding: Set<Int>
    private let state = Mutex(State())

    init(holding: Set<Int>) {
        self.holding = holding
    }

    var started: [FileBudget] { state.withLock { $0.started } }
    var finished: [FileBudget] { state.withLock { $0.finished } }

    func set(_ copy: WorkingCopy, _ budget: FileBudget) async {
        let index = state.withLock { state in
            state.started.append(budget)
            return state.started.count - 1
        }
        if holding.contains(index) {
            await withCheckedContinuation { continuation in
                let go = state.withLock { state in
                    guard state.released.contains(index) else {
                        state.waiting[index] = continuation
                        return false
                    }
                    return true
                }
                if go { continuation.resume() }
            }
        }
        state.withLock { $0.finished.append(budget) }
    }

    func release(_ index: Int) {
        let waiting = state.withLock { state in
            state.released.insert(index)
            return state.waiting.removeValue(forKey: index)
        }
        waiting?.resume()
    }
}

/// The IDs of the writes a drain offered a copy.
private final class Offered: Sendable {
    private let ids = Mutex<[String]>([])
    var all: [String] { ids.withLock { $0 } }
    func add(_ id: String) { ids.withLock { $0.append(id) } }
}

/// How many times a stand-in was called.
private final class Counter: Sendable {
    private let calls = Mutex(0)
    var count: Int { calls.withLock { $0 } }
    func add() { calls.withLock { $0 += 1 } }
}

private let firstInstance = "0b8a1c2e-5d3f-4a6b-9c7d-1e2f3a4b5c6d"
private let address = URL(string: "https://marfa.example.com")!

private func temporaryRoot() -> StoreLocation {
    StoreLocation(root: FileManager.default.temporaryDirectory.appending(path: "connection-tests-\(UUID().uuidString)"))
}

@MainActor
struct ConnectionTests {
    @Test func opensTheCopyAtAStoreNamedByTheInstanceID() async throws {
        let calls = Calls()
        let stores = temporaryRoot()
        let connection = Connection(
            address: address, method: .key("a-key"), stores: stores, services: calls.services()
        )

        await connection.open()

        guard case .open(let instance, _) = connection.state else {
            Issue.record("The connection is \(connection.state), not open.")
            return
        }
        #expect(instance.id == firstInstance)
        #expect(instance.name == "Home")
        #expect(instance.address == address)
        #expect(calls.storesOpened == [stores.root.appending(path: "\(firstInstance)/store.sqlite")])
        #expect(connection.server?.url == address)
        await connection.close()
        #expect(connection.server == nil)
    }

    @Test func twoAddressesOfOneMarfaShareOneStore() async throws {
        let calls = Calls()
        let stores = temporaryRoot()
        for host in ["https://marfa.example.com", "https://elsewhere.example.org"] {
            let connection = Connection(
                address: URL(string: host)!, method: .key("a-key"), stores: stores,
                services: calls.services())
            await connection.open()
            await connection.close()
        }
        #expect(Set(calls.storesOpened).count == 1)
    }

    @Test func twoConnectionsAreOpenAtOnceInStoresOfTheirOwn() async throws {
        let stores = temporaryRoot()
        let other = "7c6b5a49-3827-4165-8493-a2b1c0d9e8f7"
        let firstCalls = Calls()
        let secondCalls = Calls(instanceID: other)
        let first = Connection(address: address, method: .key("a-key"), stores: stores, services: firstCalls.services())
        let second = Connection(
            address: URL(string: "https://other.example.com")!, method: .key("another-key"), stores: stores,
            services: secondCalls.services())
        await first.open()
        await second.open()
        #expect(Set(firstCalls.storesOpened + secondCalls.storesOpened).count == 2)
        await first.close()
        await second.close()
    }

    @Test(arguments: ["", "../escape", "ABCDEF12-0000-0000-0000-000000000000", "not-a-uuid", firstInstance + "x"])
    func anInstanceIDThatIsNotALowercaseUUIDOpensNothing(instanceID: String) async throws {
        let calls = Calls(instanceID: instanceID)
        let connection = Connection(
            address: address, method: .key("a-key"), stores: temporaryRoot(),
            services: calls.services())

        await connection.open()

        guard case .failed = connection.state else {
            Issue.record("The connection is \(connection.state), not failed.")
            return
        }
        #expect(calls.storesOpened.isEmpty)
    }

    @Test func aBrowserConnectionWithNoKeptSignInAsksForOneAndReachesNoServer() async throws {
        let calls = Calls()
        let client = Authorization.Client(
            name: "Test", redirect: AppKeychain.redirect(bundleIdentifier: "com.example.test"), scopes: ["content:read"]
        )
        let connection = Connection(
            address: address,
            method: .browser(client, keychain: MemoryKeychain().keychain, service: "com.example.test"),
            stores: temporaryRoot(), services: calls.services())

        await connection.open()

        guard case .needsSignIn = connection.state else {
            Issue.record("The connection is \(connection.state), not waiting for a sign-in.")
            return
        }
        #expect(calls.describeCount == 0)
    }

    @Test func theEnvironmentNamesAConnectionOnlyWhenBothVariablesAreSet() throws {
        let stores = temporaryRoot()
        #expect(try Connection.fromEnvironment([:], stores: stores) == nil)
        #expect(throws: Server.EnvironmentError.self) {
            try Connection.fromEnvironment(["MARFA_API_URL": "https://marfa.example.com"], stores: stores)
        }
        let connection = try Connection.fromEnvironment(
            ["MARFA_API_URL": "https://marfa.example.com", "MARFA_API_KEY": "a-key"], stores: stores)
        #expect(connection?.address == URL(string: "https://marfa.example.com"))
    }
}

private let otherInstance = "7c6b5a49-3827-4165-8493-a2b1c0d9e8f7"
private let offline = URLError(.notConnectedToInternet)

@MainActor
struct OpeningOfflineTests {
    /// A first open that reaches the Marfa, so the app remembers it, and then closes.
    private func openOnce(_ stores: StoreLocation) async {
        let connection = Connection(
            address: address, method: .key("a-key"), stores: stores, services: Calls().services())
        await connection.open()
        await connection.close()
    }

    @Test func aMarfaTheAppKnowsOpensAtOnceWhileTheNetworkIsDown() async throws {
        let stores = temporaryRoot()
        await openOnce(stores)
        let calls = Calls()
        calls.answers(.failure(offline))
        let connection = Connection(address: address, method: .key("a-key"), stores: stores, services: calls.services())

        await connection.open()

        guard case .open(let instance, _) = connection.state else {
            Issue.record("The connection is \(connection.state), not open.")
            return
        }
        #expect(instance.id == firstInstance)
        #expect(instance.name == "Home")
        #expect(calls.storesOpened == [stores.root.appending(path: "\(firstInstance)/store.sqlite")])
        // The Marfa cannot answer, so the check stays open until it can or the copy closes.
        #expect(await eventually { calls.describeCount >= 1 })
        guard case .open = connection.state else {
            Issue.record("The connection is \(connection.state), not open, after the Marfa failed to answer.")
            return
        }
        await connection.close()
    }

    @Test func theFileCacheLimitIsSetOnTheCopyEachTimeItOpens() async throws {
        let stores = temporaryRoot()
        let calls = Calls()
        let connection = Connection(
            address: address, method: .key("a-key"), stores: stores, services: calls.services(),
            fileCacheLimit: .gigabytes(5))
        await connection.open()
        #expect(calls.budgetsSet == [.bytes(bytes: 5_000_000_000)])

        await connection.close()
        await connection.open()
        #expect(calls.budgetsSet == [.bytes(bytes: 5_000_000_000), .bytes(bytes: 5_000_000_000)])
        await connection.close()
    }

    @Test func aNewFileCacheLimitIsSetOnTheOpenCopyAtOnceAndKeptForTheNextOpen() async throws {
        let calls = Calls()
        let connection = Connection(
            address: address, method: .key("a-key"), stores: temporaryRoot(), services: calls.services(),
            fileCacheLimit: .gigabytes(5))
        await connection.open()
        await connection.setFileCacheLimit(.gigabytes(1))
        #expect(calls.budgetsSet == [.bytes(bytes: 5_000_000_000), .bytes(bytes: 1_000_000_000)])

        await connection.close()
        await connection.setFileCacheLimit(.unlimited)
        #expect(calls.budgetsSet.count == 2)
        await connection.open()
        #expect(calls.budgetsSet.last == .keepAll)
        await connection.close()
    }

    @Test func aFileCacheLimitSetWhileTheCopyOpensIsSetOnceItOpens() async throws {
        let budgets = HeldBudgets(holding: [0])
        let connection = Connection(
            address: address, method: .key("a-key"), stores: temporaryRoot(),
            services: Calls().services(setBudget: budgets.set), fileCacheLimit: .gigabytes(5))
        let opening = Task { await connection.open() }
        #expect(await eventually { budgets.started.count == 1 })
        await connection.setFileCacheLimit(.gigabytes(1))
        budgets.release(0)
        await opening.value
        #expect(budgets.finished.last == .bytes(bytes: 1_000_000_000))
        await connection.close()
    }

    @Test func twoQuickFileCacheLimitsLeaveTheLaterOneSetWhicheverFinishesFirst() async throws {
        let budgets = HeldBudgets(holding: [1])
        let connection = Connection(
            address: address, method: .key("a-key"), stores: temporaryRoot(),
            services: Calls().services(setBudget: budgets.set), fileCacheLimit: .gigabytes(5))
        await connection.open()
        let first = Task { await connection.setFileCacheLimit(.gigabytes(1)) }
        #expect(await eventually { budgets.started.count == 2 })
        await connection.setFileCacheLimit(.gigabytes(20))
        budgets.release(1)
        await first.value
        #expect(budgets.finished.last == .bytes(bytes: 20_000_000_000))
        await connection.close()
    }

    @Test func noFileCacheLimitKeepsEveryFile() async throws {
        let calls = Calls()
        let connection = Connection(
            address: address, method: .key("a-key"), stores: temporaryRoot(), services: calls.services(),
            fileCacheLimit: .unlimited)
        await connection.open()
        #expect(calls.budgetsSet == [.keepAll])
        await connection.close()
    }

    @Test func aConnectionFromTheEnvironmentSetsTheFileCacheLimitToo() async throws {
        let calls = Calls()
        let connection = try #require(
            try Connection.fromEnvironment(
                ["MARFA_API_URL": address.absoluteString, "MARFA_API_KEY": "a-key"], stores: temporaryRoot(),
                services: calls.services(), fileCacheLimit: .gigabytes(2)))
        await connection.open()
        #expect(calls.budgetsSet == [.bytes(bytes: 2_000_000_000)])
        await connection.close()
    }

    @Test func anAutomaticFileCacheLimitLetsTheCopySizeItsOwnBudget() async throws {
        let calls = Calls()
        let connection = Connection(
            address: address, method: .key("a-key"), stores: temporaryRoot(), services: calls.services(),
            fileCacheLimit: .automatic)
        await connection.open()
        #expect(calls.budgetsSet == [.default])
        await connection.close()
    }

    @Test func theMarfasReleaseIsKnownOnceItAnswers() async throws {
        let stores = temporaryRoot()
        let connection = Connection(
            address: address, method: .key("a-key"), stores: stores, services: Calls().services())
        #expect(connection.version == nil)
        await connection.open()
        #expect(connection.version == "0.0.1")
        #expect(connection.usesKey)
        await connection.close()

        let again = Connection(address: address, method: .key("a-key"), stores: stores, services: Calls().services())
        await again.open()
        await again.settled()
        #expect(again.version == "0.0.1")
        await again.close()
    }

    @Test func withoutAFileCacheLimitTheCopyKeepsItsOwnBudget() async throws {
        let calls = Calls()
        let connection = Connection(
            address: address, method: .key("a-key"), stores: temporaryRoot(), services: calls.services())
        await connection.open()
        #expect(calls.budgetsSet.isEmpty)
        await connection.close()
    }

    @Test func aMarfaTheAppKnowsOpensBeforeItAnswers() async throws {
        let stores = temporaryRoot()
        await openOnce(stores)
        let calls = Calls()
        let connection = Connection(address: address, method: .key("a-key"), stores: stores, services: calls.services())

        await connection.open()
        #expect(calls.storesOpened.count == 1)
        await connection.settled()

        #expect(calls.describeCount == 1)
        await connection.close()
    }

    /// A copy holding one write that an earlier run queued and never sent, and the IDs of the writes a drain offers it.
    private func copyWithQueuedWrite() async throws -> (FakeCopy, Offered) {
        let fake = Fixtures.fake([Fixtures.item("a", title: "Before", version: 1)])
        let offered = Offered()
        fake.verdict = { write in
            offered.add(write.id)
            return .accepted
        }
        _ = try await fake.copy.items.update("a", Edit(properties: ["title": .string("typed")], baseVersion: 1))
        return (fake, offered)
    }

    @Test func aQueueLeftByAnEarlierRunIsSentOnceTheMarfaIsConfirmedAsTheRememberedOne() async throws {
        let stores = temporaryRoot()
        await openOnce(stores)
        let (fake, offered) = try await copyWithQueuedWrite()
        let connection = Connection(
            address: address, method: .key("a-key"), stores: stores, services: Calls().services(opening: fake))

        await connection.open()
        await connection.settled()

        #expect(offered.all.count == 1)
        #expect(fake.writes.map(\.verdict) == [.accepted])
        #expect(try await fake.copy.queue.all().isEmpty, "the driver clears an accepted write")
        await connection.close()
    }

    @Test func aQueueLeftByAnEarlierRunGoesToNoMarfaThatIsNotTheRememberedOne() async throws {
        let stores = temporaryRoot()
        await openOnce(stores)
        let (fake, offered) = try await copyWithQueuedWrite()
        let connection = Connection(
            address: address, method: .key("a-key"), stores: stores,
            services: Calls(instanceID: otherInstance).services(opening: fake))

        await connection.open()
        await connection.settled()

        guard case .failed = connection.state else {
            Issue.record("The connection is \(connection.state), not failed.")
            return
        }
        #expect(offered.all.isEmpty)
    }

    @Test func aQueueLeftByAnEarlierRunWaitsWhileTheMarfaCannotConfirmWhoItIs() async throws {
        let stores = temporaryRoot()
        await openOnce(stores)
        let (fake, offered) = try await copyWithQueuedWrite()
        let calls = Calls()
        calls.answers(.failure(offline))
        let connection = Connection(
            address: address, method: .key("a-key"), stores: stores, services: calls.services(opening: fake))

        await connection.open()
        // The Marfa cannot answer, so the check stays open until it can or the copy closes.
        #expect(await eventually { calls.describeCount >= 1 })

        #expect(offered.all.isEmpty)
        await connection.close()
    }

    @Test func theFirstOpenOfAMarfaFailsPlainlyWhileTheNetworkIsDown() async throws {
        let calls = Calls()
        calls.answers(.failure(offline))
        let stores = temporaryRoot()
        let connection = Connection(address: address, method: .key("a-key"), stores: stores, services: calls.services())

        await connection.open()

        guard case .failed(let reason) = connection.state else {
            Issue.record("The connection is \(connection.state), not failed.")
            return
        }
        #expect(reason.contains("marfa.example.com"))
        #expect(reason.contains("has not opened"))
        #expect(calls.storesOpened.isEmpty)
        #expect(stores.knownInstance(at: address) == nil)
    }

    @Test func aMarfaThatGaveItsNameLaterIsShownByTheNewName() async throws {
        let stores = temporaryRoot()
        await openOnce(stores)
        let calls = Calls(name: "Office")
        let connection = Connection(address: address, method: .key("a-key"), stores: stores, services: calls.services())

        await connection.open()
        await connection.settled()

        guard case .open(let instance, _) = connection.state else {
            Issue.record("The connection is \(connection.state), not open.")
            return
        }
        #expect(instance.name == "Office")
        #expect(stores.knownInstance(at: address)?.name == "Office")
        await connection.close()
    }

    @Test func aDifferentMarfaAtTheAddressClosesTheCopyAndSaysSo() async throws {
        let stores = temporaryRoot()
        await openOnce(stores)
        let calls = Calls(instanceID: otherInstance)
        let connection = Connection(address: address, method: .key("a-key"), stores: stores, services: calls.services())

        await connection.open()
        await connection.settled()

        guard case .failed(let reason) = connection.state else {
            Issue.record("The connection is \(connection.state), not failed.")
            return
        }
        #expect(reason.contains("different Marfa"))
        #expect(calls.storesOpened == [stores.root.appending(path: "\(firstInstance)/store.sqlite")])

        // The address is forgotten, so trying again opens the Marfa that is there now.
        await connection.open()
        guard case .open(let instance, _) = connection.state else {
            Issue.record("The connection is \(connection.state), not open, after trying again.")
            return
        }
        #expect(instance.id == otherInstance)
        #expect(calls.storesOpened.last == stores.root.appending(path: "\(otherInstance)/store.sqlite"))
        await connection.close()
    }

    /// Opens a remembered Marfa while the network is down, and waits until the first check of it has failed.
    private func openOffline(_ stores: StoreLocation, calls: Calls, fake: FakeCopy) async -> Connection {
        calls.answers(.failure(offline))
        let connection = Connection(
            address: address, method: .key("a-key"), stores: stores, services: calls.services(opening: fake))
        await connection.open()
        #expect(await eventually { calls.describeCount == 1 })
        return connection
    }

    @Test func aDifferentMarfaThatAnswersAfterAnOfflineOpenClosesTheCopyAndSaysSo() async throws {
        let stores = temporaryRoot()
        await openOnce(stores)
        let calls = Calls()
        let fake = Fixtures.fake([])
        let connection = await openOffline(stores, calls: calls, fake: fake)

        // Offline is not asked again, and nothing else is asked until the connection changes.
        calls.answers(.success(Calls.description(instanceID: otherInstance, name: "Elsewhere")))
        fake.sendUpdate(CopyUpdate(reread: .everything, connection: .offline(.network(message: "Offline."))))
        fake.sendUpdate(CopyUpdate(reread: .everything, connection: .following))
        await connection.settled()

        guard case .failed(let reason) = connection.state else {
            Issue.record("The connection is \(connection.state), not failed.")
            return
        }
        #expect(reason.contains("different Marfa"))
        #expect(connection.version == nil)
        #expect(stores.knownInstance(at: address) == nil)
    }

    @Test func theReleaseShowsOnceTheMarfaAnswersAfterAnOfflineOpen() async throws {
        let stores = temporaryRoot()
        await openOnce(stores)
        let calls = Calls()
        let fake = Fixtures.fake([])
        let connection = await openOffline(stores, calls: calls, fake: fake)
        #expect(connection.version == nil)

        calls.answers(.success(Calls.description(instanceID: firstInstance, name: "Home")))
        fake.sendUpdate(CopyUpdate(reread: .everything, connection: .following))
        await connection.settled()

        #expect(connection.version == "0.0.1")
        guard case .open = connection.state else {
            Issue.record("The connection is \(connection.state), not open.")
            return
        }
        await connection.close()
    }

    @Test func theCheckEndsWhenTheCopyClosesBeforeTheMarfaAnswers() async throws {
        let stores = temporaryRoot()
        await openOnce(stores)
        let calls = Calls()
        let fake = Fixtures.fake([])
        let connection = await openOffline(stores, calls: calls, fake: fake)

        fake.sendUpdate(CopyUpdate(reread: .everything, connection: .closed))
        await connection.settled()

        #expect(calls.describeCount == 1)
        await connection.close()
    }

    @Test func openingAnOpenConnectionChangesNothing() async throws {
        let calls = Calls()
        let connection = Connection(
            address: address, method: .key("a-key"), stores: temporaryRoot(), services: calls.services())
        await connection.open()
        await connection.open()
        #expect(calls.storesOpened.count == 1)
        #expect(calls.describeCount == 1)
        await connection.close()
    }

    @Test func aWindowThatOpensAConnectionAlreadyOpeningStartsNoSecondOpen() async throws {
        let calls = Calls()
        let budgets = HeldBudgets(holding: [0])
        let connection = Connection(
            address: address, method: .key("a-key"), stores: temporaryRoot(),
            services: calls.services(setBudget: budgets.set), fileCacheLimit: .gigabytes(5))
        let launch = Task.immediate { await connection.open() }
        guard case .connecting = connection.state else {
            Issue.record("The open had not started: \(connection.state)")
            return
        }
        await connection.open()
        budgets.release(0)
        await launch.value
        #expect(calls.storesOpened.count == 1)
        #expect(calls.describeCount == 1)
        await connection.close()
    }

    @Test func theRememberedAddressIsMatchedByItsOrigin() throws {
        let stores = temporaryRoot()
        let spelled = try #require(URL(string: "https://Marfa.Example.com:443/path"))
        let plain = try #require(URL(string: "http://marfa.example.com"))
        let otherPort = try #require(URL(string: "https://marfa.example.com:8443"))
        try stores.remember(.init(id: firstInstance, name: "Home"), at: spelled)
        #expect(stores.knownInstance(at: address)?.id == firstInstance)
        #expect(stores.knownInstance(at: plain) == nil)
        #expect(stores.knownInstance(at: otherPort) == nil)
    }

    @Test func aRememberedFileThatCannotBeReadIsAnUnknownMarfa() throws {
        let stores = temporaryRoot()
        try FileManager.default.createDirectory(at: stores.root, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: stores.root.appending(path: "known-instances.json"))
        #expect(stores.knownInstance(at: address) == nil)
        try stores.remember(.init(id: firstInstance, name: "Home"), at: address)
        #expect(stores.knownInstance(at: address)?.name == "Home")
    }

    @Test func aRememberedIDThatIsNotALowercaseUUIDIsNotKept() throws {
        let stores = temporaryRoot()
        #expect(throws: StoreLocation.Failure.invalidInstanceID) {
            try stores.remember(.init(id: "../escape", name: "Home"), at: address)
        }
    }
}

@MainActor
struct SigningInTests {
    private static let service = "com.example.test"
    private static let loopback = URL(string: "http://127.0.0.1:9")!

    private func browserConnection(_ calls: Calls, keychain: MemoryKeychain) -> Connection {
        let client = Authorization.Client(
            name: "Test", redirect: AppKeychain.redirect(bundleIdentifier: Self.service), scopes: ["content:read"])
        return Connection(
            address: Self.loopback, method: .browser(client, keychain: keychain.keychain, service: Self.service),
            stores: temporaryRoot(), services: calls.services())
    }

    @Test func aKeptSignInOpensTheCopy() async throws {
        let calls = Calls()
        let keychain = MemoryKeychain()
        _ = try keychain.signIn(to: Self.loopback, service: Self.service)
        let connection = browserConnection(calls, keychain: keychain)

        await connection.open()

        guard case .open = connection.state else {
            Issue.record("The connection is \(connection.state), not open.")
            return
        }
        #expect(calls.storesOpened.count == 1)
        await connection.close()
    }

    @Test func signingInOpensTheCopy() async throws {
        let calls = Calls()
        let keychain = MemoryKeychain()
        let connection = browserConnection(calls, keychain: keychain)
        await connection.open()

        let result = await connection.signIn { _ in try keychain.signIn(to: Self.loopback, service: Self.service) }

        #expect(result == .opened)
        guard case .open = connection.state else {
            Issue.record("The connection is \(connection.state), not open.")
            return
        }
        await connection.close()
    }

    @Test func aSignInWhileOneIsUnderWayDoesNothing() async throws {
        let keychain = MemoryKeychain()
        let connection = browserConnection(Calls(), keychain: keychain)
        await connection.open()
        let (entered, enter) = AsyncStream.makeStream(of: Void.self)
        let (release, letGo) = AsyncStream.makeStream(of: Void.self)

        let first = Task {
            await connection.signIn { _ in
                enter.yield()
                for await _ in release { break }
                return try keychain.signIn(to: Self.loopback, service: Self.service)
            }
        }
        for await _ in entered { break }
        let second = await connection.signIn { _ in
            Issue.record("A second sign-in reached the browser.")
            throw SignInError.canceled
        }
        letGo.yield()

        #expect(second == .busy)
        #expect(await first.value == .opened)
        await connection.close()
    }

    @Test func aSignInToAnOpenCopyStartsNoSignIn() async throws {
        let keychain = MemoryKeychain()
        let connection = browserConnection(Calls(), keychain: keychain)
        await connection.open()
        #expect(
            await connection.signIn { _ in try keychain.signIn(to: Self.loopback, service: Self.service) } == .opened)
        let opened = try #require(connection.opened)

        let again = await connection.signIn { _ in
            Issue.record("A sign-in reached the browser while the copy was open.")
            throw SignInError.canceled
        }

        #expect(again == .opened)
        #expect(connection.opened?.copy === opened.copy)
        await connection.close()
    }

    private func allowingConnection(
        keychain: MemoryKeychain, used: Counter, useFailure: (any Error)? = nil,
        use: (@Sendable (CopyDriver) async -> Void)? = nil, endedSignIns: Counter? = nil
    ) -> Connection {
        let client = Authorization.Client.owner(
            name: "Test", redirect: AppKeychain.redirect(bundleIdentifier: Self.service))
        var services = Calls().services()
        services.useServer = { driver, _ in
            await use?(driver)
            if let useFailure { throw useFailure }
            used.add()
        }
        if let endedSignIns {
            services.endSignIn = { authorization in
                endedSignIns.add()
                return try await authorization.signOut()
            }
        }
        return Connection(
            address: Self.loopback, method: .browser(client, keychain: keychain.keychain, service: Self.service),
            stores: temporaryRoot(), services: services)
    }

    private func signInWithEverything(_ keychain: MemoryKeychain) throws -> Credential {
        try keychain.signIn(
            to: Self.loopback, service: Self.service,
            scopes: OwnerAccess.scopes + OwnerAccess.permissions.map(\.rawValue))
    }

    private func keptCredential(_ keychain: MemoryKeychain) throws -> Credential? {
        let client = Authorization.Client(name: "Test", redirect: nil, scopes: [])
        return try Authorization(
            server: Self.loopback, client: client, keychain: keychain.keychain, service: Self.service
        )
        .credential()
    }

    @Test func allowingMoreGivesTheOpenCopyTheNewSignInAndKeepsItOpen() async throws {
        let keychain = MemoryKeychain()
        let fewer = OwnerAccess.permissions.filter { $0 != .backupsManage && $0 != .webhooksManage }
        _ = try keychain.signIn(
            to: Self.loopback, service: Self.service, scopes: OwnerAccess.scopes + fewer.map(\.rawValue))
        let used = Counter()
        let connection = allowingConnection(keychain: keychain, used: used)
        await connection.open()
        let driver = try #require(connection.opened?.driver)
        #expect(connection.permissions.missing == [.backupsManage, .webhooksManage])

        try await connection.allowMore(flushing: UnsavedText()) { _ in try signInWithEverything(keychain) }

        #expect(used.count == 1)
        #expect(connection.opened?.driver === driver)
        #expect(connection.permissions.missing.isEmpty)
        #expect(connection.server != nil)
        #expect(!connection.isAllowingMore)
        await connection.close()
    }

    @Test func everyTextFieldSavesBeforeTheCopyTakesTheNewSignIn() async throws {
        let keychain = MemoryKeychain()
        _ = try keychain.signIn(to: Self.loopback, service: Self.service, scopes: OwnerAccess.scopes)
        let flushed = Counter()
        let flushedBeforeUse = Counter()
        let connection = allowingConnection(
            keychain: keychain, used: Counter(), use: { _ in if flushed.count > 0 { flushedBeforeUse.add() } })
        await connection.open()
        let text = UnsavedText()
        _ = text.register("Note") { @MainActor in
            flushed.add()
            return .kept
        }

        try await connection.allowMore(flushing: text) { _ in
            #expect(flushed.count == 0, "A field saved before the browser returned.")
            return try signInWithEverything(keychain)
        }

        #expect(flushed.count == 1)
        #expect(flushedBeforeUse.count == 1, "The copy took the new sign-in before the text fields saved.")
        await connection.close()
    }

    /// Allow More shows no one its flush's report, so a field that failed is not told the person heard of it.
    @Test func allowingMoreTellsNoFieldThatThePersonReadItsFailure() async throws {
        let keychain = MemoryKeychain()
        _ = try keychain.signIn(to: Self.loopback, service: Self.service, scopes: OwnerAccess.scopes)
        let connection = allowingConnection(keychain: keychain, used: Counter())
        await connection.open()
        let text = UnsavedText()
        let flushed = Counter()
        let told = Counter()
        _ = text.register(
            "Note",
            flush: { @MainActor in
                flushed.add()
                return .failed(reason: "The disk is full.")
            }, reported: { told.add() })

        try await connection.allowMore(flushing: text) { _ in try signInWithEverything(keychain) }

        #expect(flushed.count == 1)
        #expect(told.count == 0)
        await connection.close()
    }

    @Test func allowingMoreThatTheBrowserCancelsChangesNothing() async throws {
        let keychain = MemoryKeychain()
        _ = try keychain.signIn(to: Self.loopback, service: Self.service, scopes: OwnerAccess.scopes)
        let used = Counter()
        let connection = allowingConnection(keychain: keychain, used: used)
        await connection.open()
        let before = connection.permissions

        try await connection.allowMore(flushing: UnsavedText()) { _ in throw SignInError.canceled }

        #expect(used.count == 0)
        #expect(connection.permissions == before)
        #expect(connection.opened != nil)
        #expect(!connection.isAllowingMore)
        await connection.close()
    }

    @Test func allowingMoreThatTheCopyRefusesSaysWhyKeepsTheCopyOpenAndKeepsItsSignIn() async throws {
        let keychain = MemoryKeychain()
        _ = try keychain.signIn(to: Self.loopback, service: Self.service, scopes: OwnerAccess.scopes)
        let connection = allowingConnection(
            keychain: keychain, used: Counter(), useFailure: MarfaError.closed(message: "gone"))
        await connection.open()
        #expect(connection.permissions.isShort)

        await #expect(throws: MarfaError.self) {
            try await connection.allowMore(flushing: UnsavedText()) { _ in try signInWithEverything(keychain) }
        }

        #expect(connection.opened != nil, "The copy is still open, so it is shown open.")
        #expect(
            connection.permissions.isShort, "The copy did not take the new sign-in, so the app still holds the old one."
        )
        await connection.close()
    }

    @Test func aCopyThatClosesWhileItTakesTheNewSignInIsShownClosed() async throws {
        let keychain = MemoryKeychain()
        _ = try keychain.signIn(to: Self.loopback, service: Self.service, scopes: OwnerAccess.scopes)
        let connection = allowingConnection(
            keychain: keychain, used: Counter(), useFailure: MarfaError.closed(message: "gone"),
            use: { driver in await driver.copy.close() })
        await connection.open()

        await #expect(throws: MarfaError.self) {
            try await connection.allowMore(flushing: UnsavedText()) { _ in try signInWithEverything(keychain) }
        }

        #expect(connection.opened == nil)
        #expect(connection.server == nil)
        guard case .failed(let reason) = connection.state else {
            Issue.record("The connection is \(connection.state), not failed.")
            return
        }
        #expect(reason == Words.accountAllowMoreClosed.string)
        #expect(
            connection.permissions.isShort,
            "The copy closed before it took the new sign-in, so the app keeps the old one.")
    }

    @Test func aCopyThatClosedWhileTheBrowserWasOpenKeepsTheNewSignIn() async throws {
        let keychain = MemoryKeychain()
        _ = try keychain.signIn(to: Self.loopback, service: Self.service, scopes: OwnerAccess.scopes)
        let used = Counter()
        let ended = Counter()
        let connection = allowingConnection(keychain: keychain, used: used, endedSignIns: ended)
        await connection.open()

        try await connection.allowMore(flushing: UnsavedText()) { _ in
            await connection.close()
            return try signInWithEverything(keychain)
        }

        #expect(used.count == 0)
        #expect(ended.count == 0, "Closing the copy signed the person out.")
        #expect(try keptCredential(keychain) != nil, "Closing the copy dropped the new sign-in.")
        #expect(connection.opened == nil)
        await connection.open()
        #expect(connection.opened != nil)
        #expect(!connection.permissions.isShort, "The copy opened again without the new sign-in.")
        await connection.close()
    }

    @Test func signingOutWhileAllowingMoreStaysSignedIn() async throws {
        let keychain = MemoryKeychain()
        _ = try keychain.signIn(to: Self.loopback, service: Self.service, scopes: OwnerAccess.scopes)
        let used = Counter()
        let connection = allowingConnection(keychain: keychain, used: used)
        await connection.open()
        var result: SignOutResult?

        try await connection.allowMore(flushing: UnsavedText()) { _ in
            #expect(connection.isAllowingMore)
            result = await connection.signOut(flushing: UnsavedText()) { _ in .signOut }
            return try signInWithEverything(keychain)
        }

        #expect(result == .stayedSignedIn(.failed(Words.signOutAllowingMore.string)))
        #expect(used.count == 1)
        #expect(connection.opened != nil)
        #expect(try keptCredential(keychain) != nil)
        await connection.close()
    }

    @Test func allowingMoreWhileSigningOutAsksNothing() async throws {
        let keychain = MemoryKeychain()
        _ = try keychain.signIn(to: Self.loopback, service: Self.service, scopes: OwnerAccess.scopes)
        let connection = allowingConnection(keychain: keychain, used: Counter())
        await connection.open()
        let text = UnsavedText()
        var asked = false
        _ = text.register("Note") { @MainActor in
            #expect(connection.isSigningOut)
            try? await connection.allowMore(flushing: UnsavedText()) { _ in
                asked = true
                throw SignInError.canceled
            }
            return .kept
        }

        _ = await connection.signOut(flushing: text) { _ in .signOut }

        #expect(!asked)
        #expect(!connection.isSigningOut)
    }

    @Test func aKeyHasNothingToAllow() async throws {
        let calls = Calls()
        let connection = Connection(
            address: address, method: .key("a-key"), stores: temporaryRoot(), services: calls.services())
        await connection.open()
        try await connection.allowMore(flushing: UnsavedText()) { _ in
            Issue.record("A key connection asked the browser.")
            throw SignInError.canceled
        }
        await connection.close()
    }

    @Test func aSignInTheBrowserCancelsAsksAgain() async throws {
        let connection = browserConnection(Calls(), keychain: MemoryKeychain())
        await connection.open()

        let result = await connection.signIn { _ in throw SignInError.canceled }

        #expect(result == .canceled)
        guard case .needsSignIn = connection.state else {
            Issue.record("The connection is \(connection.state), not waiting for a sign-in.")
            return
        }
    }

    @Test func aCanceledSignInTaskAsksAgain() async throws {
        let connection = browserConnection(Calls(), keychain: MemoryKeychain())
        await connection.open()

        let result = await connection.signIn { _ in throw CancellationError() }

        #expect(result == .canceled)
        guard case .needsSignIn = connection.state else {
            Issue.record("The connection is \(connection.state), not waiting for a sign-in.")
            return
        }
    }

    @Test func aSignInTheOwnerDoesNotAllowAsksAgainAndSaysSo() async throws {
        let connection = browserConnection(Calls(), keychain: MemoryKeychain())
        await connection.open()

        let result = await connection.signIn { _ in throw SignInError.denied }

        #expect(result == .denied)
        guard case .needsSignIn = connection.state else {
            Issue.record("The connection is \(connection.state), not waiting for a sign-in.")
            return
        }
    }

    @Test func aSignInTheServerRefusesFailsWithItsReason() async throws {
        let connection = browserConnection(Calls(), keychain: MemoryKeychain())
        await connection.open()
        let refusal = SignInError.refused(code: "invalid_client", message: "No such client")

        let result = await connection.signIn { _ in throw refusal }

        guard case .failed(let reason) = connection.state else {
            Issue.record("The connection is \(connection.state), not failed.")
            return
        }
        #expect(reason == refusal.description)
        #expect(result == .failed(reason))
    }

    @Test func aSignInThatIsGoneByOpeningAsksForOne() async throws {
        let calls = Calls()
        let connection = Connection(
            address: address, method: .key("a-key"), stores: temporaryRoot(),
            services: calls.services(openCopy: SignInError.notSignedIn))

        await connection.open()

        guard case .needsSignIn = connection.state else {
            Issue.record("The connection is \(connection.state), not waiting for a sign-in.")
            return
        }
    }

    @Test func signingOutClosesTheCopyAndEndsTheSignIn() async throws {
        let keychain = MemoryKeychain()
        _ = try keychain.signIn(to: Self.loopback, service: Self.service)
        let connection = browserConnection(Calls(), keychain: keychain)
        await connection.open()

        _ = await connection.signOut(flushing: UnsavedText(), deciding: { _ in .stay })

        guard case .needsSignIn = connection.state else {
            Issue.record("The connection is \(connection.state), not waiting for a sign-in.")
            return
        }
        let client = Authorization.Client(name: "Test", redirect: nil, scopes: [])
        let kept = try Authorization(
            server: Self.loopback, client: client, keychain: keychain.keychain, service: Self.service)
        #expect(try kept.credential() == nil)
    }

    @Test func signingOutBeforeOpeningEndsTheSignIn() async throws {
        let keychain = MemoryKeychain()
        _ = try keychain.signIn(to: Self.loopback, service: Self.service)
        let connection = browserConnection(Calls(), keychain: keychain)

        _ = await connection.signOut(flushing: UnsavedText(), deciding: { _ in .stay })

        guard case .needsSignIn = connection.state else {
            Issue.record("The connection is \(connection.state), not waiting for a sign-in.")
            return
        }
    }

    @Test func aKeyConnectionHasNothingToSignOutOf() async throws {
        let connection = Connection(
            address: address, method: .key("a-key"), stores: temporaryRoot(), services: Calls().services())
        await connection.open()

        _ = await connection.signOut(flushing: UnsavedText(), deciding: { _ in .stay })

        guard case .idle = connection.state else {
            Issue.record("The connection is \(connection.state), not idle.")
            return
        }
    }
}

struct KeychainChoiceTests {
    @Test func noGroupMeansTheDefaultKeychain() {
        #expect(AppKeychain.keychain(accessGroup: nil) == .system)
        #expect(AppKeychain.keychain(accessGroup: "") == .system)
        #expect(AppKeychain.keychain(accessGroup: "  ") == .system)
    }

    @Test func aGroupMeansTheDataProtectionKeychainInThatGroup() {
        let group = "ABCDE12345.com.example.test"
        #expect(AppKeychain.keychain(accessGroup: group) != .system)
        #expect(AppKeychain.keychain(accessGroup: group) == Keychain(accessGroup: group))
        #expect(AppKeychain.keychain(accessGroup: " \(group)\n") == Keychain(accessGroup: group))
    }

    @Test func theRedirectIsTheBundleIdentifierAsAScheme() {
        #expect(
            AppKeychain.redirect(bundleIdentifier: "com.example.test")?.absoluteString == "com.example.test:/callback")
        #expect(AppKeychain.redirect(bundleIdentifier: "com.example.test")?.scheme == "com.example.test")
    }
}
