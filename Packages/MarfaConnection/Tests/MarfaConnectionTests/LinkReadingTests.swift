import BrowserCore
import Foundation
import Marfa
import MarfaTesting
import Testing

@testable import MarfaConnection

private let address = URL(string: "https://marfa.example.com")!
private let instance = "0b8a1c2e-5d3f-4a6b-9c7d-1e2f3a4b5c6d"

@MainActor
struct LinkReadingTests {
    private func connection(_ method: SignInMethod = .key("a-key")) -> Connection {
        let services = Connection.Services(
            describe: { _ in
                InstanceDescription(name: "Home", version: "0.0.1", instanceId: instance, contract: 1, features: [])
            },
            openCopy: { _, _ in Fixtures.fake([]).copy })
        let stores = StoreLocation(
            root: FileManager.default.temporaryDirectory.appending(path: "link-reading-tests-\(UUID().uuidString)"))
        return Connection(address: address, method: method, stores: stores, services: services)
    }

    @Test func noConnectionIsNotSignedIn() {
        #expect(ConnectionStanding(nil) == .notSignedIn)
    }

    @Test func aConnectionThatHasTriedNothingIsOpening() {
        #expect(ConnectionStanding(connection()) == .opening)
    }

    @Test func aConnectionThatIsConnectingIsOpening() {
        #expect(ConnectionStanding(Connection.State.connecting) == .opening)
    }

    @Test func aConnectionThatWantsASignInIsNotSignedIn() async {
        let client = Authorization.Client(
            name: "Test", redirect: AppKeychain.redirect(bundleIdentifier: "com.example.test"), scopes: ["content:read"]
        )
        let connection = connection(
            .browser(client, keychain: MemoryKeychain().keychain, service: "com.example.test"))
        await connection.open()
        #expect(ConnectionStanding(connection) == .notSignedIn)
    }

    @Test func aConnectionThatFailedHasFailed() {
        #expect(ConnectionStanding(Connection.State.failed("The Marfa did not answer.")) == .failed)
    }

    @Test func anOpenConnectionNamesItsInstanceAndAddress() async {
        let connection = connection()
        await connection.open()
        #expect(ConnectionStanding(connection) == .open(instanceID: instance, address: address))
        await connection.close()
    }

    @Test func noCopyHoldsNothing() async {
        #expect(await CopyHolding.of("a", in: nil) == .notHeld)
    }

    @Test func anItemTheCopyHoldsIsHeldInItsState() async {
        let fake = Fixtures.fake([Fixtures.item("a"), Fixtures.item("b", state: .trashed)])
        #expect(await CopyHolding.of("a", in: fake.copy) == .held(.active))
        #expect(await CopyHolding.of("b", in: fake.copy) == .held(.trashed))
    }

    @Test func anItemAWholeCopyDoesNotHoldIsNotHeld() async {
        let fake = Fixtures.fake([Fixtures.item("a")])
        #expect(await CopyHolding.of("missing", in: fake.copy) == .notHeld)
    }

    @Test func anItemACopyStillFillingDoesNotHoldYetIsStillFilling() {
        #expect(CopyHolding(found: Rows([], completeness: .partial)) == .stillFilling)
        #expect(CopyHolding(found: Rows([Fixtures.item("a")], completeness: .partial)) == .held(.active))
    }

    @Test func aCopyThatCannotBeReadSaysWhy() async {
        let fake = Fixtures.fake([Fixtures.item("a")])
        await fake.copy.close()
        #expect(await CopyHolding.of("a", in: fake.copy) == .unreadable(reason: ErrorWords.copyClosed))
    }
}
