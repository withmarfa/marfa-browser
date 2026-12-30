import BrowserCore
import Foundation
import Marfa
import MarfaAPI
import MarfaTesting
import TestSupport
import Testing

@testable import MarfaConnection

private let caughtUp = Date(timeIntervalSince1970: 1_000)
private let copyExpired = MarfaError.copyExpired(reason: "instance_changed", message: "expired", server: nil)

@MainActor
struct MarfaAccountTests {
    private static let address = URL(string: "https://mira.marfa.example")!

    private func openConnection() async -> Connection {
        let services = Connection.Services(
            describe: { _ in
                InstanceDescription(
                    name: "Home", version: "0.0.133", instanceId: "4c1d2e3f-5a6b-4c7d-8e9f-0a1b2c3d4e5f",
                    contract: 1, features: [])
            },
            openCopy: { _, _ in WorkingCopy.fake().copy },
            setBudget: { _, _ in })
        let connection = Connection(
            address: Self.address, method: .key("a-key"),
            stores: StoreLocation(
                root: FileManager.default.temporaryDirectory.appending(path: "account-tests-\(UUID().uuidString)")),
            services: services)
        await connection.open()
        return connection
    }

    private static let unreached = MarfaAccount.Calls(
        username: { _ in
            Issue.record("The account asked the Marfa for the username.")
            return nil
        },
        keyPermissions: { _ in
            Issue.record("The account asked the Marfa for the key's permissions.")
            return []
        },
        export: { _, destination in
            Issue.record("The account exported.")
            return (destination, .complete)
        })

    @Test func withNoMarfaOpenThereIsNoAccount() async throws {
        let account = MarfaAccount(
            connection: { nil }, sync: { nil }, signOut: {}, unsavedText: UnsavedText(), calls: Self.unreached)
        #expect(account.account == nil)
        await account.refresh()
        #expect(try await account.measureFiles() == .unmeasured)
        #expect(try await account.clearOpenedFiles() == 0)
    }

    @Test func theCopyIsMeasuredAtTheStoreOfTheOpenMarfa() async throws {
        let connection = await openConnection()
        let store = try #require(connection.openedStore)
        #expect(store.lastPathComponent == "store.sqlite")
        #expect(store.deletingLastPathComponent().lastPathComponent == "4c1d2e3f-5a6b-4c7d-8e9f-0a1b2c3d4e5f")
        let asked = Asked()
        var calls = Self.unreached
        calls.storeSize = { url in
            await asked.record(url)
            return 312_000_000
        }
        let account = MarfaAccount(
            connection: { connection }, sync: { nil }, signOut: {}, unsavedText: UnsavedText(), calls: calls)

        let size = try await account.measureCopy()
        #expect(size.bytes == 312_000_000)
        #expect(await asked.urls == [store])
    }

    @Test func aStoreThatCannotBeReadFailsRatherThanMeasuringZero() async throws {
        let connection = await openConnection()
        var calls = Self.unreached
        calls.storeSize = { _ in throw MarfaError.store(message: "unreadable") }
        let account = MarfaAccount(
            connection: { connection }, sync: { nil }, signOut: {}, unsavedText: UnsavedText(), calls: calls)

        await #expect(throws: AccountFailure.self) { try await account.measureCopy() }
    }

    @Test func withNoMarfaOpenTheCopyCannotBeMeasured() async {
        let account = MarfaAccount(
            connection: { nil }, sync: { nil }, signOut: {}, unsavedText: UnsavedText(), calls: Self.unreached)
        await #expect(throws: AccountFailure.self) { try await account.measureCopy() }
    }

    @Test func theAccountShowsTheAddressAndTheReleaseOfTheOpenMarfa() async throws {
        let connection = await openConnection()
        let account = MarfaAccount(
            connection: { connection }, sync: { nil }, signOut: {}, unsavedText: UnsavedText(), calls: Self.unreached)

        let state = try #require(account.account)
        #expect(state.host == "mira.marfa.example")
        #expect(state.version == "0.0.133")
        #expect(state.username == nil)
        #expect(state.reach == .connecting)
        #expect(state.unsent == 0)
        #expect(state.permissions == nil, "A key's permissions are unknown until the Marfa says.")
        await connection.close()
    }

    @Test func aCopyThatCannotReachItsMarfaAsksItNothing() async throws {
        let connection = await openConnection()
        let fake = WorkingCopy.fake()
        let keeper = try #require(connection.opened?.driver)
        let sync = SyncStatus(copy: fake.copy, keeper: keeper)
        let account = MarfaAccount(
            connection: { connection }, sync: { sync }, signOut: {}, unsavedText: UnsavedText(), calls: Self.unreached)

        await account.refresh()

        #expect(account.account?.reach != .reachable)
        #expect(account.account?.username == nil)
        await connection.close()
    }

