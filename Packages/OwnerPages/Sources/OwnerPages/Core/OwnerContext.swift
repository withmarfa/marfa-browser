import BrowserCore
import Foundation
import Marfa

/// What a model of the owner's pages is lent: the Marfa to call, what the credential may do, and the way to ask the owner
/// for more.
///
/// A model reaches nothing else, so a test scripts all of it.
@MainActor
public struct OwnerContext {
    public let server: Server
    public let grants: any OwnerGrants
    /// The Marfa the page was shown for.
    ///
    /// A write sent with it is refused when another Marfa answers at the address.
    public let instanceID: String?
    /// The OAuth client ID of the app's own sign-in, or `nil` when the Marfa is reached with a key.
    ///
    /// It tells the webhooks and keys this app made from the ones other apps made.
    public let clientID: String?
    /// Asks the owner to sign in again and allow `permissions`.
    ///
    /// It answers when the owner has decided.
    public let allowMore: @MainActor (Set<InstancePermission>) async -> Void
    /// The app's list of text fields to save before it quits, closes a window or signs out.
    public let unsaved: UnsavedText?
    /// How the owner confirms it is them, where the app lent its own way; otherwise the server's.
    private let confirm: (@MainActor (UInt64) async throws(MarfaError) -> Void)?

    /// - Parameter confirm: how the owner confirms it is them. It defaults to the server's own
    ///   `confirmSignIn(maxAgeSeconds:)`, which works once the app builds the server with `Server.confirming(...)`; a key
    ///   has no sign-in to confirm and is refused.
    public init(
        server: Server, grants: any OwnerGrants, instanceID: String? = nil, clientID: String? = nil,
        allowMore: @escaping @MainActor (Set<InstancePermission>) async -> Void = { _ in },
        unsaved: UnsavedText? = nil,
        confirm: (@MainActor (UInt64) async throws(MarfaError) -> Void)? = nil
    ) {
        self.server = server
        self.grants = grants
        self.instanceID = instanceID
        self.clientID = clientID
        self.allowMore = allowMore
        self.unsaved = unsaved
        self.confirm = confirm
    }

    /// Has the owner confirm it is them, before an action that needs a sign-in from the last few minutes.
    ///
    /// Call it first, then read, then write: the server asks for a recent sign-in on these calls, and a call it
    /// challenges is sent again as it was, over anything changed while the sheet showed. It answers why the owner did not
    /// confirm, or `nil` when they did. A server made from a key answers ``OwnerFailure/appSignInRequired``.
    ///
    /// The app builds its server with `Server.confirming(...)`, or this answers that the server was not set up for it.
    public func confirmItsYou(maxAgeSeconds: UInt64 = 0) async -> OwnerFailure? {
        do {
            if let confirm {
                try await confirm(maxAgeSeconds)
            } else {
                try await server.confirmSignIn(maxAgeSeconds: maxAgeSeconds)
            }
            return nil
        } catch {
            return OwnerFailure(error)
        }
    }

    /// Whether the owner approved `permission`.
    public func allowance(of permission: InstancePermission) -> OwnerAllowance {
        grants.grants(permission) == false ? .notApproved(permission) : .allowed
    }

    /// Whether every one of `permissions` is approved.
    public func allowance(ofAll permissions: [InstancePermission]) -> OwnerAllowance {
        for permission in permissions {
            let allowance = allowance(of: permission)
            if !allowance.isAllowed { return allowance }
        }
        return .allowed
    }

    /// Runs one call and says how it ended in the owner's words.
    func call<Value: Sendable>(
        _ work: (Server) async throws(MarfaError) -> Value
    ) async -> Result<Value, OwnerFailure> {
        do {
            return .success(try await work(server))
        } catch {
            return .failure(OwnerFailure(error))
        }
    }

    /// Runs one call whose errors the package does not type, and says how it ended in the owner's words.
    func callAny<Value: Sendable>(
        _ work: (Server) async throws -> Value
    ) async -> Result<Value, OwnerFailure> {
        do {
            return .success(try await work(server))
        } catch let error as MarfaError {
            return .failure(OwnerFailure(error))
        } catch let error as URLError where Self.offlineCodes.contains(error.code) {
            return .failure(.offline)
        } catch {
            return .failure(
                .failed(String(localized: "The Marfa answered in a way this app could not read.", bundle: .module)))
        }
    }

    private static let offlineCodes: Set<URLError.Code> = [
        .notConnectedToInternet, .networkConnectionLost, .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed,
        .timedOut, .dataNotAllowed, .internationalRoamingOff,
    ]

    /// Asks the owner for what a refused call lacked.
    ///
    /// Only an action the owner took asks. A page that is only reading says what is missing and lets them choose.
    func askForMore(_ failure: OwnerFailure) async {
        guard case .notPermitted(let name) = failure else { return }
        let asked = name.flatMap(InstancePermission.init(rawValue:)).map { Set([$0]) } ?? []
        await allowMore(asked)
    }
}
