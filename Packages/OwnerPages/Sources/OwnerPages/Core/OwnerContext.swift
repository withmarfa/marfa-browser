import BrowserCore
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

    public init(
        server: Server, grants: any OwnerGrants, instanceID: String? = nil, clientID: String? = nil,
        allowMore: @escaping @MainActor (Set<InstancePermission>) async -> Void = { _ in },
        unsaved: UnsavedText? = nil
    ) {
        self.server = server
        self.grants = grants
        self.instanceID = instanceID
        self.clientID = clientID
        self.allowMore = allowMore
        self.unsaved = unsaved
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
        } catch {
            return .failure(
                .failed(String(localized: "The Marfa answered in a way this app could not read.", bundle: .module)))
        }
    }

    /// Asks the owner for what a refused call lacked.
    func askForMore(_ failure: OwnerFailure) async {
        guard case .notPermitted(let name) = failure else { return }
        let asked = name.flatMap(InstancePermission.init(rawValue:)).map { Set([$0]) } ?? []
        await allowMore(asked)
    }
}