    @Test func unsentChangesCountTheOnesTheMarfaDidNotTakeAsSignOutDoes() async throws {
        let connection = await openConnection()
        let fake = WorkingCopy.fake()
        let keeper = RecordingKeeper(copy: fake.copy)
        keeper.script(counts: SyncCounts(unsent: 2, waiting: 1, stuck: 3))
        let sync = SyncStatus(copy: fake.copy, keeper: keeper)
        let account = MarfaAccount(
            connection: { connection }, sync: { sync }, signOut: {}, unsavedText: UnsavedText(), calls: Self.unreached)

        let state = try #require(account.account)
        #expect(state.unsent == 5)
        #expect(state.stuck == 3)
        await connection.close()
    }

    @Test func aCopyIsFillingWhileAFillRunsOrIsDue() {
        #expect(MarfaAccount.isFilling(.needsHydration(nil), fill: nil))
        #expect(!MarfaAccount.isFilling(.following, fill: nil))
        #expect(!MarfaAccount.isFilling(.offline(MarfaError.closed(message: "gone")), fill: nil))
    }

    /// A copy that fills has its Marfa's answer, so nothing says the Marfa can't be reached meanwhile.
    @Test func aCopyThatFillsReachesItsMarfaAndSaysHowFarItIs() async throws {
        let connection = await openConnection()
        let fake = WorkingCopy.fake()
        let sync = SyncStatus(copy: fake.copy, keeper: RecordingKeeper(copy: fake.copy))
        let account = MarfaAccount(
            connection: { connection }, sync: { sync }, signOut: {}, unsavedText: UnsavedText(), calls: Self.unreached)

        fake.sendUpdate(
            CopyUpdate(
                reread: .everything, connection: .connecting, fill: FillProgress(listed: 1_200, expected: 4_800)))
        try await reach { account.account?.fill != nil }

        let state = try #require(account.account)
        #expect(state.fill == CatchUp(have: 1_200, expected: 4_800))
        #expect(state.isFilling)
        #expect(state.reach == .reachable)
        await connection.close()
    }

    @Test func aSignInThatLacksItemAccessCountsOnlyPermissionsAndStillOffersMore() async throws {
        let keychain = MemoryKeychain()
        let loopback = URL(string: "http://127.0.0.1:9")!
        let service = "com.example.account"
        _ = try keychain.signIn(
            to: loopback, service: service,
            scopes: Array(OwnerAccess.scopes.dropFirst()) + OwnerAccess.permissions.map(\.rawValue))
        let client = Authorization.Client.owner(name: "Test", redirect: AppKeychain.redirect(bundleIdentifier: service))
        let connection = Connection(
            address: loopback, method: .browser(client, keychain: keychain.keychain, service: service),
            stores: StoreLocation(
                root: FileManager.default.temporaryDirectory.appending(path: "account-tests-\(UUID().uuidString)")),
            services: Connection.Services(
                describe: { _ in
                    InstanceDescription(
                        name: "Home", version: "0.0.133", instanceId: "4c1d2e3f-5a6b-4c7d-8e9f-0a1b2c3d4e5f",
                        contract: 1, features: [])
                },
                openCopy: { _, _ in WorkingCopy.fake().copy }, setBudget: { _, _ in }))
        await connection.open()
        let account = MarfaAccount(
            connection: { connection }, sync: { nil }, signOut: {}, unsavedText: UnsavedText(), calls: Self.unreached)

        let permissions = try #require(account.account?.permissions)
        #expect(permissions.held == permissions.total, "Every permission is held.")
        #expect(permissions.notAllowed.isEmpty)
        #expect(permissions.lacksItemAccess)
        #expect(permissions.canAllowMore)
        await connection.close()
    }

