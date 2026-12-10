import Foundation
import Marfa
import MarfaAPI
import Observation

/// The owner's account: who they are on this Marfa, how they sign in, and where they are signed in.
@MainActor @Observable
final class AccountModel: OwnerDraftHolding {
    private(set) var load: OwnerLoad = .notLoaded
    private(set) var profile: OwnerProfile?
    private(set) var passkeys: [OwnerPasskey] = []
    private(set) var signIns: [SignIn] = []
    /// Why the passkeys and sign-ins could not be read, where the rest of the page can still be shown.
    private(set) var signInsFailure: OwnerFailure?
    /// Why the last change was not made.
    ///
    /// The owner's drafts stay as typed.
    private(set) var problem: OwnerFailure?
    /// What the Marfa said about the password, in its own words.
    private(set) var passwordProblem: String?
    /// Which apps still hold keys or data after a sign-in ended, so the owner can finish with them.
    private(set) var vendorsStillInUse: [VendorStillInUse] = []

    var nameDraft = ""
    var usernameDraft = ""
    var emailDraft = ""
    /// The passwords the owner types.
    ///
    /// Both leave the model once they are sent, whatever the Marfa answers.
    var currentPasswordDraft = ""
    var newPasswordDraft = ""

    /// The profile as it was when the drafts started, so a save sends only what the owner changed.
    private var base = ProfileWords()

    private let context: OwnerContext
    private var slot = DraftSlot()

    init(context: OwnerContext) {
        self.context = context
    }

    /// What the owner may do about their sign-ins and passkeys.
    var signInsAllowance: OwnerAllowance { context.allowance(of: .signInsManage) }
    var canManageSignIns: Bool { signInsAllowance.isAllowed }

    // MARK: Reading

    /// Reads the profile, and the passkeys and sign-ins where the credential may.
    func reload() async {
        guard !load.isLoading else { return }
        if profile == nil { load = .loading }
        switch await context.call({ server throws(MarfaError) in try await server.ownerProfile() }) {
        case .success(let read):
            profile = read
            rebase(onto: ProfileWords(read))
            load = .loaded
        case .failure(let failure):
            load = .failed(failure)
            return
        }
        guard canManageSignIns else {
            passkeys = []
            signIns = []
            signInsFailure = nil
            return
        }
        signInsFailure = nil
        switch await context.call({ server throws(MarfaError) in try await server.ownerPasskeys() }) {
        case .success(let read): passkeys = read
        case .failure(let failure): signInsFailure = failure
        }
        switch await context.call({ server throws(MarfaError) in try await server.signIns() }) {
        case .success(let read): signIns = read
        case .failure(let failure): signInsFailure = failure
        }
    }

    // MARK: Profile

    private var words: ProfileWords { ProfileWords(name: nameDraft, username: usernameDraft, email: emailDraft) }

    var hasUnsavedDraft: Bool { profile != nil && words != base }

    /// Takes `current` as the drafts' start: a field the owner left alone takes its current value, and one they changed
    /// stays as typed.
    private func rebase(onto current: ProfileWords) {
        if nameDraft == base.name { nameDraft = current.name }
        if usernameDraft == base.username { usernameDraft = current.username }
        if emailDraft == base.email { emailDraft = current.email }
        base = current
    }

    /// Keeps the drafts safe: the app saves them before it quits.
    func registerDrafts() { slot.register("Account", holder: self, in: context) }

    @discardableResult func unregisterDrafts() -> Task<Void, Never>? { slot.unregister(from: context) }

    /// Saves what the owner changed in the name, username and email.
    ///
    /// A field they left alone is not sent, so a change made elsewhere to it stays. A refusal keeps every draft as typed,
    /// and so does a field they type in while the save is under way.
    @discardableResult
    func saveProfile() async -> Bool {
        await save(asking: true) == nil
    }

    func saveDraft() async -> OwnerFailure? { await save(asking: false) }

