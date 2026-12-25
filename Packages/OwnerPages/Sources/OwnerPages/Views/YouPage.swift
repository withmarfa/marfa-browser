import BrowserCore
import BrowserDesign
import Marfa
import MarfaAPI
import SwiftUI

/// The owner: their profile, their password and the passkeys they sign in with.
struct YouPage: View {
    let surface: OwnerSurface
    @State private var changingPassword = false
    @State private var passwordChanged = false
    @State private var removing: OwnerPasskey?
    @State private var passkeyAddressRefused = false
    @FocusState private var field: ProfileField?
    @Environment(\.openURL) private var openURL

    private enum ProfileField: Hashable {
        case name, username, email
    }

    var body: some View {
        let account = surface.models.account
        OwnerPageView(
            surface: surface, page: .account, hasContent: account.profile != nil,
            load: account.load, reload: account.reload
        ) {
            MarfaHead(Text(Words.sectionYou.string)) { EmptyView() }
        } content: {
            profile
            password
            passkeys
            signedIn
        }
        .renameSheet(account)
        .sheet(isPresented: $changingPassword) {
            PasswordSheet(account: account) { passwordChanged = true }
                .presentationPreventsAppTermination(false)
        }
        .alert(
            Text(verbatim: Words.removePasskeyTitle(removing.map(Self.name(of:)) ?? "")),
            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
            presenting: removing
        ) { passkey in
            Button(Words.actionCancel.string, role: .cancel) {}
                .keyboardShortcut(.defaultAction)
            Button(role: .destructive) {
                Task { await account.remove(passkey: passkey.id) }
            } label: {
                Text(Words.actionRemove.string)
            }
        } message: { _ in
            Text(Words.youRemovePasskeyMessage.string)
        }
        .dialogPreventsAppTermination(false)
    }

    // MARK: Profile

    private var profile: some View {
        let account = surface.models.account
        @Bindable var bindable = account
        let problem = account.problemRow == nil ? account.problem : nil
        return SurfaceSection(
            Text(Words.youProfile.string),
            caption: problem.map {
                Text(verbatim: $0.message(keepingDraft: true)).foregroundStyle(DesignColor.needsYou)
            }
        ) {
            profileRow(Text(Words.youName.string), detail: nil, text: $bindable.nameDraft, field: .name)
            profileRow(
                Text(Words.youUsername.string), detail: Text(Words.youUsernameDetail.string),
                text: $bindable.usernameDraft, field: .username)
            profileRow(
                Text(Words.youEmail.string), detail: Text(Words.youEmailDetail.string), text: $bindable.emailDraft,
                field: .email)
        }
        // A field the owner leaves is saved, as Return saves it.
        .onChange(of: field) { old, _ in
            if old != nil { save() }
        }
    }

    private func profileRow(_ name: Text, detail: Text?, text: Binding<String>, field: ProfileField) -> some View {
        SurfaceRow(name, detail: detail) {
            BoxedTextField(name, text: text)
                .focused($field, equals: field)
                .onSubmit(save)
                .scaledFrame(width: ControlWidth.text)
                .ownerWriteControl()
        }
    }

    private func save() {
        guard surface.models.account.hasProfileChange else { return }
        Task { await surface.models.account.saveProfile() }
    }

    // MARK: Password

    private var password: some View {
        let account = surface.models.account
        return SurfaceSection(Text(Words.youPassword.string)) {
            SurfaceRow(Text(Words.youPassword.string)) {
                RowDetail(Text(Words.youPasswordDetail.string))
                if let problem = account.passwordProblem {
                    RowDetail(Text(verbatim: problem), tone: .needsYou)
                } else if passwordChanged {
                    RowDetail(Text(Words.youPasswordChanged.string))
                }
            } trailing: {
                CommandButton(.standard, isSmall: true) {
                    passwordChanged = false
                    changingPassword = true
                } label: {
                    Text(Words.actionChange.string)
                }
                .ownerWriteControl(needs: .signInsManage)
            }
        }
    }

    // MARK: Passkeys

    private var passkeys: some View {
        let account = surface.models.account
        return SurfaceSection(
            Text(Words.youPasskeys.string),
            count: account.canManageSignIns ? Text(verbatim: String(account.passkeys.count)) : nil,
            caption: Text(verbatim: Words.passkeysCaption(surface.instanceHost))
        ) {
            if !account.canManageSignIns {
                SurfaceRow(Text(Words.lockedPasskeys.string))
            } else if let failure = account.signInsFailure, account.passkeys.isEmpty {
                SurfaceRow(Text(verbatim: failure.message(keepingDraft: false)))
            } else if account.passkeys.isEmpty {
                SurfaceRow(Text(Words.youNoPasskeys.string))
            }
            ForEach(account.passkeys, id: \.id) { passkey in
                passkeyRow(passkey)
            }
            if passkeyAddressRefused {
                SurfaceRow(Text(Words.youPasskeyAddressRefused.string))
            }
        } accessory: {
            CommandButton(.standard, isSmall: true, action: addPasskey) { Text(Words.youAddPasskey.string) }
                .ownerWriteControl(needs: .signInsManage)
        }
    }

