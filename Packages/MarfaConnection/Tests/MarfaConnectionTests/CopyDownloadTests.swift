import BrowserCore
import Foundation
import Marfa
import MarfaTesting
import Synchronization
import TestSupport
import Testing

@testable import MarfaConnection

/// A download that ends when the test lets it, or when its task is canceled, as the package's does.
///
/// The package's own tests cover what a download does to the copy and that every change not sent outlives it, a cancel
/// of it and a sign-out after one: the in-memory copy can't be filled again.
@MainActor
private final class HeldDownload {
    let gate = Gate()
    private(set) var isRunning = false
    private let refusal: MarfaError?

    init(refusal: MarfaError? = nil) {
        self.refusal = refusal
    }

    /// One refused at once.
    static func refused(_ refusal: MarfaError) -> HeldDownload {
        let download = HeldDownload(refusal: refusal)
        download.gate.open()
        return download
    }

    /// One refused at once, because only a fill that empties the copy first will do.
    static func refusedInPlace() -> HeldDownload {
        refused(.copyExpired(reason: "cursor_expired", message: "core", server: nil))
    }

    func run() async throws {
        isRunning = true
        defer { isRunning = false }
        guard await gate.wait() else { throw MarfaError.canceled(message: "The task was canceled.") }
        if let refusal { throw refusal }
    }
}

@MainActor
struct CopyDownloadTests {
    private nonisolated static let instance = "0b8a1c2e-5d3f-4a6b-9c7d-1e2f3a4b5c6d"
    private static let address = URL(string: "http://127.0.0.1:9")!
    private static let service = "com.example.download"

    private let keychain = MemoryKeychain()
    private let stores = StoreLocation(
        root: FileManager.default.temporaryDirectory.appending(path: "download-tests-\(UUID().uuidString)"))
    private let fake = WorkingCopy.fake()
    private let text = UnsavedText()

    private func signIn() throws -> Credential { try keychain.signIn(to: Self.address, service: Self.service) }

    private func open(
        _ download: HeldDownload, startOver: HeldDownload = HeldDownload(),
        describe: (@Sendable () async throws -> InstanceDescription)? = nil,
        useServer: @escaping @Sendable () async -> Void = {}
    ) async throws -> Connection {
        _ = try signIn()
        let client = Authorization.Client.owner(
            name: "Test", redirect: AppKeychain.redirect(bundleIdentifier: Self.service))
        let copy = fake.copy
        let connection = Connection(
            address: Self.address, method: .browser(client, keychain: keychain.keychain, service: Self.service),
            stores: stores,
            services: Connection.Services(
                describe: { _ in try await describe?() ?? Self.description(Self.instance) },
                openCopy: { _, _ in copy }, setBudget: { _, _ in }, endSignIn: { _ in .endedAtServer },
                useServer: { _, _ in await useServer() }, downloadAgain: { _ in try await download.run() },
                startOver: { _ in try await startOver.run() }))
        await connection.open()
        return connection
    }

    private nonisolated static func description(_ instance: String) -> InstanceDescription {
        InstanceDescription(name: "Home", version: "0.0.1", instanceId: instance, contract: 1, features: [])
    }

    private func start(_ download: HeldDownload, on connection: Connection) async throws {
        connection.downloadAgain(registering: text)
        try await reach { download.isRunning }
    }

    @Test func asksWhileADownloadRunsShareIt() async throws {
        let download = HeldDownload()
        let connection = try await open(download)
        try await start(download, on: connection)

        connection.downloadAgain(registering: text)
        #expect(connection.download == .running)
        download.gate.open()

        #expect(await eventually { connection.download == .idle })
        #expect(download.gate.arrivals == 1)
        #expect(!text.hasWork)
        await connection.close()
    }

    private nonisolated static let refusals: [(MarfaError, DownloadAgain)] = [
        (.network(message: "core"), .failed(Words.downloadCantReach.string)),
        (.unauthorized(code: "invalid_key", message: "core", server: nil), .failed(Words.downloadSignInRefused.string)),
        (
            .copyExpired(reason: "credential_ended", message: "core", server: nil),
            .failed(Words.downloadSignInRefused.string)
        ),
        (
            .forbidden(code: "type_not_permitted", message: "core", server: nil),
            .failed(Words.downloadNotAllowed.string)
        ),
        (.storageFull(message: "core"), .failed(Words.downloadStorageFull.string)),
        (
            .rateLimited(code: "slow", message: "core", retryAfterSeconds: 1, server: nil),
            .failed(Words.downloadStopped.string)
        ),
        (.copyExpired(reason: "cursor_expired", message: "core", server: nil), .failed(Words.downloadStopped.string)),
    ]

