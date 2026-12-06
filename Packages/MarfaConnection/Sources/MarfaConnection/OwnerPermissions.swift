import Foundation
import Marfa

/// Which of the owner's permissions the sign-in holds.
///
/// The app asks for all of them, and the owner may approve fewer. A key from the environment says nothing about what
/// it holds, so for that the answer is unknown, and the Marfa decides each call.
public struct OwnerPermissions: Sendable, Hashable {
    /// The instance permissions the sign-in holds, or `nil` when the sign-in does not say.
    public let held: Set<InstancePermission>?
    /// The scopes the sign-in holds, or `nil` when it does not say.
    public let scopes: Set<String>?
    /// What the app asked for at sign-in and the owner left out, as the sign-in reported it.
    ///
    /// Empty for a sign-in that was kept earlier.
    public let scopesLeftOut: [String]

    /// What a key gives: nothing is known.
    public static let unknown = OwnerPermissions(held: nil, scopes: nil, scopesLeftOut: [])

    public init(held: Set<InstancePermission>?, scopes: Set<String>?, scopesLeftOut: [String]) {
        self.held = held
        self.scopes = scopes
        self.scopesLeftOut = scopesLeftOut
    }

    public init(credential: Credential) {
        self.init(
            held: Set(OwnerAccess.permissions.filter(credential.grants)), scopes: Set(credential.scopes),
            scopesLeftOut: credential.scopesLeftOut)
    }

    /// Whether the sign-in holds `permission`, or `nil` when that is not known.
    public func grants(_ permission: InstancePermission) -> Bool? {
        held.map { $0.contains(permission) }
    }

    /// The owner permissions the app asks for that the sign-in does not hold.
    ///
    /// Empty when that is not known.
    public var missing: [InstancePermission] {
        guard let held else { return [] }
        return OwnerAccess.permissions.filter { !held.contains($0) }
    }

    /// The access scopes the app asks for that the sign-in does not hold.
    ///
    /// Empty when that is not known.
    public var missingScopes: [String] {
        guard let scopes else { return [] }
        return OwnerAccess.scopes.filter { !scopes.contains($0) }
    }

    /// Whether the sign-in is known to lack something the app asks for.
    public var isShort: Bool { !missing.isEmpty || !missingScopes.isEmpty }

    /// What the person is told when the sign-in holds less than the app asks for, or `nil` when nothing is known to be
    /// missing.
    public var words: String? {
        guard isShort else { return nil }
        var lacks = missing.map(Self.name(of:))
        if !missingScopes.isEmpty { lacks.append(Words.permissionSomeItems.string) }
        return Words.permissionNotAllowed(lacks.joined(separator: ", "))
    }

    /// The permission as a person reads it.
    public static func name(of permission: InstancePermission) -> String {
        switch permission {
        case .auditRead: Words.permissionAuditRead.string
        case .backupsManage: Words.permissionBackupsManage.string
        case .blobsManage: Words.permissionBlobsManage.string
        case .configManage: Words.permissionConfigManage.string
        case .connectorsManage: Words.permissionConnectorsManage.string
        case .grantsManage: Words.permissionGrantsManage.string
        case .instanceMaintain: Words.permissionInstanceMaintain.string
        case .instanceRead: Words.permissionInstanceRead.string
        case .itemsPurge: Words.permissionItemsPurge.string
        case .keysManage: Words.permissionKeysManage.string
        case .keysMint: Words.permissionKeysMint.string
        case .schemaWrite: Words.permissionSchemaWrite.string
        case .signInsManage: Words.permissionSignInsManage.string
        case .webhooksManage: Words.permissionWebhooksManage.string
        }
    }
}
