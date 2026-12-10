import Foundation
import Marfa
import MarfaAPI
import Observation

/// The write rules the owner is editing, with what the Marfa held when the draft started and the revision then.
struct EnforcementDraft: Hashable, Sendable {
    var levers: Enforcement
    /// The rules the Marfa held when the draft started.
    private(set) var base: Enforcement
    /// The revision the draft was read at.
    ///
    /// A save sends it, so a change made elsewhere since is refused and never overwritten.
    private(set) var revision: String

    init(levers: Enforcement, revision: String) {
        self.levers = levers
        self.base = levers
        self.revision = revision
    }

    /// Whether the owner changed a rule from what the draft started with.
    var hasChanges: Bool { levers != base }

    /// Takes `config` as the new start: a rule the owner left alone takes its current value, and one they changed stays.
    mutating func rebase(onto config: InstanceConfig) {
        let current = config.enforcement
        if levers.strictMode == base.strictMode { levers.strictMode = current.strictMode }
        if levers.sourceAllowlist == base.sourceAllowlist { levers.sourceAllowlist = current.sourceAllowlist }
        if levers.sourceFilter == base.sourceFilter { levers.sourceFilter = current.sourceFilter }
        base = current
        revision = config.enforcementRevision
    }
}

/// The instance's settings: every stored setting with its default and rule, the write rules, and the switches for what the
/// Marfa sends about itself and which addresses it may reach.
///
/// A secret setting is only ever told as set or not set. What the owner types for one goes to the Marfa and is not kept.
@MainActor @Observable
final class SettingsModel: OwnerDraftHolding {
    private(set) var load: OwnerLoad = .notLoaded
    private(set) var listing: SettingsListing?
    private(set) var config: InstanceConfig?
    /// Why the last change was not made.
    private(set) var problem: OwnerFailure?
    /// The settings as the Marfa holds them now, after a write rule's change was refused because they changed meanwhile.
    private(set) var conflict: InstanceConfig?
    /// The types the last change to the write rules left with no sign-in that may write them.
    private(set) var typesLeftWithoutWriter: [String] = []
    /// What the owner edits in the write rules.
    ///
    /// A refused save keeps it.
    var enforcementDraft: EnforcementDraft?

    private let context: OwnerContext
    private var slot = DraftSlot()

    init(context: OwnerContext) {
        self.context = context
    }

    /// Reading the settings needs `config.manage` or `instance.read`; changing one needs `config.manage`.
    var readAllowance: OwnerAllowance {
        let manage = context.allowance(of: .configManage)
        return manage.isAllowed ? .allowed : (context.allowance(of: .instanceRead).isAllowed ? .allowed : manage)
    }
    var changeAllowance: OwnerAllowance { context.allowance(of: .configManage) }
    var canChange: Bool { changeAllowance.isAllowed }

    func reload() async {
        guard readAllowance.isAllowed else { return }
        if listing == nil { load = .loading }
        switch await context.call({ server throws(MarfaError) in try await server.settings() }) {
        case .success(let read): listing = read
        case .failure(let failure):
            load = .failed(failure)
            return
        }
        if canChange {
            switch await context.call({ server throws(MarfaError) in try await server.config() }) {
            case .success(let read):
                config = read
                if !hasUnsavedDraft { enforcementDraft = Self.draft(of: read) }
            case .failure(let failure):
                load = .failed(failure)
                return
            }
        }
        load = .loaded
    }

    private static func draft(of config: InstanceConfig) -> EnforcementDraft {
        EnforcementDraft(levers: config.enforcement, revision: config.enforcementRevision)
    }

    // MARK: Reading

    /// The stored setting named `key`, with its value and default.
    func entry(_ key: String) -> SettingEntry? { listing?.settings.first { $0.key == key } }

    /// Whether the secret setting `key` holds a value.
    ///
    /// The value itself is never read.
    func isSet<Value: SettingValue>(_ key: ConfigKey<Value>) -> Bool {
        config?.secretsSet.contains(key.name) ?? entry(key.name)?.isSet ?? false
    }

    /// The value of `key`, or `nil` where it is unset.
    func value<Value: SettingValue>(_ key: ConfigKey<Value>) -> Value? { config?[key] }

    // MARK: Changing

    /// Makes one change.
    ///
    /// A refusal keeps whatever the owner typed and says why; it answers whether the Marfa took it.
    @discardableResult
    func change(_ edit: (inout ConfigChange) -> Void) async -> Bool {
        await change(asking: true, edit)
    }

    private func change(asking: Bool, _ edit: (inout ConfigChange) -> Void) async -> Bool {
        guard canChange else {
            problem = .notPermitted(InstancePermission.configManage.rawValue)
            return false
        }
        var change = ConfigChange()
        edit(&change)
        problem = nil
        let instance = context.instanceID
        let sent = change
        switch await context.call({ server throws(MarfaError) in
            try await server.updateConfig(sent, expecting: instance)
        }) {
        case .success(let saved):
            let before = Set(config?.typesWithoutWriter ?? [])
            typesLeftWithoutWriter = saved.typesWithoutWriter.filter { !before.contains($0) }
            config = saved
            conflict = nil
            if sent.enforcement != nil { enforcementDraft = Self.draft(of: saved) }
            await refreshListing()
            return true
        case .failure(let failure):
            problem = failure
            if failure.isConflict { await readCurrent() }
            if asking { await context.askForMore(failure) }
            return false
        }
    }

    @discardableResult
    func set(_ key: ConfigKey<Bool>, to value: Bool) async -> Bool { await change { $0.set(key, to: value) } }

    @discardableResult
    func set(_ key: ConfigKey<String>, to value: String) async -> Bool {
        await change { $0.set(key, to: value) }
    }

    private func refreshListing() async {
        if case .success(let read) = await context.call({ server throws(MarfaError) in try await server.settings() }) {
            listing = read
        }
    }

    private func readCurrent() async {
        if case .success(let read) = await context.call({ server throws(MarfaError) in try await server.config() }) {
            conflict = read
        }
    }

    // MARK: The write rules

    var hasUnsavedDraft: Bool { enforcementDraft?.hasChanges ?? false }

    func registerDrafts() { slot.register("Write rules", holder: self, in: context) }

    @discardableResult func unregisterDrafts() -> Task<Void, Never>? { slot.unregister(from: context) }

    /// Saves the write rules the owner edited, sent with the revision they were read at.
    ///
    /// If another sign-in changed them meanwhile the Marfa refuses: the draft stays as edited and ``conflict`` holds what
    /// the Marfa now holds.
    func saveDraft() async -> OwnerFailure? {
        guard let draft = enforcementDraft, draft.hasChanges else { return nil }
        return await change(asking: false) { $0.enforcement = (draft.levers, draft.revision) } ? nil : problem
    }

    @discardableResult
    func saveEnforcement() async -> Bool {
        guard let draft = enforcementDraft else { return false }
        return await change { $0.enforcement = (draft.levers, draft.revision) }
    }

    /// Takes the Marfa's current write rules in place of the owner's draft.
    func useCurrent() {
        guard let conflict else { return }
        config = conflict
        enforcementDraft = Self.draft(of: conflict)
        self.conflict = nil
        problem = nil
    }

    /// Keeps the owner's rules over what the Marfa holds now, after a conflict, so the next save can go through.
    ///
    /// A rule the owner left alone takes its current value, and one they changed stays.
    func keepMine() {
        guard let conflict, var draft = enforcementDraft else { return }
        draft.rebase(onto: conflict)
        enforcementDraft = draft
        config = conflict
        self.conflict = nil
        problem = nil
    }
}
