import BrowserDesign
import Marfa
import SwiftUI

/// The sheet that renames a sign-in or a passkey.
///
/// The name typed is the account's draft, so it is saved before the app quits. A refusal keeps it as typed and says why.
struct RenameSheet: View {
    let account: AccountModel
    @FocusState private var focused: Bool

    var body: some View {
        if let renaming = account.renaming {
            let title: Words =
                switch renaming.target {
                case .signIn: .signInsRename
                case .passkey: .youRenamePasskey
                }
            SheetForm(Text(title.string)) {
                VStack(alignment: .leading, spacing: Spacing.step6) {
                    BoxedTextField(
                        Text(Words.columnName.string),
                        text: Binding(
                            get: { account.renaming?.name ?? "" },
                            set: { account.renaming?.name = $0 }
                        )
                    )
                    .focused($focused)
                    .onSubmit(save)
                    if account.problemRow == renaming.target.id, let problem = account.problem {
                        RowDetail(Text(verbatim: problem.message(keepingDraft: true)), tone: .needsYou)
                    }
                }
            } foot: {
                CommandButton(.standard, action: account.cancelRenaming) { Text(Words.actionCancel.string) }
                    .keyboardShortcut(.cancelAction)
                CommandButton(.main, action: save) { Text(Words.actionRename.string) }
                    .keyboardShortcut(renaming.canSave ? .defaultAction : nil)
                    .disabled(!renaming.canSave)
                    .ownerWriteControl(needs: .signInsManage)
            }
            .onAppear { focused = true }
        }
    }

    private func save() {
        guard account.renaming?.canSave == true else { return }
        Task { await account.saveRenaming() }
    }
}

extension View {
    /// Shows the rename sheet while the account holds a name being typed.
    func renameSheet(_ account: AccountModel) -> some View {
        sheet(
            isPresented: Binding(
                get: { account.renaming != nil },
                set: { if !$0 { account.cancelRenaming() } })
        ) {
            RenameSheet(account: account)
                .presentationPreventsAppTermination(false)
        }
    }
}
