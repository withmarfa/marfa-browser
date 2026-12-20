import Foundation
import Marfa
import MarfaAPI
import Synchronization
import Testing

@testable import OwnerPages

/// The model side of the server's recent sign-in rule: the acts that need one say so, and the owner confirms it is them.
@Suite(.timeLimit(.minutes(1)))
@MainActor
struct ConfirmItsYouTests {
    @Test func confirmingAsksTheOwnerOnceWithAFewMinutesGrace() async throws {
        let scripted = try await ScriptedMarfa.start { _ in .refusal(404, "not_found") }
        defer { scripted.stop() }
        let ages = Mutex<[UInt64]>([])
        let context = OwnerContext(
            server: try scripted.server(), grants: FixedGrants.everything,
            confirm: { age throws(MarfaError) in ages.withLock { $0.append(age) } })

        #expect(await context.confirmItsYou() == nil)
        #expect(ages.withLock { $0 } == [OwnerContext.recentSignInGrace])
        #expect(OwnerContext.recentSignInGrace > 0 && OwnerContext.recentSignInGrace < 900)
    }

    @Test func anOwnerWhoClosesOrDeclinesTheSheetIsNotConfirmed() async throws {
        let scripted = try await ScriptedMarfa.start { _ in .refusal(404, "not_found") }
        defer { scripted.stop() }
        let closed = OwnerContext(
            server: try scripted.server(), grants: FixedGrants.everything,
            confirm: { _ throws(MarfaError) in throw .canceled(message: "closed") })
        let declined = OwnerContext(
            server: try scripted.server(), grants: FixedGrants.everything,
            confirm: { _ throws(MarfaError) in
                throw .forbidden(code: "access_denied", message: "the owner did not approve the sign-in", server: nil)
            })

        #expect(await closed.confirmItsYou() == .notConfirmed)
        #expect(await declined.confirmItsYou() == .notConfirmed)
    }

    @Test func aKeyHasNoSignInToConfirm() async throws {
        let scripted = try await ScriptedMarfa.start { _ in .refusal(404, "not_found") }
        defer { scripted.stop() }
        let context = OwnerContext(server: try scripted.server(), grants: FixedGrants.everything)

        let failure = await context.confirmItsYou()

        #expect(failure == .appSignInRequired)
        #expect(failure?.offersSignIn == true)
        #expect(scripted.requests.isEmpty)
    }
}
