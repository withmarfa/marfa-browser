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
    /// Whether `signIns` holds what the Marfa gave, so the page counts them only then.
    private(set) var signInsRead = false
    /// Why the passkeys and sign-ins could not be read, where the rest of the page can still be shown.
    private(set) var signInsFailure: OwnerFailure?
    /// Why the last change was not made.
    ///
    /// The owner's drafts stay as typed.
    private(set) var problem: OwnerFailure?
    /// The passkey or sign-in the last refusal was about, so the page says why under its row; `nil` for the page.
    private(set) var problemRow: String?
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
    /// The name the owner is typing for a sign-in or a passkey, until it is saved or let go.
    var renaming: Renaming?

    /// The sign-in this app reaches the Marfa with, so the page never ends it by mistake.
    ///
    /// An app's sign-in is its grant's ID, read from the grants where the credential may; a key's is the key's own ID.
    /// It is `nil` while it cannot be read.
    private(set) var ownSignInID: String?
    /// The kind of sign-in this app reaches the Marfa with.
    var ownSignInKind: SignInKind { context.clientID == nil ? .key : .app }

    /// The profile as it was when the drafts started, so a save sends only what the owner changed.
    private var base = ProfileWords()

    private let context: OwnerContext
    /// The Keys page's model, read again when an ending revokes keys.
    private let keys: KeysModel?
    private var slot = DraftSlot()

    init(context: OwnerContext, keys: KeysModel? = nil) {
        self.context = context
        self.keys = keys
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
            signInsRead = false
            signInsFailure = nil
            return
        }
        signInsFailure = nil
        switch await context.call({ server throws(MarfaError) in try await server.ownerPasskeys() }) {
        case .success(let read): passkeys = read
        case .failure(let failure): signInsFailure = failure
        }
        await readSignIns()
        await readOwnSignIn()
    }

    private func readSignIns() async {
        switch await context.call({ server throws(MarfaError) in try await server.signIns() }) {
        case .success(let read):
            signIns = read
            signInsRead = true
        case .failure(let failure): signInsFailure = failure
        }
    }

    /// Reads the sign-ins and the keys again after an ending revoked keys, or an app was given less access, which ends
    /// the keys it made beyond it: they leave both lists.
    func keysWereRevoked() async {
        if canManageSignIns { await readSignIns() }
        await keys?.reload()
    }

    private func readOwnSignIn() async {
        if let clientID = context.clientID {
            guard context.allowance(of: .grantsManage).isAllowed else { return }
            if case .success(let grants) = await context.call({ server throws(MarfaError) in
                try await server.appGrants()
            }) {
                ownSignInID = grants.first { $0.clientID == clientID }?.id
            }
        } else if case .success(let key) = await context.call({ server throws(MarfaError) in
            try await server.currentKey()
        }) {
            ownSignInID = key.id
        }
    }

    /// Whether `signIn` is the one this app reaches the Marfa with.
    func isOwn(_ signIn: SignIn) -> Bool { signIn.id == ownSignInID }

    /// Whether `signIn` can be ended without ending this app's own.
    ///
    /// While the app cannot tell which sign-in is its own, it ends none of its own kind.
    func canEnd(_ signIn: SignIn) -> Bool {
        canManageSignIns && !isOwn(signIn) && (signIn.kind != ownSignInKind || ownSignInID != nil)
    }

    /// Whether the Marfa renames `signIn`: an app or a key, never a browser.
    static func canRename(_ signIn: SignIn) -> Bool { signIn.kind == .app || signIn.kind == .key }

    /// Whether ending `signIn` may also revoke the keys it made without revoking the key this app reaches the Marfa with.
    ///
    /// A key an app made names the app's sign-in in `mintedBy`, so that app's keys are never revoked from here. While the
    /// app signs in with a key it cannot find among the sign-ins, it revokes none.
    func canRevokeKeys(of signIn: SignIn) -> Bool {
        guard ownSignInKind == .key else { return true }
        guard let own = ownSignInID, let mine = signIns.first(where: { $0.id == own }) else { return false }
        return mine.mintedBy != signIn.id
    }

    /// Whether ending every sign-in of `kind` may also revoke the keys they made.
    func canRevokeKeys(ofAll kind: SignInKind) -> Bool {
        signIns.filter { $0.kind == kind }.allSatisfy(canRevokeKeys(of:))
    }

    /// The keys an app or a key made, and the keys those keys made, which stay when it ends unless the owner revokes
    /// them too.
    func keysMade(by signIn: SignIn) -> Int { keysMade(bySignIn: signIn.id) }

    /// The keys the sign-in `id` made and the keys those keys made, such as an app's, whose sign-in is its grant.
    func keysMade(bySignIn id: String) -> Int { signIns.count { $0.kind == .key && $0.mintedBy == id } }

    // MARK: Profile

    private var words: ProfileWords { ProfileWords(name: nameDraft, username: usernameDraft, email: emailDraft) }

    /// Whether the owner changed the name, username or email and has not saved it.
    var hasProfileChange: Bool { profile != nil && words != base }

    var hasUnsavedDraft: Bool { hasProfileChange || renaming?.hasChange == true }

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

    func saveDraft() async -> OwnerFailure? {
        if let failure = await save(asking: false) { return failure }
        return await rename(asking: false)
    }

    private func save(asking: Bool) async -> OwnerFailure? {
        guard hasProfileChange else { return nil }
        problem = nil
        problemRow = nil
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
        problemRow = nil
        passwordProblem = nil
        let current = currentPasswordDraft
        let new = newPasswordDraft
        currentPasswordDraft = ""
        newPasswordDraft = ""
        let instance = context.instanceID
        switch await context.call({ server throws(MarfaError) in
            try await Client(server).changePassword(from: current, to: new, expecting: instance)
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
            passwordProblem = Words.accountTooManyAttempts.string
        case .failure(let failure):
            problem = failure
        }
        return false
    }

    // MARK: Passkeys

    func remove(passkey id: String) async {
        guard canManageSignIns else { return }
        clearProblem()
        let instance = context.instanceID
        switch await context.call({ server throws(MarfaError) in
            try await server.deleteOwnerPasskey(id: id, expecting: instance)
        }) {
        case .success: passkeys.removeAll { $0.id == id }
        case .failure(let failure):
            if failure.isGone { passkeys.removeAll { $0.id == id } }
            await refuse(failure, about: id)
        }
    }

    /// The address where the owner adds a passkey in their browser, or `nil` when it could not be read.
    func passkeyAddURL() async -> URL? {
        guard canManageSignIns else { return nil }
        clearProblem()
        switch await context.call({ server throws(MarfaError) in try await server.passkeyAddURL() }) {
        case .success(let url): return url
        case .failure(let failure):
            await refuse(failure)
            return nil
        }
    }

    // MARK: Renaming

    /// Starts renaming a sign-in, from the name it has.
    func startRenaming(_ signIn: SignIn) {
        renaming = Renaming(target: .signIn(signIn.id), original: signIn.name)
    }

    /// Starts renaming a passkey, from the name it has.
    func startRenaming(_ passkey: OwnerPasskey) {
        renaming = Renaming(target: .passkey(passkey.id), original: passkey.name ?? "")
    }

    /// Lets the name the owner was typing go.
    func cancelRenaming() { renaming = nil }

    /// Saves the name the owner typed, and ends the renaming once it is saved.
    ///
    /// A refusal keeps the name as typed and says why.
    @discardableResult
    func saveRenaming() async -> Bool { await rename(asking: true) == nil }

    private func rename(asking: Bool) async -> OwnerFailure? {
        guard let sent = renaming, canManageSignIns else { return nil }
        // A blank name, or the one it had, changes nothing to keep.
        guard sent.canSave else {
            renaming = nil
            return nil
        }
        clearProblem()
        let name = sent.trimmedName
        let instance = context.instanceID
        let result: Result<Void, OwnerFailure>
        switch sent.target {
        case .signIn(let id):
            result = await context.call({ server throws(MarfaError) in
                try await server.rename(signIn: id, to: name, expecting: instance)
            }).map { renamed in
                if let index = signIns.firstIndex(where: { $0.id == id }) { signIns[index] = renamed }
            }
        case .passkey(let id):
            result = await context.call({ server throws(MarfaError) in
                try await server.rename(passkey: id, to: name, expecting: instance)
            }).map { renamed in
                if let index = passkeys.firstIndex(where: { $0.id == id }) { passkeys[index] = renamed }
            }
        }
        switch result {
        case .success:
            if renaming == sent { renaming = nil }
            return nil
        case .failure(let failure):
            if failure.isGone {
                signIns.removeAll { $0.id == sent.target.id }
                passkeys.removeAll { $0.id == sent.target.id }
                renaming = nil
            }
            problem = failure
            problemRow = sent.target.id
            if asking { await context.askForMore(failure) }
            return failure
        }
    }

    // MARK: Sign-ins

    /// Whether every sign-in of `kind` can be ended without ending this app's own.
    ///
    /// While the app cannot tell which sign-in is its own, it does not end the sign-ins of its own kind.
    func canEndAll(of kind: SignInKind) -> Bool {
        canManageSignIns && (kind != ownSignInKind || ownSignInID != nil)
    }

    /// Ends one sign-in.
    ///
    /// An app's own keys and data are kept unless the owner chose otherwise.
    func end(_ signIn: SignIn, revokingKeys: Bool = false) async {
        guard canEnd(signIn), !revokingKeys || canRevokeKeys(of: signIn) else { return }
        clearProblem()
        let id = signIn.id
        let instance = context.instanceID
        switch await context.call({ server throws(MarfaError) in
            try await server.end(signIn: id, revokingKeys: revokingKeys, expecting: instance)
        }) {
        case .success(let ending):
            signIns.removeAll { $0.id == id }
            vendorsStillInUse = ending.vendorsStillInUse
            if revokingKeys { await keysWereRevoked() }
        case .failure(let failure):
            if failure.isGone { signIns.removeAll { $0.id == id } }
            await refuse(failure, about: id)
        }
    }

    /// Ends every sign-in of a kind but this app's own and the ones named, such as every browser but this one.
    func endAll(of kind: SignInKind, keeping kept: Set<String> = [], revokingKeys: Bool = false) async {
        guard canEndAll(of: kind), !revokingKeys || canRevokeKeys(ofAll: kind) else { return }
        clearProblem()
        let instance = context.instanceID
        let keeping = kept.union([ownSignInID].compactMap(\.self))
        switch await context.call({ server throws(MarfaError) in
            try await server.endSignIns(ofKind: kind, keeping: keeping, revokingKeys: revokingKeys, expecting: instance)
        }) {
        case .success(let ended):
            let gone = Set(ended.ended)
            signIns.removeAll { gone.contains($0.id) }
            if let first = ended.failed.first {
                problem = OwnerFailure(first.error)
                problemRow = first.id
            }
            if revokingKeys { await keysWereRevoked() }
        case .failure(let failure): await refuse(failure)
        }
    }

    private func clearProblem() {
        problem = nil
        problemRow = nil
    }

    /// Says why the owner's action was not done, and offers to sign in again where that would let it.
    private func refuse(_ failure: OwnerFailure, about row: String? = nil) async {
        problem = failure
        problemRow = row
        await context.askForMore(failure)
    }
}

/// A name the owner is typing for a sign-in or a passkey.
struct Renaming: Hashable, Sendable {
    enum Target: Hashable, Sendable {
        case signIn(String)
        case passkey(String)

        var id: String {
            switch self {
            case .signIn(let id), .passkey(let id): id
            }
        }
    }

    let target: Target
    let original: String
    var name: String

    init(target: Target, original: String) {
        self.target = target
        self.original = original
        self.name = original
    }

    var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    /// Whether the name typed is one to save: not empty, and not the name it had.
    var canSave: Bool { !trimmedName.isEmpty && trimmedName != original }
    var hasChange: Bool { name != original }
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