    // MARK: Signed In

    /// This Mac's sign-in to the Marfa, at the foot of the page, where a Mac puts an account's Sign Out.
    private var signedIn: some View {
        SurfaceSection {
            SurfaceRow(Text(Words.youSignedInHere.string), detail: Text(verbatim: surface.instanceHost)) {
                CommandButton(isSmall: true) {
                    Task { await surface.signOut() }
                } label: {
                    Text(Words.actionSignOut.string)
                }
            }
        }
    }

    private func passkeyRow(_ passkey: OwnerPasskey) -> some View {
        let account = surface.models.account
        return SurfaceRow(Text(verbatim: Self.name(of: passkey))) {
            RowTile(.key)
        } detail: {
            RowDetail(Text(verbatim: Self.detail(of: passkey)))
            if account.problemRow == passkey.id, let problem = account.problem {
                RowDetail(Text(verbatim: problem.message(keepingDraft: false)), tone: .needsYou)
            }
        } trailing: {
            IconMenu {
                Button(Words.actionRenameMenu.string) { account.startRenaming(passkey) }
                Button(Words.actionRemoveMenu.string, role: .destructive) { removing = passkey }
            }
            .ownerWriteControl(needs: .signInsManage)
        }
        .contextMenu {
            Button(Words.actionRenameMenu.string) { account.startRenaming(passkey) }
                .ownerWriteControl(needs: .signInsManage)
            Button(Words.actionRemoveMenu.string, role: .destructive) { removing = passkey }
                .ownerWriteControl(needs: .signInsManage)
        }
    }

    static func name(of passkey: OwnerPasskey) -> String {
        passkey.name.flatMap { $0.isEmpty ? nil : $0 } ?? Words.youPasskeyUnnamed.string
    }

    static func detail(of passkey: OwnerPasskey, now: Date = .now) -> String {
        let added = Words.dayInSentence(passkey.createdAt, now: now)
        guard let used = passkey.lastUsedAt else { return Words.passkeyAdded(added) }
        return Words.passkeyAddedUsed(added, Words.dayInSentence(used, now: now))
    }

    /// Opens the Marfa's own page for adding a passkey in the owner's browser, where the passkey is made.
    private func addPasskey() {
        Task {
            passkeyAddressRefused = false
            guard let url = await surface.models.account.passkeyAddURL() else { return }
            // The address comes from the server; a passkey works only on the Marfa's own host, so nothing else opens.
            guard ServerLink.opens(url, onHost: surface.instanceHost) else {
                passkeyAddressRefused = true
                return
            }
            openURL(url)
        }
    }
}

/// The sheet that changes the owner's password.
///
/// Both passwords leave the model when they are sent, whatever the Marfa answers, and when the sheet closes.
private struct PasswordSheet: View {
    let account: AccountModel
    let onChanged: () -> Void
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool
    @State private var sending = false

    var body: some View {
        @Bindable var bindable = account
        SheetForm(Text(Words.youChangePassword.string), message: Text(Words.youPasswordDetail.string)) {
            VStack(alignment: .leading, spacing: Spacing.step8) {
                SecureField(text: $bindable.currentPasswordDraft) { Text(Words.youCurrentPassword.string) }
                    .textContentType(.password)
                    .focused($focused)
                SecureField(text: $bindable.newPasswordDraft) { Text(Words.youNewPassword.string) }
                    .textContentType(.newPassword)
                    .onSubmit(change)
                if let problem = account.passwordProblem {
                    RowDetail(Text(verbatim: problem), tone: .needsYou)
                } else if account.problemRow == nil, let problem = account.problem {
                    RowDetail(Text(verbatim: problem.message(keepingDraft: false)), tone: .needsYou)
                }
            }
            .textFieldStyle(.roundedBorder)
        } foot: {
            CommandButton(.standard, action: close) { Text(Words.actionCancel.string) }
                .keyboardShortcut(.cancelAction)
            CommandButton(.main, action: change) { Text(Words.youChangePassword.string) }
                .keyboardShortcut(account.canChangePassword ? .defaultAction : nil)
                .disabled(!account.canChangePassword || sending)
                .ownerWriteControl(needs: .signInsManage)
        }
        .onAppear { focused = true }
        .onDisappear(perform: clear)
    }

    private func change() {
        guard account.canChangePassword, !sending else { return }
        sending = true
        Task {
            let changed = await account.changePassword()
            sending = false
            focused = true
            if changed {
                onChanged()
                dismiss()
            }
        }
    }

    private func close() {
        clear()
        dismiss()
    }

    private func clear() {
        account.currentPasswordDraft = ""
        account.newPasswordDraft = ""
    }
}
