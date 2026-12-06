import BrowserCore
import Foundation
import Marfa
import MarfaTesting
import Testing

@testable import MarfaConnection

private let address = URL(string: "https://marfa.example.com")!
private let instance = "0b8a1c2e-5d3f-4a6b-9c7d-1e2f3a4b5c6d"

@MainActor
struct SignOutTests {
    private func open(_ fake: FakeCopy, keeper: RecordingKeeper = RecordingKeeper()) async -> Connection {
        let services = Connection.Services(
            describe: { _ in
                InstanceDescription(
                    name: "Home", version: "0.0.1", instanceId: instance, contract: 1, features: [])
            },
            openCopy: { _, _ in fake.copy }, keeper: { _ in keeper })
        let stores = StoreLocation(
            root: FileManager.default.temporaryDirectory.appending(path: "signout-tests-\(UUID().uuidString)"))
        let connection = Connection(address: address, method: .key("a-key"), stores: stores, services: services)
        await connection.open()
        return connection
    }

    private func unsentFake() async throws -> FakeCopy {
        let fake = Fixtures.fake([Fixtures.item("a", title: "A")])
        fake.verdict = { _ in nil }
        _ = try await fake.copy.items.update("a", Edit(properties: ["title": .string("typed")], baseVersion: 1))
        return fake
    }

    private func isOpen(_ connection: Connection) -> Bool {
        if case .open = connection.state { true } else { false }
    }

    @Test func withNothingUnsentItSignsOutWithoutAsking() async throws {
        let connection = await open(Fixtures.fake([Fixtures.item("a")]))
        var asked = false
        let result = await connection.signOut(flushing: UnsavedText()) { _ in
            asked = true
            return .stay
        }
        #expect(result == .signedOut(kept: 0, discarded: 0))
        #expect(!asked)
        #expect(!isOpen(connection))
    }

    @Test func textThatCannotBeKeptStopsTheSignOutBeforeAnythingElse() async throws {
        let connection = await open(try await unsentFake())
        let text = UnsavedText()
        _ = text.register("Note") { .failed(reason: "The disk is full.") }
        var asked = false
        let result = await connection.signOut(flushing: text) { _ in
            asked = true
            return .discard
        }
        guard case .stayedSignedIn(.textNotKept(let report)) = result else {
            Issue.record("The result was \(result).")
            return
        }
        #expect(report.failures.first?.reason == "The disk is full.")
        #expect(!asked)
        #expect(isOpen(connection))
    }

    @Test func textIsFlushedBeforeTheQueueIsRead() async throws {
        let fake = Fixtures.fake([Fixtures.item("a", title: "A")])
        fake.verdict = { _ in nil }
        let connection = await open(fake)
        let text = UnsavedText()
        _ = text.register("Note") { @MainActor in
            _ = try? await fake.copy.items.update("a", Edit(properties: ["title": .string("flushed")], baseVersion: 1))
            return .kept
        }
        var seen = 0
        let result = await connection.signOut(flushing: text) { unsent in
            seen = unsent.count
            return .stay
        }
        #expect(seen == 1)
        #expect(result == .stayedSignedIn(.chose))
    }

    @Test func unsentWritesAreListedAndTheCallerDecides() async throws {
        let connection = await open(try await unsentFake())
        var listed: [HeldWrite] = []
        let result = await connection.signOut(flushing: UnsavedText()) { unsent in
            listed = unsent
            return .stay
        }
        #expect(result == .stayedSignedIn(.chose))
        #expect(listed.count == 1)
        #expect(listed.first?.itemID == "a")
        #expect(listed.first?.standing == .waiting)
        #expect(isOpen(connection))
    }

    @Test func keepingTheCopyLeavesTheWritesInIt() async throws {
        let fake = try await unsentFake()
        let connection = await open(fake)
        let result = await connection.signOut(flushing: UnsavedText()) { _ in .keepCopy }
        #expect(result == .signedOut(kept: 1, discarded: 0))
        #expect(fake.writes.count == 1)
        #expect(!isOpen(connection))
    }

    @Test func sendingFirstAsksAgainAboutWhatIsLeft() async throws {
        let fake = try await unsentFake()
        let keeper = RecordingKeeper()
        let connection = await open(fake, keeper: keeper)
        var rounds: [Int] = []
        let result = await connection.signOut(flushing: UnsavedText()) { unsent in
            rounds.append(unsent.count)
            return rounds.count == 1 ? .sendFirst : .stay
        }
        #expect(keeper.sends == 1)
        #expect(rounds == [1, 1])
        #expect(result == .stayedSignedIn(.chose))
    }

