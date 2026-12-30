import Foundation
import Marfa
import MarfaAPI
import Observation

/// A key's value, shown to the owner once.
///
/// The model hands it to the caller and keeps no copy. It is never written to disk, never logged and never read back from
/// the Marfa, which does not show it again.
struct ShownKeyValue: Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    let keyID: String
    let value: String

    var description: String { "ShownKeyValue(keyID: \(keyID))" }
    var debugDescription: String { description }
    var customMirror: Mirror { Mirror(self, children: ["keyID": keyID]) }
}

/// What a key reaches: its access by item type, extension namespace, edge type, metadata and profile field.
struct KeyReach: Hashable, Sendable {
    var types: [String: AccessLevel] = [:]
    var extensions: [String: AccessLevel] = [:]
    var edges: [String: AccessLevel] = [:]
    var metadata: [String: AccessLevel] = [:]
    var profile: [String: AccessLevel] = [:]

    init() {}

    init(_ key: APIKey) {
        types = key.typePermissions
        extensions = key.extensionPermissions
        edges = key.edgePermissions
        metadata = key.metadataPermissions
        profile = key.profilePermissions
    }

    /// Whether the key reaches nothing: every family is empty or denies everything it names.
    var reachesNothing: Bool {
        [types, extensions, edges, metadata, profile].allSatisfy { family in family.values.allSatisfy { $0 == .none } }
    }

