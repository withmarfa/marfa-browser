import AuthenticationServices
import Foundation
import Marfa
import MarfaAPI
import Observation
import SwiftUI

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
    /// The text the owner typed for a setting and the Marfa has not taken, by the setting's name.
    ///
    /// A setting with no entry shows what the Marfa holds. A refused save keeps its entry, and a secret's entry is
    /// removed when it is sent, whatever the answer.
    private(set) var drafts: [String: String] = [:]
    /// Why the Marfa refused the last change to a setting, by the setting's name.
    private(set) var refusals: [String: OwnerFailure] = [:]

    private let context: OwnerContext
    private var slot = DraftSlot()
    /// The settings whose text is being sent, so a second send for one is refused until the first answers.
    private var inFlight: Set<String> = []
    /// How many changes wait for the owner to confirm it is them.
    private var awaitingOwner = 0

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
                if enforcementDraft?.hasChanges != true { enforcementDraft = Self.draft(of: read) }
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

    /// The value of `key` the instance runs on, or `nil` where it is unset.
    ///
    /// The config holds only the settings the owner has set, and only a sign-in that may change settings reads it, so the listing gives every other value.
    func value<Value: SettingValue>(_ key: ConfigKey<Value>) -> Value? {
        config?[key] ?? entry(key.name).flatMap { Value(setting: $0.value) }
    }

    /// What the Marfa holds for the setting `name`, as its field shows it.
    func heldText(_ name: String) -> String {
        switch SettingKeys.control(for: name) {
        case .int(let key): value(key).map(String.init) ?? ""
        case .string(let key) where !key.isSecret: value(key) ?? ""
        default: ""
        }
    }

    /// The text a field shows for the setting `name`: what the owner typed, else what the Marfa holds.
    func shownText(_ name: String) -> String { drafts[name] ?? heldText(name) }

    // MARK: Changing

    /// Makes a switch's change, and keeps why the Marfa refused it under the setting's name.
    @discardableResult
    func setSwitch(
        _ key: ConfigKey<Bool>, to value: Bool, confirmingWith session: WebAuthenticationSession?
    ) async -> Bool {
        let failure = await set(key, to: value, confirmingWith: session)
        refusals[key.name] = failure
        return failure == nil
    }

    /// Makes one change the owner asked for, and answers why the Marfa did not take it, or `nil` when it did.
    ///
    /// When the Marfa asks for a recent sign-in, the owner confirms it is them through `session` and the same change is
    /// sent once more, with the revision it was read at. A refusal keeps whatever the owner typed. The answer is this
    /// change's own: ``problem`` may already tell of another change that ended while this one waited.
    @discardableResult
    func change(
        confirmingWith session: WebAuthenticationSession?, _ edit: (inout ConfigChange) -> Void
    ) async -> OwnerFailure? {
        await change(asking: true, confirmingWith: session, edit)
    }

    /// As the public `change`; when `asking` is false, as for a quit or a field losing focus, no sheet shows and the owner
    /// is not asked for more.
    private func change(
        asking: Bool, confirmingWith session: WebAuthenticationSession? = nil, _ edit: (inout ConfigChange) -> Void
    ) async -> OwnerFailure? {
        guard canChange else {
            let failure = OwnerFailure.notPermitted(InstancePermission.configManage.rawValue)
            problem = failure
            return failure
        }
        var change = ConfigChange()
        edit(&change)
        problem = nil
        let instance = context.instanceID
        let sent = change
        let send = { [context] in
            await context.call({ server throws(MarfaError) in
                try await server.updateConfig(sent, expecting: instance)
            })
        }
        var answer = await send()
        if asking, case .failure(.confirmationNeeded) = answer {
            awaitingOwner += 1
            let declined = await context.confirmItsYou(using: session)
            awaitingOwner -= 1
            if let declined {
                answer = .failure(declined)
            } else {
                answer = await send()
            }
        }
        switch answer {
        case .success(let saved):
            let before = Set(config?.typesWithoutWriter ?? [])
            typesLeftWithoutWriter = saved.typesWithoutWriter.filter { !before.contains($0) }
            config = saved
            conflict = nil
            if sent.enforcement != nil { enforcementDraft = Self.draft(of: saved) }
            await refreshListing()
            return nil
        case .failure(let failure):
            problem = failure
            if failure.isConflict { await readCurrent() }
            if asking { await context.askForMore(failure) }
            return failure
        }
    }

    @discardableResult
    func set(
        _ key: ConfigKey<Bool>, to value: Bool, confirmingWith session: WebAuthenticationSession?
    ) async -> OwnerFailure? {
        await change(confirmingWith: session) { $0.set(key, to: value) }
    }

    @discardableResult
    func set(
        _ key: ConfigKey<String>, to value: String, confirmingWith session: WebAuthenticationSession?
    ) async -> OwnerFailure? {
        await change(confirmingWith: session) { $0.set(key, to: value) }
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

    // MARK: Text the owner types

    /// Keeps what the owner typed for the setting `name`, or drops it when it is what the Marfa already holds.
    ///
    /// New text clears the refusal that said why the last send failed.
    func typeDraft(_ text: String, for name: String) {
        refusals[name] = nil
        if text == heldText(name) {
            drafts[name] = nil
        } else {
            drafts[name] = text
        }
    }

    /// Sends what the owner typed for the setting `name`, and answers whether the Marfa took it.
    ///
    /// A refusal keeps the text in ``drafts`` and says why in ``refusals``, and the field shows the Marfa's value as its
    /// placeholder. A secret is never kept: its text is removed when it is sent, whatever the answer.
    ///
    /// A send for a setting already being sent returns `false` at once and sends nothing. A success clears the draft only
    /// where it still holds the text sent, so text typed while the send was in flight stays for the next send.
    ///
    /// This is the owner's own act, Return in the field or the row's Confirm, so when the Marfa asks for a recent sign-in
    /// the owner confirms it is them through `session` and the text is sent once more.
    @discardableResult
    func sendDraft(_ name: String, confirmingWith session: WebAuthenticationSession?) async -> Bool {
        await sendDraft(name, asking: true, confirmingWith: session)
    }

    /// As ``sendDraft(_:confirmingWith:)``, with no sheet when `asking` is false.
    ///
    /// A quit or a field losing focus does not ask: the owner may be on another page by now. When the Marfa asks for a
    /// recent sign-in, the text stays and ``offersConfirmation(_:)`` says so, so the row offers to confirm when the owner
    /// comes back to it.
    @discardableResult
    func sendDraft(
        _ name: String, asking: Bool, confirmingWith session: WebAuthenticationSession? = nil
    ) async -> Bool {
        guard let text = drafts[name] else { return true }
        guard inFlight.insert(name).inserted else { return false }
        defer { inFlight.remove(name) }
        let failure: OwnerFailure?
        switch SettingKeys.control(for: name) {
        case .int(let key):
            guard let number = Int(text.trimmingCharacters(in: .whitespaces)) else {
                refusals[name] = .failed(Words.settingsNotNumber.string)
                return false
            }
            failure = await change(asking: asking, confirmingWith: session) { $0.set(key, to: number) }
        case .string(let key) where key.isSecret:
            drafts[name] = nil
            failure = await change(asking: asking, confirmingWith: session) { $0.set(key, to: text) }
        case .string(let key):
            failure = await change(asking: asking, confirmingWith: session) { $0.set(key, to: text) }
        case .bool, .readOnly:
            return true
        }
        if failure == nil, drafts[name] == text { drafts[name] = nil }
        refusals[name] = failure
        return failure == nil
    }

    /// Whether the row of the setting `name` offers to confirm it is the owner and send the text again: the Marfa asked
    /// for a recent sign-in, or the owner did not confirm, and the text they typed is kept.
    func offersConfirmation(_ name: String) -> Bool {
        drafts[name] != nil && refusals[name]?.offersConfirmation == true
    }

    /// Whether the owner changed a setting or the write rules and the Marfa has not taken it.
    var hasUnsavedDraft: Bool {
        hasEnforcementChanges || drafts.contains { $0.value != heldText($0.key) }
    }

    var hasEnforcementChanges: Bool { enforcementDraft?.hasChanges ?? false }

    func registerDrafts() { slot.register("Settings", holder: self, in: context) }

    @discardableResult func unregisterDrafts() -> Task<Void, Never>? { slot.unregister(from: context) }

    /// Saves what the owner typed for each setting and the write rules they edited, for a quit or a page going.
    ///
    /// A refused save keeps its text. It answers the first reason, or `nil` when everything is saved.
    func saveDraft() async -> OwnerFailure? {
        var first: OwnerFailure?
        for name in drafts.keys.sorted() where drafts[name] != nil {
            // A setting already being sent may hold text typed since; the quit waits for the owner rather than lose it.
            if inFlight.contains(name) {
                if first == nil {
                    first = .rejected(
                        awaitingOwner > 0 ? Words.settingsStillConfirming.string : Words.settingsStillSaving.string)
                }
                continue
            }
            if await sendDraft(name, asking: false) == false, first == nil { first = refusals[name] }
        }
        guard let draft = enforcementDraft, draft.hasChanges else { return first }
        let failure = await change(asking: false) { $0.enforcement = (draft.levers, draft.revision) }
        return first ?? failure
    }

    @discardableResult
    func saveEnforcement(confirmingWith session: WebAuthenticationSession?) async -> Bool {
        guard let draft = enforcementDraft else { return false }
        return await change(confirmingWith: session) { $0.enforcement = (draft.levers, draft.revision) } == nil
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
