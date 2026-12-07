import Foundation
import Marfa
import MarfaAPI
import Observation

/// A key's value, shown to the owner once.
///
/// The model hands it to the caller and keeps no copy. It is never written to disk, never logged and never read back from
/// the Marfa, which does not show it again.
public struct ShownKeyValue: Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public let keyID: String
    public let label: String
    public let value: String

    public var description: String { "ShownKeyValue(keyID: \(keyID))" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: ["keyID": keyID]) }
}

/// What a key reaches: its access by item type, extension namespace, edge type, metadata and profile field.
public struct KeyReach: Hashable, Sendable {
    public var types: [String: AccessLevel] = [:]
    public var extensions: [String: AccessLevel] = [:]
    public var edges: [String: AccessLevel] = [:]
    public var metadata: [String: AccessLevel] = [:]
    public var profile: [String: AccessLevel] = [:]

    public init() {}

    public init(_ key: APIKey) {
        types = key.typePermissions
        extensions = key.extensionPermissions
        edges = key.edgePermissions
        metadata = key.metadataPermissions
        profile = key.profilePermissions
    }

    public var isEmpty: Bool { self == KeyReach() }

    /// Whether the key reaches nothing: every family is empty or denies everything it names.
    public var reachesNothing: Bool {
        [types, extensions, edges, metadata, profile].allSatisfy { family in family.values.allSatisfy { $0 == .none } }
    }

    /// Takes `current` for each family left as `base`, and keeps each family changed since.
    func rebased(from base: KeyReach, onto current: KeyReach) -> KeyReach {
        var rebased = self
        if types == base.types { rebased.types = current.types }
        if extensions == base.extensions { rebased.extensions = current.extensions }
        if edges == base.edges { rebased.edges = current.edges }
        if metadata == base.metadata { rebased.metadata = current.metadata }
        if profile == base.profile { rebased.profile = current.profile }
        return rebased
    }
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
    /// What the key reaches.
    ///
    /// A family left empty reaches nothing in it.
    public var reach = KeyReach()
    public var tier: KeyTier = .library
    public var expiresAt: Date?

    public init() {}

    public var isEmpty: Bool { self == NewKeyDraft() }

    /// Takes `current` for each part left as `base`, and keeps each part changed since.
    func rebased(from base: NewKeyDraft, onto current: NewKeyDraft) -> NewKeyDraft {
        var rebased = self
        if label == base.label { rebased.label = current.label }
        if source == base.source { rebased.source = current.source }
        if permissions == base.permissions { rebased.permissions = current.permissions }
        rebased.reach = reach.rebased(from: base.reach, onto: current.reach)
        if tier == base.tier { rebased.tier = current.tier }
        if expiresAt == base.expiresAt { rebased.expiresAt = current.expiresAt }
        return rebased
    }
}

/// The owner's keys: what they hold, what they reach, when they expire, and the one moment a new key's value is shown.
///
/// A new key holds exactly the permissions and reach the owner chose, and a key is narrowed by both. A key's value is
/// handed to the caller to show once and never kept here.
@MainActor @Observable
public final class KeysModel: OwnerDraftHolding {
    public private(set) var load: OwnerLoad = .notLoaded
    public private(set) var keys: [APIKey] = []
    /// Why the last change was not made.
    public private(set) var problem: OwnerFailure?
    public var draft = NewKeyDraft()