    @Test func exportingWithNoMarfaSaysWhy() async {
        let account = MarfaAccount(
            connection: { nil }, sync: { nil }, signOut: {}, unsavedText: UnsavedText(), calls: Self.unreached)
        await #expect(throws: AccountFailure(reason: Words.accountNoMarfa.string)) {
            try await account.exportEverything(to: FileManager.default.temporaryDirectory.appending(path: "x.tar"))
        }
    }

    @Test func anExportTheMarfaCouldNotCheckIsNotSaidToBeSaved() async throws {
        let connection = await openConnection()
        let wanted = FileManager.default.temporaryDirectory.appending(path: "mira.tar")
        let kept = FileManager.default.temporaryDirectory.appending(path: "mira.tar.incomplete")
        let account = MarfaAccount(
            connection: { connection }, sync: { nil }, signOut: {}, unsavedText: UnsavedText(),
            calls: Self.exporting { _ in (kept, .unreadable) })

        await #expect(
            throws: AccountFailure(reason: Words.exportKeptApart(missing: nil, wanted: wanted, keptAt: kept))
        ) { try await account.exportEverything(to: wanted) }
        await connection.close()
    }

    @Test func anExportThatLacksFilesNamesWhatLacksAndWhereItIs() async throws {
        let connection = await openConnection()
        let wanted = FileManager.default.temporaryDirectory.appending(path: "mira.tar")
        let kept = FileManager.default.temporaryDirectory.appending(path: "mira.tar.incomplete")
        let account = MarfaAccount(
            connection: { connection }, sync: { nil }, signOut: {}, unsavedText: UnsavedText(),
            calls: Self.exporting { _ in (kept, .lacking([])) })

        await #expect(
            throws: AccountFailure(reason: Words.exportKeptApart(missing: 0, wanted: wanted, keptAt: kept))
        ) { try await account.exportEverything(to: wanted) }
        await connection.close()
    }

    @Test func aWholeExportIsDone() async throws {
        let connection = await openConnection()
        let wanted = FileManager.default.temporaryDirectory.appending(path: "mira.tar")
        let account = MarfaAccount(
            connection: { connection }, sync: { nil }, signOut: {}, unsavedText: UnsavedText(),
            calls: Self.exporting { destination in (destination, .complete) })

        try await account.exportEverything(to: wanted)
        await connection.close()
    }

    @Test func theWordsForAnExportKeptApartCountTheFilesAndNameBothFiles() {
        let wanted = URL(filePath: "/Users/mira/Marfa.tar")
        let kept = URL(filePath: "/private/tmp/Marfa.tar.incomplete")
        let one = Words.exportKeptApart(missing: 1, wanted: wanted, keptAt: kept)
        let many = Words.exportKeptApart(missing: 3, wanted: wanted, keptAt: kept)
        #expect(one.contains("1 file,"))
        #expect(many.contains("3 files,"))
        for text in [one, many] {
            #expect(text.contains("Marfa.tar"))
            #expect(text.contains("/private/tmp/Marfa.tar.incomplete"))
        }
    }

    private static func exporting(
        _ made: @escaping @Sendable (URL) -> (savedAt: URL, files: ArchiveFileCheck)
    ) -> MarfaAccount.Calls {
        MarfaAccount.Calls(
            username: { _ in nil }, keyPermissions: { _ in [] }, export: { _, destination in made(destination) })
    }

    @Test func signingOutIsTheAppsOwnSignOut() async {
        var signedOut = 0
        let account = MarfaAccount(
            connection: { nil }, sync: { nil }, signOut: { signedOut += 1 }, unsavedText: UnsavedText(),
            calls: Self.unreached)
        await account.signOut()
        #expect(signedOut == 1)
    }

    @Test func aCacheTheCopyCannotReadSaysWhyRatherThanShowingNothing() async throws {
        let connection = await openConnection()
        let account = MarfaAccount(
            connection: { connection }, sync: { nil }, signOut: {}, unsavedText: UnsavedText(), calls: Self.unreached)

        do {
            _ = try await account.measureFiles()
            Issue.record("The fake copy measured its cache.")
        } catch {
            #expect(!error.reason.isEmpty)
        }
        await connection.close()
    }

    @Test(arguments: [
        (CopyConnection.following, AccountReach.reachable),
        (.needsHydration(nil), .connecting),
        (.needsHydration(copyExpired), .reachable),
        (.connecting, .connecting),
        (.local, .reachable),
        (.offline(MarfaError.closed(message: "gone")), .unreachable),
        (.stopped(MarfaError.closed(message: "gone")), .unreachable),
        (.keyRefused(MarfaError.closed(message: "gone")), .signInRefused),
        (.closed, .unreachable),
    ])
    func eachSyncStateIsAReach(connection: CopyConnection, reach: AccountReach) {
        #expect(MarfaAccount.reach(connection) == reach)
    }

    /// The pages and the account read one mapping: each copy state gives one owner connection, and the reach follows it.
    @Test(arguments: [
        (CopyConnection.following, OwnerConnection.connected),
        (.needsHydration(nil), .opening),
        (.connecting, .opening),
        (.needsHydration(copyExpired), .connected),
        (.local, .connected),
        (.offline(MarfaError.closed(message: "gone")), .notAnswering(lastAnswered: caughtUp)),
        (.stopped(MarfaError.closed(message: "gone")), .notAnswering(lastAnswered: caughtUp)),
        (.keyRefused(MarfaError.closed(message: "gone")), .signedOut),
        (.closed, .notConnected),
    ])
    func eachSyncStateIsOneOwnerConnection(connection: CopyConnection, owner: OwnerConnection) {
        #expect(MarfaAccount.ownerConnection(connection, lastCaughtUp: caughtUp) == owner)
    }

    /// Clear removes nothing while a file waits to be sent, though the cache holds it, and what it would remove is
    /// unknown while the queue can't be read.
    @Test(arguments: [(UInt64?(0), Int64?(0)), (3_500, 3_500), (nil, nil)])
    func openedFilesAreWhatClearRemoves(removable: UInt64?, opened: Int64?) {
        let cache = FileCache(
            setting: .default, budget: nil, held: 5_000, heldUnreadable: nil, removable: removable,
            volumeUnreadable: false, backupMarkFailure: nil,
            attachments: KeptAttachments(
                held: 1, heldBytes: 1_200, partialBytes: 300, notHeld: 0, notHeldBytes: 0, notHeldByReason: []))
        #expect(MarfaAccount.sizes(of: cache) == FileSizes(attachments: 1_200, opened: opened))
    }
}

private actor Asked {
    private(set) var urls: [URL] = []
    func record(_ url: URL) { urls.append(url) }
}