    private func save(asking: Bool) async -> OwnerFailure? {
        guard hasUnsavedDraft else { return nil }
        problem = nil
        let sent = words
        let name = nameDraft != base.name ? nameDraft : nil
        let username = usernameDraft != base.username ? usernameDraft : nil
        let email: Replacement<String>? =
            emailDraft == base.email ? nil : (emailDraft.isEmpty ? .clear : .set(emailDraft))
        let instance = context.instanceID
        switch await context.call({ server throws(MarfaError) in
            try await server.updateOwnerProfile(name: name, username: username, email: email, expecting: instance)
        }) {
        case .success(let saved):
            self.profile = saved
            // A field the owner typed in while the save was under way keeps what they typed.
            base = sent
            rebase(onto: ProfileWords(saved))
            return nil
        case .failure(let failure):
            problem = failure
            if asking { await context.askForMore(failure) }
            return failure
        }
    }

    // MARK: Password

    /// Whether the drafts hold both passwords.
    var canChangePassword: Bool { !currentPasswordDraft.isEmpty && !newPasswordDraft.isEmpty }

    /// Changes the password.
    ///
    /// Both passwords leave the model as soon as they are sent, whatever the Marfa answers, so neither stays in memory; a
    /// refusal says why and the owner types them again.
    @discardableResult
    func changePassword() async -> Bool {
        guard canChangePassword else { return false }
        problem = nil
        passwordProblem = nil
        let current = currentPasswordDraft
        let new = newPasswordDraft
        currentPasswordDraft = ""
        newPasswordDraft = ""
        switch await context.call({ server throws(MarfaError) in
            try await Client(server).changePassword(from: current, to: new)
        }) {
        case .success(.changed):
            return true
        case .success(.currentPasswordWrong(let message)), .success(.newPasswordRefused(let message)):
            passwordProblem = message
        case .success(.notPermitted):
            let failure = OwnerFailure.notPermitted(InstancePermission.signInsManage.rawValue)
            problem = failure
            await context.askForMore(failure)
        case .success(.tooManyAttempts):
            passwordProblem = String(localized: "Too many tries. Wait a little, then try again.", bundle: .module)
        case .failure(let failure):
            problem = failure
        }
        return false
    }

    // MARK: Passkeys

    func remove(passkey id: String) async {
        guard canManageSignIns else { return }
        problem = nil
        let instance = context.instanceID
        switch await context.call({ server throws(MarfaError) in
            try await server.deleteOwnerPasskey(id: id, expecting: instance)
        }) {
        case .success: passkeys.removeAll { $0.id == id }
        case .failure(let failure):
            if failure.isGone { passkeys.removeAll { $0.id == id } }
            await refuse(failure)
        }
    }

    // MARK: Sign-ins

    /// Ends one sign-in.
    ///
    /// An app's own keys and data are kept unless the owner chose otherwise.
    func end(signIn id: String, revokingKeys: Bool = false) async {
        guard canManageSignIns else { return }
        problem = nil
        let instance = context.instanceID
        switch await context.call({ server throws(MarfaError) in
            try await server.end(signIn: id, revokingKeys: revokingKeys, expecting: instance)
        }) {
        case .success(let ending):
            signIns.removeAll { $0.id == id }
            vendorsStillInUse = ending.vendorsStillInUse
        case .failure(let failure):
            if failure.isGone { signIns.removeAll { $0.id == id } }
            await refuse(failure)
        }
    }

    /// Ends every sign-in of a kind except the ones named, such as every browser but this one.
    func endAll(of kind: SignInKind, keeping kept: Set<String> = []) async {
        guard canManageSignIns else { return }
        problem = nil
        let instance = context.instanceID
        switch await context.call({ server throws(MarfaError) in
            try await server.endSignIns(ofKind: kind, keeping: kept, expecting: instance)
        }) {
        case .success(let ended):
            let gone = Set(ended.ended)
            signIns.removeAll { gone.contains($0.id) }
            if let first = ended.failed.first { problem = OwnerFailure(first.error) }
        case .failure(let failure): await refuse(failure)
        }
    }

    /// Says why the owner's action was not done, and offers to sign in again where that would let it.
    private func refuse(_ failure: OwnerFailure) async {
        problem = failure
        await context.askForMore(failure)
    }
}

/// The three words of the owner's profile that the drafts hold.
struct ProfileWords: Hashable, Sendable {
    var name = ""
    var username = ""
    var email = ""

    init(name: String = "", username: String = "", email: String = "") {
        self.name = name
        self.username = username
        self.email = email
    }

    init(_ profile: OwnerProfile) {
        self.init(name: profile.name ?? "", username: profile.username ?? "", email: profile.email ?? "")
    }
}