    @Test func sendingFirstThatWorksSignsOutWithNothingLeft() async throws {
        let fake = Fixtures.fake([Fixtures.item("a", title: "A")])
        _ = try await fake.copy.items.update("a", Edit(properties: ["title": .string("typed")], baseVersion: 1))
        let services = Connection.Services(
            describe: { _ in
                InstanceDescription(
                    name: "Home", version: "0.0.1", instanceId: instance, contract: 1, features: [])
            },
            openCopy: { _, _ in fake.copy })
        let stores = StoreLocation(
            root: FileManager.default.temporaryDirectory.appending(path: "signout-tests-\(UUID().uuidString)"))
        let connection = Connection(address: address, method: .key("a-key"), stores: stores, services: services)
        await connection.open()
        let result = await connection.signOut(flushing: UnsavedText()) { _ in .sendFirst }
        #expect(result == .signedOut(kept: 0, discarded: 0))
    }

    @Test func discardingTakesOutARefusedWriteAndKeepsWhatCannotBeTakenOut() async throws {
        let fake = Fixtures.fake([Fixtures.item("a", title: "A"), Fixtures.item("b", title: "B")])
        fake.verdict = { write in write.itemId == "a" ? .refused(Refusal(reason: "validation_error")) : nil }
        _ = try await fake.copy.items.update("a", Edit(properties: ["title": .string("x")], baseVersion: 1))
        _ = try await fake.copy.items.update("b", Edit(properties: ["title": .string("y")], baseVersion: 1))
        _ = try await fake.copy.queue.drain()
        let connection = await open(fake)

        let result = await connection.signOut(flushing: UnsavedText()) { _ in .discard }

        #expect(result == .signedOut(kept: 1, discarded: 1))
    }

    @Test func aQueueThatCannotBeReadStopsTheSignOut() async throws {
        let fake = Fixtures.fake([])
        let connection = await open(fake)
        await fake.copy.close()
        let result = await connection.signOut(flushing: UnsavedText()) { _ in .keepCopy }
        guard case .stayedSignedIn(.failed) = result else {
            Issue.record("The result was \(result).")
            return
        }
    }
}

@MainActor
struct PermissionsTests {
    private let service = "com.example.test"
    private let loopback = URL(string: "http://127.0.0.1:9")!

    @Test func aSignInThatHoldsEverythingIsNotShort() throws {
        let keychain = MemoryKeychain()
        let credential = try keychain.signIn(
            to: loopback, service: service, scopes: OwnerAccess.scopes + OwnerAccess.permissions.map(\.rawValue))
        let permissions = OwnerPermissions(credential: credential)
        #expect(!permissions.isShort)
        #expect(permissions.words == nil)
        #expect(permissions.grants(.keysManage) == true)
    }

    @Test func aSignInThatLeavesOutAPermissionSaysWhichAndHowToMendIt() throws {
        let keychain = MemoryKeychain()
        let granted = OwnerAccess.permissions.filter { $0 != .backupsManage }
        let credential = try keychain.signIn(
            to: loopback, service: service, scopes: OwnerAccess.scopes + granted.map(\.rawValue))
        let permissions = OwnerPermissions(credential: credential)
        #expect(permissions.grants(.backupsManage) == false)
        #expect(permissions.grants(.keysManage) == true)
        #expect(permissions.missing == [.backupsManage])
        #expect(permissions.words?.contains("managing backups") == true)
        #expect(permissions.words?.contains("sign in again") == true)
    }

    @Test func aKeyDoesNotSayWhatItHolds() {
        let permissions = OwnerPermissions.unknown
        #expect(permissions.grants(.keysManage) == nil)
        #expect(!permissions.isShort)
        #expect(permissions.words == nil)
    }

    @Test func aConnectionKnowsWhatItsKeptSignInHolds() async throws {
        let keychain = MemoryKeychain()
        _ = try keychain.signIn(to: loopback, service: service, scopes: OwnerAccess.scopes)
        let client = Authorization.Client.owner(
            name: "Test", redirect: AppKeychain.redirect(bundleIdentifier: service))
        let connection = Connection(
            address: loopback, method: .browser(client, keychain: keychain.keychain, service: service),
            stores: StoreLocation(
                root: FileManager.default.temporaryDirectory.appending(path: "perm-tests-\(UUID().uuidString)")),
            services: Connection.Services(
                describe: { _ in
                    InstanceDescription(
                        name: "Home", version: "0.0.1", instanceId: "0b8a1c2e-5d3f-4a6b-9c7d-1e2f3a4b5c6d",
                        contract: 1, features: [])
                },
                openCopy: { _, _ in WorkingCopy.fake().copy }))
        await connection.open()
        #expect(connection.permissions.isShort)
        #expect(connection.permissions.grants(.keysManage) == false)
        await connection.close()
    }
}