    private let context: OwnerContext
    private var slot = DraftSlot()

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
        }
    }

    // MARK: Making a key

    /// Whether the owner has chosen anything for a key that is not made yet.
    public var hasUnsavedDraft: Bool { !draft.isEmpty }

    public func registerDrafts() { slot.register("New key", holder: self, in: context) }

    @discardableResult public func unregisterDrafts() -> Task<Void, Never>? { slot.unregister(from: context) }

    /// A key is never made behind the owner's back, since its value would show to no one: before the app quits this
    /// answers that the key is not made, so the owner makes it or lets it go.
    public func saveDraft() async -> OwnerFailure? {
        guard hasUnsavedDraft else { return nil }
        return .rejected(String(localized: "The new key isn’t made yet. Make it or discard it first.", bundle: .module))
    }

    public func discardDraft() { draft = NewKeyDraft() }

    /// Whether the draft names a key that can be made: a label and a source, and some permission or reach, since a key
    /// that holds and reaches nothing does nothing.
    public var canSubmitDraft: Bool {
        canMake && !draft.label.trimmingCharacters(in: .whitespaces).isEmpty
            && !draft.source.trimmingCharacters(in: .whitespaces).isEmpty
            && !(draft.permissions.isEmpty && draft.reach.reachesNothing)
    }

    /// Makes the key with exactly the permissions and reach the owner chose, and answers its value for the caller to show
    /// once.
    ///
    /// The value is not kept here. On a refusal the draft stays as typed and it answers `nil`.
    @discardableResult
    public func make() async -> ShownKeyValue? {
        guard canSubmitDraft else { return nil }
        problem = nil
        let draft = draft
        let instance = context.instanceID
        // Every family is named, so the key holds what the owner chose and nothing the maker holds besides.
        let new = NewAPIKey(
            label: draft.label.trimmingCharacters(in: .whitespaces),
            source: draft.source.trimmingCharacters(in: .whitespaces),
            permissions: draft.permissions.sorted { $0.rawValue < $1.rawValue }, defaultTier: draft.tier,
            typePermissions: draft.reach.types, extensionPermissions: draft.reach.extensions,
            edgePermissions: draft.reach.edges, metadataPermissions: draft.reach.metadata,
            profilePermissions: draft.reach.profile, expiresAt: draft.expiresAt)
        switch await context.call({ server throws(MarfaError) in try await server.createKey(new, expecting: instance) })
        {
        case .success(let created):
            keys.insert(created.key, at: 0)
            // What the owner changed while the key was being made stays for the next one.
            self.draft = self.draft.rebased(from: draft, onto: NewKeyDraft())
            return ShownKeyValue(keyID: created.key.id, label: created.key.label, value: created.secret)
        case .failure(let failure):
            problem = failure
            await context.askForMore(failure)
            return nil
        }
    }

    // MARK: Changing a key

    /// Takes permissions or reach away from a key, never adds any.
    ///
    /// `permissions` and `reach` are what the key keeps; a family left `nil` stays as it is. Start `reach` from
    /// ``KeyReach/init(_:)`` so each entry the key denies is carried forward, which the Marfa needs to count the change as
    /// a narrowing. A change that would widen the key is refused and leaves it as it was.
    public func narrow(_ key: APIKey, permissions: [KeyPermission]? = nil, reach: KeyReach? = nil) async {
        await change(
            key,
            APIKeyChanges(
                permissions: permissions, typePermissions: reach?.types, extensionPermissions: reach?.extensions,
                edgePermissions: reach?.edges, metadataPermissions: reach?.metadata, profilePermissions: reach?.profile,
                narrowOnly: true),
            narrowing: true)
    }

    public func rename(_ key: APIKey, to label: String) async {
        await change(key, APIKeyChanges(label: label))
    }

    /// Sets when the key stops working, or clears it so it never does.
    public func setExpiry(_ key: APIKey, to date: Date?) async {
        await change(key, APIKeyChanges(expiresAt: date.map { .set($0) } ?? .clear))
    }

    /// A narrowing the Marfa counts as a widening names what the key would gain, which signing in again does not give.
    ///
    /// Here that means the key changed somewhere else since the page read it, so the page reads the keys again. Where the
    /// grants are not known, the named scope is taken as a widening unless it is a permission that changing keys needs.
    private func change(_ key: APIKey, _ changes: APIKeyChanges, narrowing: Bool = false) async {
        guard canRevoke else { return }
        problem = nil
        let instance = context.instanceID
        switch await context.call({ server throws(MarfaError) in
            try await server.update(key: key.id, changes, expecting: instance)
        }) {
        case .success(let updated):
            if let index = keys.firstIndex(where: { $0.id == key.id }) { keys[index] = updated }
        case .failure(let failure):
            if failure.isGone { keys.removeAll { $0.id == key.id } }
            if narrowing, Self.isWidening(failure) {
                problem = .rejected(
                    String(
                        localized:
                            "This key changed somewhere else, so it wasn’t narrowed. Check what it holds now, then try again.",
                        bundle: .module))
                await reload()
                return
            }
            problem = failure
            await context.askForMore(failure)
        }
    }

    private static func isWidening(_ failure: OwnerFailure) -> Bool {
        switch failure {
        case .notCuredBySignIn: true
        case .notPermitted(let scope?):
            scope != InstancePermission.keysManage.rawValue && scope != InstancePermission.keysMint.rawValue
        default: false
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
            await context.askForMore(failure)
        }
    }
}
