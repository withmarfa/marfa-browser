import AuthenticationServices
import BrowserCore
import Foundation
import Marfa
import SwiftUI

/// The Marfa and the grants every model of one copy reads.
///
/// The app renews them when the owner signs in again, so the models that were lent the context read the new credential
/// without being made again.
@MainActor
final class OwnerLease {
    var server: Server
    var grants: any OwnerGrants
    /// The OAuth client of the app's sign-in, or `nil` for a key; a renewal may change it.
    var clientID: String?

    init(server: Server, grants: any OwnerGrants, clientID: String? = nil) {
        self.server = server
        self.grants = grants
        self.clientID = clientID
    }
}

/// What a model of the owner's pages is lent: the Marfa to call, what the credential may do, and the way to ask the owner
/// for more.
///
/// A model reaches nothing else, so a test scripts all of it.
@MainActor
struct OwnerContext {
    let lease: OwnerLease
    var server: Server { lease.server }
    var grants: any OwnerGrants { lease.grants }
    /// The Marfa the page was shown for.
    ///
    /// A write sent with it is refused when another Marfa answers at the address.
    let instanceID: String?
    /// The OAuth client ID of the app's own sign-in, or `nil` when the Marfa is reached with a key.
    ///
    /// It tells this app's own grant and the webhooks it made from other apps' and keys'.
    var clientID: String? { lease.clientID }
    /// Asks the owner to sign in again and allow `permissions`.
    ///
    /// It answers when the owner has decided.
    let allowMore: @MainActor (Set<InstancePermission>) async -> Void
    /// The app's list of text fields to save before it quits, closes a window or signs out.
    let unsaved: UnsavedText?
    /// How the owner confirms it is them, where the app lent its own way; otherwise the sheet the page passes.
    private let confirm: (@MainActor (UInt64) async throws(MarfaError) -> Void)?

    /// - Parameter confirm: how the owner confirms it is them, for a test or an app with its own sheet. With none, the owner
    ///   confirms through the `WebAuthenticationSession` a page passes to ``confirmItsYou(using:maxAgeSeconds:)``; a key
    ///   has no sign-in to confirm and is refused.
    init(
        server: Server, grants: any OwnerGrants, instanceID: String? = nil, clientID: String? = nil,
        allowMore: @escaping @MainActor (Set<InstancePermission>) async -> Void = { _ in },
        unsaved: UnsavedText? = nil,
        confirm: (@MainActor (UInt64) async throws(MarfaError) -> Void)? = nil
    ) {
        self.init(
            lease: OwnerLease(server: server, grants: grants, clientID: clientID), instanceID: instanceID,
            allowMore: allowMore, unsaved: unsaved, confirm: confirm)
    }

    init(
        lease: OwnerLease, instanceID: String? = nil,
        allowMore: @escaping @MainActor (Set<InstancePermission>) async -> Void = { _ in },
        unsaved: UnsavedText? = nil,
        confirm: (@MainActor (UInt64) async throws(MarfaError) -> Void)? = nil
    ) {
        self.lease = lease
        self.instanceID = instanceID
        self.allowMore = allowMore
        self.unsaved = unsaved
        self.confirm = confirm
    }

    /// How recently the owner must have signed in for ``confirmItsYou(using:maxAgeSeconds:)`` to take their sign-in as it is.
    ///
    /// The Marfa asks again once a sign-in is more than 900 seconds old, so a sign-in confirmed within this grace still
    /// has ten minutes or more to run, and the owner is not asked again within a few minutes.
    static let recentSignInGrace: UInt64 = 300

    /// Has the owner confirm it is them, for the acts the Marfa allows only after a recent sign-in: restoring a backup or
    /// an archive, moving the sign-in address, allowing private addresses, changing where files and backups go, writing a
    /// type's guidance, and making a connector host's link.
    ///
    /// An act that is one call goes through ``callConfirming(with:_:)``, which calls this. A page calls it itself when a
    /// failure ``OwnerFailure/offersConfirmation``, and then does the act again; or before such an act whose write rests
    /// on what the page read, then reads, then writes. A sign-in younger than `maxAgeSeconds` is taken as it is, with no
    /// password or passkey asked. It answers why the owner did not confirm, or `nil` when they did.
    ///
    /// A page passes its `webAuthenticationSession`, which shows the sign-in over the page's window: the server the app
    /// lends is not set up to confirm by itself. The confirmed sign-in is kept for the credential, so the page's next calls
    /// send it. A server made from a key answers ``OwnerFailure/appSignInRequired``, since a key has no sign-in to confirm.
    func confirmItsYou(
        using session: WebAuthenticationSession? = nil, maxAgeSeconds: UInt64 = recentSignInGrace
    ) async -> OwnerFailure? {
        do {
            if let confirm {
                try await confirm(maxAgeSeconds)
            } else if let session {
                try await server.confirming(using: session).confirmSignIn(maxAgeSeconds: maxAgeSeconds)
            } else {
                try await server.confirmSignIn(maxAgeSeconds: maxAgeSeconds)
            }
            return nil
        } catch {
            return OwnerFailure(error)
        }
    }

