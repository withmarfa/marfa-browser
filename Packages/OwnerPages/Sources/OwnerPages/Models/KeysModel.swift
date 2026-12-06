import Foundation
import Marfa
import MarfaAPI
import Observation

/// A key's value, shown to the owner once.
///
/// The value is held only until the owner has copied it and closed the sheet. It is never written to disk, never logged
/// and never read back from the Marfa, which does not show it again.
public struct ShownKeyValue: Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public let keyID: String
    public let label: String
    public let value: String

    public var description: String { "ShownKeyValue(keyID: \(keyID))" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: ["keyID": keyID]) }
}

/// What the owner has chosen for a new key and not yet made.
///
/// A refused make leaves it as typed, so the owner changes what was refused and tries again.
public struct NewKeyDraft: Hashable, Sendable {
    public var label = ""
    public var source = ""
    /// The owner permissions the key holds.
    ///
    /// Empty means the key holds none of them.
    public var permissions: Set<KeyPermission> = []
    public var tier: KeyTier = .library
    public var expiresAt: Date?

    public init() {}

    public var isEmpty: Bool { label.isEmpty && source.isEmpty && permissions.isEmpty && expiresAt == nil }
}

/// The owner's keys: what they hold, what they reach, when they expire, and the one moment a new key's value is shown.
@MainActor @Observable
public final class KeysModel {
    public private(set) var load: OwnerLoad = .notLoaded
    public private(set) var keys: [APIKey] = []
    /// Why the last change was not made.
    public private(set) var problem: OwnerFailure?
    /// A key just made, until the owner has copied its value.
    public private(set) var shown: ShownKeyValue?
    public var draft = NewKeyDraft()

    private let context: OwnerContext

    public init(context: OwnerContext) {
        self.context = context
    }

    /// The owner may list keys with either permission: all of them, or the ones within the app's own access.
    public var listAllowance: OwnerAllowance {
        let manage = context.allowance(of: .keysManage)
        return manage.isAllowed ? .allowed : (context.allowance(of: .keysMint).isAllowed ? .allowed : manage)
    }

    public var canMake: Bool {
        context.allowance(of: .keysMint).isAllowed || context.allowance(of: .keysManage).isAllowed
    }
    public var canRevoke: Bool { listAllowance.isAllowed }

    /// The permissions a new key can be given: only what the owner's own sign-in holds, since a key never holds more.
    public var grantablePermissions: [KeyPermission] {
        let all: [(KeyPermission, InstancePermission)] = [
            (.webhooksManage, .webhooksManage), (.schemaWrite, .schemaWrite), (.configManage, .configManage),
            (.auditRead, .auditRead), (.itemsPurge, .itemsPurge), (.keysMint, .keysMint),
            (.grantsManage, .grantsManage), (.instanceRead, .instanceRead), (.instanceMaintain, .instanceMaintain),
            (.connectorsManage, .connectorsManage), (.blobsManage, .blobsManage), (.backupsManage, .backupsManage),
            (.signInsManage, .signInsManage), (.keysManage, .keysManage),
        ]
        return all.filter { context.allowance(of: $0.1).isAllowed }.map(\.0)
    }

    public func reload() async {
        guard listAllowance.isAllowed else { return }
        if keys.isEmpty { load = .loading }
        switch await context.call({ server throws(MarfaError) in try await server.apiKeys() }) {
        case .success(let read):
            keys = read.sorted { ($0.lastUsedAt ?? $0.createdAt) > ($1.lastUsedAt ?? $1.createdAt) }
            load = .loaded
        case .failure(let failure):
            load = .failed(failure)
            await context.askForMore(failure)
        }
    }

    // MARK: Making a key

    /// Whether the owner has chosen anything for a key that is not made yet.
    public var hasUnsavedDraft: Bool { !draft.isEmpty }

    public var canSubmitDraft: Bool {
        canMake && !draft.label.trimmingCharacters(in: .whitespaces).isEmpty
            && !draft.source.trimmingCharacters(in: .whitespaces).isEmpty
    }

    /// Makes the key.
    ///
    /// On success its value is in ``shown`` until ``finishShowing()``; on a refusal the draft stays as typed.
    @discardableResult
    public func make() async -> Bool {
        guard canSubmitDraft else { return false }
        problem = nil
        let draft = draft
        let instance = context.instanceID
        let new = NewAPIKey(
            label: draft.label.trimmingCharacters(in: .whitespaces),
            source: draft.source.trimmingCharacters(in: .whitespaces),
            permissions: draft.permissions.sorted { $0.rawValue < $1.rawValue }, defaultTier: draft.tier,
            expiresAt: draft.expiresAt)
        switch await context.call({ server throws(MarfaError) in try await server.createKey(new, expecting: instance) })
        {
        case .success(let created):
            keys.insert(created.key, at: 0)
            shown = ShownKeyValue(keyID: created.key.id, label: created.key.label, value: created.secret)
            self.draft = NewKeyDraft()
            return true
        case .failure(let failure):
            problem = failure
            await context.askForMore(failure)
            return false
        }
    }

    /// The owner has copied the value and closed the sheet.
    ///
    /// Nothing keeps it.
    public func finishShowing() {
        shown = nil
    }

    // MARK: Changing a key

    /// Takes permissions away from a key, never adds any.
    public func narrow(_ key: APIKey, to permissions: [KeyPermission]) async {
        await change(key, APIKeyChanges(permissions: permissions, narrowOnly: true))
    }

    public func rename(_ key: APIKey, to label: String) async {
        await change(key, APIKeyChanges(label: label))
    }

    /// Sets when the key stops working, or clears it so it never does.
    public func setExpiry(_ key: APIKey, to date: Date?) async {
        await change(key, APIKeyChanges(expiresAt: date.map { .set($0) } ?? .clear))
    }

    private func change(_ key: APIKey, _ changes: APIKeyChanges) async {
        guard canRevoke else { return }
        problem = nil
        let instance = context.instanceID
        switch await context.call({ server throws(MarfaError) in
            try await server.update(key: key.id, changes, expecting: instance)
        }) {
        case .success(let updated):
            if let index = keys.firstIndex(where: { $0.id == key.id }) { keys[index] = updated }
        case .failure(let failure):
            problem = failure
        }
    }

    public func revoke(_ key: APIKey) async {
        guard canRevoke else { return }
        problem = nil
        let instance = context.instanceID
        switch await context.call({ server throws(MarfaError) in
            try await server.revoke(key: key.id, expecting: instance)
        }) {
        case .success: keys.removeAll { $0.id == key.id }
        case .failure(let failure):
            if failure.isGone { keys.removeAll { $0.id == key.id } }
            problem = failure
        }
    }
}