    @Test(arguments: refusals, [false, true])
    func aRefusalSaysWhatToDo(refused: (MarfaError, DownloadAgain), startsOver: Bool) async throws {
        let (refusal, state) = refused
        let download = startsOver ? HeldDownload.refusedInPlace() : .refused(refusal)
        let connection = try await open(download, startOver: .refused(refusal))
        connection.downloadAgain(registering: text)

        #expect(await eventually { connection.download == state })
        #expect(!text.hasWork)
        await connection.close()
        #expect(connection.download == .idle)
    }

    @Test func aCopyThatHasToBeEmptiedIsDownloadedFromTheStartAtOnce() async throws {
        let startOver = HeldDownload()
        let connection = try await open(.refusedInPlace(), startOver: startOver)
        try await start(startOver, on: connection)
        #expect(connection.download == .startsOver)
        #expect(text.hasWork)

        connection.downloadAgain(registering: text)
        startOver.gate.open()
        #expect(await eventually { connection.download == .idle })
        #expect(startOver.gate.arrivals == 1)
        #expect(!text.hasWork)
        await connection.close()
    }

    /// What the driver's own try says once it gets somewhere: more is listed, or the copy is whole.
    private nonisolated static let progress = [
        CopyUpdate(reread: .everything, connection: owed, fill: FillProgress(listed: 1000, expected: nil)),
        CopyUpdate(reread: .everything, connection: .following),
    ]
    private nonisolated static let owed = CopyConnection.needsHydration(
        .copyExpired(reason: "catchup_too_old", message: "core", server: nil))

    @Test(arguments: progress)
    func whatARefusalSaysHoldsUntilTheCopyGoesOnByItself(update: CopyUpdate) async throws {
        let connection = try await open(.refused(.network(message: "core")))
        connection.downloadAgain(registering: text)
        try await reach { connection.download != .running }
        let refused = connection.download

        // The driver tries by itself, and is refused too.
        let begun = CopyUpdate(
            reread: .everything, connection: Self.owed, fill: FillProgress(listed: 500, expected: nil))
        for update in [begun, CopyUpdate(reread: .everything, connection: Self.owed), begun] { fake.sendUpdate(update) }
        #expect(await !eventually(timeout: .milliseconds(300)) { connection.download != refused })

        fake.sendUpdate(update)
        #expect(await eventually { connection.download == .idle })
        await connection.close()
    }

    enum Ending: CaseIterable, Sendable {
        case cancel, close, signOut, quit
    }

    @Test(arguments: Ending.allCases, [false, true])
    func whatWaitsForADownloadCancelsItFirst(ending: Ending, startsOver: Bool) async throws {
        let download = HeldDownload()
        let connection = try await open(startsOver ? .refusedInPlace() : download, startOver: download)
        try await start(download, on: connection)
        var runningAsTextSaved: Bool?
        _ = text.register("Note") {
            runningAsTextSaved = download.isRunning
            return .kept
        }

        switch ending {
        case .cancel: await connection.cancelDownload()
        case .close: await connection.close()
        case .signOut:
            _ = await connection.signOut(flushing: text) { _ in .signOut }
            #expect(runningAsTextSaved == false)
        case .quit: #expect(await text.finishWork().isEmpty)
        }

        #expect(!download.isRunning)
        #expect(connection.download == .idle)
        #expect(!text.hasWork)
        await connection.close()
    }

    @Test func aNewSignInCancelsTheDownloadBeforeTheCopyTakesIt() async throws {
        let download = HeldDownload()
        let runningAsTaken = Mutex<Bool?>(nil)
        let connection = try await open(
            download,
            useServer: {
                let isRunning = await download.isRunning
                runningAsTaken.withLock { $0 = isRunning }
            })
        try await start(download, on: connection)

        try await connection.allowMore(flushing: text) { _ in try signIn() }

        #expect(runningAsTaken.withLock { $0 } == false)
        await connection.close()
    }

    @Test func aDifferentMarfaAtTheAddressCancelsTheDownload() async throws {
        try stores.remember(.init(id: Self.instance, name: "Home"), at: Self.address)
        let download = HeldDownload()
        let answers = Gate()
        let connection = try await open(
            download,
            describe: {
                await answers.wait()
                return Self.description("4c1d2e3f-5a6b-4c7d-8e9f-0a1b2c3d4e5f")
            })
        try await start(download, on: connection)

        answers.open()
        await connection.settled()

        #expect(connection.opened == nil)
        #expect(!download.isRunning)
    }
}
