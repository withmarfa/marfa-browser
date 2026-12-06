import Marfa

/// What the credential the owner signed in with may do, as the owner pages read it.
///
/// The app satisfies this with the connection's permissions. A key says nothing about what it holds, so for that the
/// answer is `nil`, and the Marfa decides each call.
public protocol OwnerGrants: Sendable {
    /// Whether the credential holds `permission`, or `nil` when that is not known.
    func grants(_ permission: InstancePermission) -> Bool?

    /// Whether the credential holds an access scope beyond the owner permissions, such as `metadata.edge_types:write`, or
    /// `nil` when that is not known.
    func holds(scope: String) -> Bool?
}

extension OwnerGrants {
    public func holds(scope: String) -> Bool? { nil }
}

/// A credential that holds exactly what it lists.
public struct FixedGrants: OwnerGrants, Hashable {
    private let held: Set<InstancePermission>
    private let scopes: Set<String>

    public init(_ held: Set<InstancePermission>, scopes: Set<String> = []) {
        self.held = held
        self.scopes = scopes
    }

    /// A credential that holds every owner permission.
    public static let everything = FixedGrants(Set(InstancePermission.allCases))

    public func grants(_ permission: InstancePermission) -> Bool? { held.contains(permission) }
    public func holds(scope: String) -> Bool? { scopes.contains(scope) }
}

/// A credential whose permissions are not known, so each call is left to the Marfa to refuse.
public struct UnknownGrants: OwnerGrants, Hashable {
    public init() {}
    public func grants(_ permission: InstancePermission) -> Bool? { nil }
}

/// What the owner may do with an action that needs a permission.
public enum OwnerAllowance: Hashable, Sendable {
    /// The credential holds the permission, or does not say, in which case the Marfa decides.
    case allowed
    /// The owner did not approve the permission when signing in. The action is hidden or disabled, and no call is made.
    case notApproved(InstancePermission)

    public var isAllowed: Bool { self == .allowed }

    /// The permission the owner can sign in again to allow.
    public var missing: InstancePermission? {
        if case .notApproved(let permission) = self { permission } else { nil }
    }
}
