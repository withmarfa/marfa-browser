import Foundation
import Marfa
import MarfaAPI
import Testing

@testable import OwnerPages

/// The test Marfa that `MARFA_API_URL` and `MARFA_API_KEY` name, or `nil` when they name none.
private func liveServer() -> Server? {
    let environment = ProcessInfo.processInfo.environment
    guard let address = environment["MARFA_API_URL"], let key = environment["MARFA_API_KEY"],
        let url = URL(string: address), !key.isEmpty
    else { return nil }
    return try? Server(url: url, key: key)
}

/// The Keys and Sign-ins models against a test Marfa.
///
/// They run only when `MARFA_API_URL` and `MARFA_API_KEY` name a test instance, with a key that holds every owner
/// permission. They make one key, narrow it and revoke it, and read the sign-ins; they end no sign-in and change no
/// password or passkey.
@MainActor
@Suite(.enabled(if: liveServer() != nil), .serialized, .timeLimit(.minutes(2)))
struct LiveAccessTests {
    private func context() throws -> OwnerContext {
        OwnerContext(server: try #require(liveServer()), grants: FixedGrants.everything)
    }

    @Test func aKeyIsMadeNarrowedAndRevoked() async throws {
        let keys = KeysModel(context: try context())
        await keys.reload()
        #expect(keys.problem == nil)
        let before = Set(keys.keys.map(\.id))

        keys.choices.label = "329 live test"
        keys.choices.typedSource = "329-live-test-\(UUID().uuidString.prefix(8).lowercased())"
        keys.choices.items = .read
        keys.choices.links = .read
        #expect(keys.canCreate)
        let shown = try #require(await keys.create(), "The Marfa refused the key: \(String(describing: keys.problem))")
        #expect(keys.choices.isEmpty)

        await keys.reload()
        let made = try #require(keys.keys.first { $0.id == shown.keyID })
        #expect(!before.contains(made.id))
        #expect(made.label == "329 live test")
        #expect(made.edgePermissions["*"] == .read)

        // As Give Less Access sends it.
        var narrowing = KeyNarrowing(key: made)
        narrowing.links = .none
        #expect(narrowing.takesAway)
        await keys.narrow(made, permissions: narrowing.permissions, reach: narrowing.reach)
        #expect(keys.problem == nil, "The Marfa refused to narrow the key: \(String(describing: keys.problem))")
        await keys.reload()
        let narrowed = keys.keys.first { $0.id == made.id }
        #expect(narrowed.map { KeyNarrowing.most($0.edgePermissions) } == AccessLevel.none)
        #expect(narrowed?.typePermissions == made.typePermissions)

        // Revoked whatever the narrowing did, so the test leaves no key behind.
        await keys.revoke(narrowed ?? made)
        #expect(keys.problem == nil)
        await keys.reload()
        #expect(!keys.keys.contains { $0.id == made.id })
    }

    @Test func theSignInsAreListedAndCounted() async throws {
        let account = AccountModel(context: try context())
        await account.reload()

        #expect(account.signInsFailure == nil)
        #expect(!account.signIns.isEmpty)
        #expect(account.ownSignInID != nil)
        #expect(account.signIns.contains { account.isOwn($0) })
    }
}
