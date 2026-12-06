import Foundation
import Marfa
import MarfaAPI
import Observation

/// The owner's account: who they are on this Marfa, how they sign in, and where they are signed in.
@MainActor @Observable
public final class AccountModel: OwnerDraftHolding {
    public private(set) var load: OwnerLoad = .notLoaded
    public private(set) var profile: OwnerProfile?
    public private(set) var passkeys: [OwnerPasskey] = []
    public private(set) var signIns: [SignIn] = []
    /// Why the passkeys and sign-ins could not be read, where the rest of the page can still be shown.
    public private(set) var signInsFailure: OwnerFailure?
    /// Why the last change was not made.
    ///
    /// The owner's drafts stay as typed.
    public private(set) var problem: OwnerFailure?
    /// What the Marfa said about the password, in its own words.
    public private(set) var passwordProblem: String?
    /// Which apps still hold keys or data after a sign-in ended, so the owner can finish with them.
    public private(set) var vendorsStillInUse: [VendorStillInUse] = []

    public var nameDraft = ""
    public var usernameDraft = ""
    public var emailDraft = ""
    public var currentPasswordDraft = ""
    public var newPasswordDraft = ""

    private let context: OwnerContext
    private var registration: Any?

    public init(context: OwnerContext) {
        self.context = context
    }

    /// What the owner may do about their sign-ins and passkeys.
    public var signInsAllowance: OwnerAllowance { context.allowance(of: .signInsManage) }
    public var canManageSignIns: Bool { signInsAllowance.isAllowed }

    /// The sign-ins of one kind, such as every other browser.
    public func signIns(of kind: SignInKind) -> [SignIn] { signIns.filter { $0.kind == kind } }

    // MARK: Reading

    /// Reads the profile, and the passkeys and sign-ins where the credential may.
    public func reload() async {
        guard !load.isLoading else { return }
        if profile == nil { load = .loading }
        switch await context.call({ server throws(MarfaError) in try await server.ownerProfile() }) {
        case .success(let read):
            let keepDrafts = hasUnsavedDraft
            profile = read
            if !keepDrafts { discardDraft() }
            load = .loaded
        case .failure(let failure):
            load = .failed(failure)
            await context.askForMore(failure)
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

    public var hasUnsavedDraft: Bool {
        guard let profile else { return false }
        return nameDraft != (profile.name ?? "") || usernameDraft != (profile.username ?? "")
            || emailDraft != (profile.email ?? "")
    }

    /// Keeps the drafts safe: the app saves them before it quits.
    public func registerDrafts() {
        registration = context.register("Account", holder: self)
    }

    /// Saves what changed in the name, username and email.
    ///
    /// A refusal keeps every draft as typed.
    @discardableResult
    public func saveProfile() async -> Bool {
        await saveDraft() == nil
    }

    public func saveDraft() async -> OwnerFailure? {
        guard let profile, hasUnsavedDraft else { return nil }
        problem = nil
        let name = nameDraft != (profile.name ?? "") ? nameDraft : nil
        let username = usernameDraft != (profile.username ?? "") ? usernameDraft : nil
        let email: Replacement<String>? =
            emailDraft == (profile.email ?? "") ? nil : (emailDraft.isEmpty ? .clear : .set(emailDraft))
        let instance = context.instanceID
        switch await context.call({ server throws(MarfaError) in
            try await server.updateOwnerProfile(name: name, username: username, email: email, expecting: instance)
        }) {
        case .success(let saved):
            self.profile = saved
            nameDraft = saved.name ?? ""
            usernameDraft = saved.username ?? ""
            emailDraft = saved.email ?? ""
            return nil
        case .failure(let failure):
            problem = failure
            await context.askForMore(failure)
            return failure
        }
    }

    /// Puts the profile's own values back in the drafts.
    public func discardDraft() {
        guard let profile else { return }
        nameDraft = profile.name ?? ""
        usernameDraft = profile.username ?? ""
        emailDraft = profile.email ?? ""
    }

    public func replaceAvatar(with image: Data) async {
        problem = nil
        let instance = context.instanceID
        switch await context.call({ server throws(MarfaError) in
            try await server.replaceOwnerAvatar(image, expecting: instance)
        }) {
        case .success(let saved): profile = saved
        case .failure(let failure): problem = failure
        }
    }

    public func removeAvatar() async {
        problem = nil
        let instance = context.instanceID
        switch await context.call({ server throws(MarfaError) in
            try await server.updateOwnerProfile(removingAvatar: true, expecting: instance)
        }) {
        case .success(let saved): profile = saved
        case .failure(let failure): problem = failure
        }
    }

    // MARK: Password

    /// Whether the drafts hold both passwords.
    public var canChangePassword: Bool { !currentPasswordDraft.isEmpty && !newPasswordDraft.isEmpty }

    /// Changes the password.
    ///
    /// Both drafts stay as typed until the Marfa takes the change, so a wrong current password costs the owner nothing to
    /// try again.
    @discardableResult
    public func changePassword() async -> Bool {
        guard canChangePassword else { return false }
        problem = nil
        passwordProblem = nil
        let current = currentPasswordDraft
        let new = newPasswordDraft
        switch await context.call({ server throws(MarfaError) in
            try await Client(server).changePassword(from: current, to: new)
        }) {
        case .success(.changed):
            currentPasswordDraft = ""
            newPasswordDraft = ""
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

    public func rename(passkey id: String, to name: String) async {
        guard canManageSignIns else { return }
        problem = nil
        let instance = context.instanceID
        switch await context.call({ server throws(MarfaError) in
            try await server.rename(passkey: id, to: name, expecting: instance)
        }) {
        case .success(let renamed):
            if let index = passkeys.firstIndex(where: { $0.id == id }) { passkeys[index] = renamed }
        case .failure(let failure): problem = failure
        }
    }

    public func remove(passkey id: String) async {
        guard canManageSignIns else { return }
        problem = nil
        let instance = context.instanceID
        switch await context.call({ server throws(MarfaError) in
            try await server.deleteOwnerPasskey(id: id, expecting: instance)
        }) {
        case .success: passkeys.removeAll { $0.id == id }
        case .failure(let failure):
            if failure.isGone { passkeys.removeAll { $0.id == id } }
            problem = failure
        }
    }

    /// The address the owner opens in the browser to add a passkey.
    public func passkeyAddURL() async -> URL? {
        guard canManageSignIns else { return nil }
        problem = nil
        switch await context.call({ server throws(MarfaError) in try await server.passkeyAddURL() }) {
        case .success(let url): return url
        case .failure(let failure):
            problem = failure
            return nil
        }
    }

    // MARK: Sign-ins

    public func rename(signIn id: String, to name: String) async {
        guard canManageSignIns else { return }
        problem = nil
        let instance = context.instanceID
        switch await context.call({ server throws(MarfaError) in
            try await server.rename(signIn: id, to: name, expecting: instance)
        }) {
        case .success(let renamed):
            if let index = signIns.firstIndex(where: { $0.id == id }) { signIns[index] = renamed }
        case .failure(let failure): problem = failure
        }
    }

    /// Ends one sign-in.
    ///
    /// An app's own keys and data are kept unless the owner chose otherwise.
    public func end(signIn id: String, revokingKeys: Bool = false) async {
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
            problem = failure
        }
    }

    /// Ends every sign-in of a kind except the ones named, such as every browser but this one.
    public func endAll(of kind: SignInKind, keeping kept: Set<String> = []) async {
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
        case .failure(let failure): problem = failure
        }
    }
}