    /// Whether the owner approved `permission`.
    func allowance(of permission: InstancePermission) -> OwnerAllowance {
        grants.grants(permission) == false ? .notApproved(permission) : .allowed
    }

    /// Runs one call and says how it ended in the owner's words.
    func call<Value: Sendable>(
        _ work: (Server) async throws(MarfaError) -> Value
    ) async -> Result<Value, OwnerFailure> {
        do {
            return .success(try await work(server))
        } catch {
            return .failure(classified(OwnerFailure(error)))
        }
    }

    /// Runs one call that the Marfa may allow only after a recent sign-in: when it asks for one, the owner confirms it is
    /// them through `session`, and the same call goes once more.
    ///
    /// A second challenge is a failure, so the owner is asked at most once for each act they start. An act canceled while
    /// they confirm is not sent again. A call already sent goes on to its answer even so, because the Marfa can do what
    /// it asks whether or not the app still listens.
    func callConfirming<Value: Sendable>(
        with session: WebAuthenticationSession?, _ work: @escaping @Sendable (Server) async throws(MarfaError) -> Value
    ) async -> Result<Value, OwnerFailure> {
        func send() async -> Result<Value, OwnerFailure> {
            guard !Task.isCancelled else { return .failure(.notConfirmed) }
            return await Task { await call(work) }.value
        }
        let answer = await send()
        guard case .failure(.confirmationNeeded) = answer, !Task.isCancelled else { return answer }
        if let failure = await confirmItsYou(using: session) { return .failure(failure) }
        return await send()
    }

    /// Runs one call whose errors the package does not type, and says how it ended in the owner's words.
    func callAny<Value: Sendable>(
        _ work: (Server) async throws -> Value
    ) async -> Result<Value, OwnerFailure> {
        do {
            return .success(try await work(server))
        } catch let error as MarfaError {
            return .failure(classified(OwnerFailure(error)))
        } catch let error as URLError where Self.offlineCodes.contains(error.code) {
            return .failure(.offline)
        } catch {
            return .failure(
                .failed(Words.failureUnreadableAnswer.string))
        }
    }

    private static let offlineCodes: Set<URLError.Code> = [
        .notConnectedToInternet, .networkConnectionLost, .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed,
        .timedOut, .dataNotAllowed, .internationalRoamingOff,
    ]

    /// Tells a missing permission that signing in again could give from one it could not: a permission the sign-in
    /// already holds, or a scope that is no owner permission when the sign-in is known to hold every scope an owner
    /// sign-in asks for.
    ///
    /// A scope such as `common.ticket:write` comes from an owner scope such as `content:write`, which the owner may have
    /// left out, so while that is not known to be held, signing in again may give it.
    func classified(_ failure: OwnerFailure) -> OwnerFailure {
        guard case .notPermitted(let name?) = failure else { return failure }
        if let permission = InstancePermission(rawValue: name) {
            return grants.grants(permission) == true ? .notCuredBySignIn(name) : failure
        }
        let holdsOwnerScopes = OwnerAccess.scopes.allSatisfy { grants.holds(scope: $0) == true }
        return holdsOwnerScopes ? .notCuredBySignIn(name) : failure
    }

    /// Asks the owner for what a refused call lacked.
    ///
    /// Only an action the owner took asks. A page that is only reading says what is missing and lets them choose.
    func askForMore(_ failure: OwnerFailure) async {
        guard case .notPermitted(let name) = failure else { return }
        let asked = name.flatMap(InstancePermission.init(rawValue:)).map { Set([$0]) } ?? []
        await allowMore(asked)
    }
}