    /// The reach as the Marfa takes it: only an item type is named with no access, and every other family leaves out
    /// what it does not reach.
    var asSent: KeyReach {
        var sent = self
        sent.extensions = extensions.filter { $0.value != .none }
        sent.edges = edges.filter { $0.value != .none }
        sent.metadata = metadata.filter { $0.value != .none }
        sent.profile = profile.filter { $0.value != .none }
        return sent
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
struct NewKeyDraft: Hashable, Sendable {
    var label = ""
    var source = ""
    /// The owner permissions the key holds.
    ///
    /// Empty means the key holds none of them.
    var permissions: Set<KeyPermission> = []
    /// What the key reaches.
    ///
    /// A family left empty reaches nothing in it.
    var reach = KeyReach()
    var tier: KeyTier = .library
    var expiresAt: Date?

    init() {}

    var isEmpty: Bool { self == NewKeyDraft() }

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
final class KeysModel: OwnerDraftHolding {
    private(set) var load: OwnerLoad = .notLoaded
    private(set) var keys: [APIKey] = []
    /// Why the last change was not made.
    private(set) var problem: OwnerFailure?
    /// The key the last refusal was about, so the page says why under its row; `nil` for the New Key sheet.
    private(set) var problemRow: String?
    /// The key this app reaches the Marfa with, where it signs in with a key; `nil` for an app's sign-in, and while it
    /// cannot be read.
    private(set) var ownKey: APIKey?
    var draft = NewKeyDraft()

    private let context: OwnerContext
    private var slot = DraftSlot()

    init(context: OwnerContext) {
        self.context = context
    }

    /// The owner may list keys with either permission: all of them, or the ones within the app's own access.
    var listAllowance: OwnerAllowance {
        let manage = context.allowance(of: .keysManage)
        return manage.isAllowed ? .allowed : (context.allowance(of: .keysMint).isAllowed ? .allowed : manage)
    }

    var canMake: Bool {
        context.allowance(of: .keysMint).isAllowed || context.allowance(of: .keysManage).isAllowed
    }
    var canRevoke: Bool { listAllowance.isAllowed }

    /// Whether `key` is the one this app reaches the Marfa with.
    func isOwn(_ key: APIKey) -> Bool { context.clientID == nil && key.id == ownKey?.id }

    /// Whether `key` can be revoked or given less access without ending this app's own key.
    ///
    /// While the app signs in with a key it cannot read, it changes none.
    func canChange(_ key: APIKey) -> Bool {
        canRevoke && (context.clientID != nil || (ownKey != nil && !isOwn(key)))
    }

    /// Whether the Marfa refuses this sign-in a key that is the owner's: an app's sign-in, or a key an app made, that is
    /// known not to hold `keys.manage`.
    var ownerKeyRefused: Bool {
        guard !context.allowance(of: .keysManage).isAllowed else { return false }
        return context.clientID != nil || ownKey?.oauthClientID != nil
    }

    /// The permission a write control on this page is held to: `keys.manage` where the sign-in holds it, else
    /// `keys.mint`, which makes keys and changes the ones within the app's own access.
    var writeNeeds: InstancePermission {
        context.allowance(of: .keysManage).isAllowed ? .keysManage : .keysMint
    }

    /// The permissions a new key can be given: only what the owner's own sign-in holds, since a key never holds more.
    var grantablePermissions: [KeyPermission] {
        let all: [(KeyPermission, InstancePermission)] = [
            (.webhooksManage, .webhooksManage), (.schemaWrite, .schemaWrite), (.configManage, .configManage),
            (.auditRead, .auditRead), (.itemsPurge, .itemsPurge), (.keysMint, .keysMint),
            (.grantsManage, .grantsManage), (.instanceRead, .instanceRead), (.instanceMaintain, .instanceMaintain),
            (.connectorsManage, .connectorsManage), (.blobsManage, .blobsManage), (.backupsManage, .backupsManage),
            (.signInsManage, .signInsManage), (.keysManage, .keysManage),
        ]
        return all.filter { context.allowance(of: $0.1).isAllowed }.map(\.0)
    }

    func reload() async {
        guard listAllowance.isAllowed else { return }
        if keys.isEmpty { load = .loading }
        switch await context.call({ server throws(MarfaError) in try await server.apiKeys() }) {
        case .success(let read):
            keys = read.sorted { ($0.lastUsedAt ?? $0.createdAt) > ($1.lastUsedAt ?? $1.createdAt) }
            load = .loaded
        case .failure(let failure):
            load = .failed(failure)
            return
        }
        guard context.clientID == nil else {
            ownKey = nil
            return
        }
        if case .success(let key) = await context.call({ server throws(MarfaError) in try await server.currentKey() }) {
            ownKey = key
        }
    }

    // MARK: Making a key

    /// Whether the owner has chosen anything for a key that is not made yet.
    var hasUnsavedDraft: Bool { !draft.isEmpty || !choices.isEmpty }

    /// What the owner chose in the New Key sheet.
    var choices = NewKeyChoices()

    /// Whether the sheet's choices make a key: a label, and something for the key to reach or do.
    var canCreate: Bool {
        guard canMake, !choices.trimmedLabel.isEmpty, !choices.source.isEmpty else { return false }
        let draft = choices.draft(now: .now, grantable: grantablePermissions)
        return !(draft.permissions.isEmpty && draft.reach.reachesNothing)
    }

    /// Creates the key the sheet's choices describe, and answers its value for the sheet to show once.
    ///
    /// The value is not kept here. A refusal keeps the choices as they were and says why.
    func create(now: Date = .now) async -> ShownKeyValue? {
        guard canCreate else { return nil }
        let sent = choices
        draft = sent.draft(now: now, grantable: grantablePermissions)
        let shown = await make()
        draft = NewKeyDraft()
        // What the owner changed while the key was being made stays.
        if shown != nil, choices == sent { choices = NewKeyChoices() }
        return shown
    }

    /// Lets the sheet's choices go.
    func discardChoices() {
        choices = NewKeyChoices()
        forgetProblem()
    }

    /// Lets the last refusal go, as when the owner has since allowed more.
    func forgetProblem() { problem = nil }

    /// Who made the key: the owner, or the app named by `clientName`.
    func maker(of key: APIKey, clientName: (String) -> String?) -> String? {
        key.oauthClientID.map { clientName($0) ?? $0 }
    }

    /// Gives a key a new expiry, or none.
    ///
    /// Changing it needs `keys.manage` where it lengthens the key's life.
    func setExpiry(of key: APIKey, to date: Date?) async {
        await change(key, APIKeyChanges(expiresAt: date.map { .set($0) } ?? .clear))
    }

    func registerDrafts() { slot.register("New key", holder: self, in: context) }

    @discardableResult func unregisterDrafts() -> Task<Void, Never>? { slot.unregister(from: context) }

    /// A key is never made behind the owner's back, since its value would show to no one: before the app quits this
    /// answers that the key is not made, so the owner makes it or lets it go.
    func saveDraft() async -> OwnerFailure? {
        guard hasUnsavedDraft else { return nil }
        return .rejected(Words.draftKeyNotMade.string)
    }

    /// Whether the draft names a key that can be made: a label and a source, and some permission or reach, since a key
    /// that holds and reaches nothing does nothing.
    var canSubmitDraft: Bool {
        canMake && !draft.label.trimmingCharacters(in: .whitespaces).isEmpty
            && !draft.source.trimmingCharacters(in: .whitespaces).isEmpty
            && !(draft.permissions.isEmpty && draft.reach.reachesNothing)
    }

    /// Makes the key with exactly the permissions and reach the owner chose, and answers its value for the caller to show
    /// once.
    ///
    /// The key is the owner's, not this app's, so disconnecting the app or giving it less access leaves the key working.
    ///
    /// The value is not kept here. On a refusal the draft stays as typed and it answers `nil`.
    @discardableResult
    func make() async -> ShownKeyValue? {
        guard canSubmitDraft else { return nil }
        problem = nil
        problemRow = nil
        let draft = draft
        let instance = context.instanceID
        let reach = draft.reach.asSent
        // Every family is named, so the key holds what the owner chose and nothing the maker holds besides.
        let new = NewAPIKey(
            label: draft.label.trimmingCharacters(in: .whitespaces),
            source: draft.source.trimmingCharacters(in: .whitespaces),
            permissions: draft.permissions.sorted { $0.rawValue < $1.rawValue }, defaultTier: draft.tier,
            typePermissions: reach.types, extensionPermissions: reach.extensions, edgePermissions: reach.edges,
            metadataPermissions: reach.metadata, profilePermissions: reach.profile, expiresAt: draft.expiresAt,
            ownerKey: true)
        switch await context.call({ server throws(MarfaError) in try await server.createKey(new, expecting: instance) })
        {
        case .success(let created):
            keys.insert(created.key, at: 0)
            // What the owner changed while the key was being made stays for the next one.
            self.draft = self.draft.rebased(from: draft, onto: NewKeyDraft())
            return ShownKeyValue(keyID: created.key.id, value: created.secret)
        case .failure(let failure):
            problem = failure
            await context.askForMore(failure)
            return nil
        }
    }

    // MARK: Changing a key

    /// Takes permissions or reach away from a key, never adds any.
    ///
    /// `permissions` and `reach` are what the key keeps; a family left `nil`, or as the key holds it, is not sent and
    /// stays as it is. Start `reach` from ``KeyReach/init(_:)`` so each entry the key denies is carried forward, which the
    /// Marfa needs to count the change as a narrowing. A change that would widen the key is refused and leaves it as it
    /// was. This app's own key is not changed.
    func narrow(_ key: APIKey, permissions: [KeyPermission]? = nil, reach: KeyReach? = nil) async {
        guard canChange(key) else { return }
        let held = KeyReach(key).asSent
        let reach = reach?.asSent
        func changed(_ family: KeyPath<KeyReach, [String: AccessLevel]>) -> [String: AccessLevel]? {
            reach.flatMap { $0[keyPath: family] == held[keyPath: family] ? nil : $0[keyPath: family] }
        }
        await change(
            key,
            APIKeyChanges(
                permissions: permissions, typePermissions: changed(\.types),
                extensionPermissions: changed(\.extensions), edgePermissions: changed(\.edges),
                metadataPermissions: changed(\.metadata), profilePermissions: changed(\.profile), narrowOnly: true),
            narrowing: true)
    }

    /// A narrowing the Marfa counts as a widening names what the key would gain, which signing in again does not give.
    ///
    /// Here that means the key changed somewhere else since the page read it, so the page reads the keys again. Where the
    /// grants are not known, the named scope is taken as a widening unless it is a permission that changing keys needs.
    private func change(_ key: APIKey, _ changes: APIKeyChanges, narrowing: Bool = false) async {
        guard canRevoke else { return }
        problem = nil
        problemRow = key.id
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
                    Words.keyNarrowedElsewhere.string)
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
        case .notPermitted(let scope?, _):
            scope != InstancePermission.keysManage.rawValue && scope != InstancePermission.keysMint.rawValue
        default: false
        }
    }

    /// Revokes a key, never this app's own.
    func revoke(_ key: APIKey) async {
        guard canChange(key) else { return }
        problem = nil
        problemRow = key.id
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
