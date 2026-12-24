import BrowserDesign
import Marfa
import SwiftUI

/// The sheet that makes a type.
///
/// The fields and Create need `schema.write`, which the sheet reads itself: it is presented from the list, outside the
/// page's environment. Create is off until the name and label are valid; Return creates, and Cancel or Escape empties
/// what was typed.
struct NewTypeSheet: View {
    let surface: OwnerSurface
    @Binding var isPresented: Bool
    /// What the sheet does with the type the Marfa made, such as opening its page.
    let made: (String) -> Void
    @State private var failure: String?

    var body: some View {
        let types = surface.models.types
        SheetForm(Text(Words.typeNewTitle.string), message: Text(Words.typeNewMessage.string)) {
            BoxedTextField(
                Text(Words.typeNewName.string),
                text: Binding(
                    get: { types.newType.name },
                    set: { types.newType.name = $0 })
            )
            .ownerWriteControl(needs: .schemaWrite)
            BoxedTextField(
                Text(Words.typeNewLabel.string),
                text: Binding(
                    get: { types.newType.label },
                    set: { types.newType.label = $0 })
            )
            .ownerWriteControl(needs: .schemaWrite)
            BoxedTextField(
                Text(Words.typeNewPlural.string),
                text: Binding(
                    get: { types.newType.plural },
                    set: { types.newType.plural = $0 })
            )
            .ownerWriteControl(needs: .schemaWrite)
            if types.newType.isStarted {
                Text(verbatim: "user.\(types.newType.name)")
                    .textStyle(.callout)
                    .foregroundStyle(DesignColor.textSecondary)
            }
            if let failure {
                Text(verbatim: failure)
                    .textStyle(.callout)
                    .foregroundStyle(DesignColor.needsYou)
            }
        } foot: {
            CommandButton(.plain, action: cancel) {
                Text(Words.typeCancel.string)
            }
            .disabled(types.isUnderWay(.create))
            .keyboardShortcut(.cancelAction)
            CommandButton(.main, action: create) {
                Text(Words.typeNewCreate.string)
            }
            .disabled(!types.newType.isValid || types.isUnderWay(.create))
            .ownerWriteControl(needs: .schemaWrite)
            .keyboardShortcut(.defaultAction)
        }
        .environment(\.ownerAccess, surface.access(.types))
        .environment(\.ownerGrants, surface.grants)
    }

    private func cancel() {
        surface.models.types.cancelNewType()
        failure = nil
        isPresented = false
    }

    private func create() {
        Task {
            let types = surface.models.types
            let id = types.newType.type.id
            if let problem = await types.makeNewType() {
                failure = problem.message
                return
            }
            failure = nil
            isPresented = false
            made(id)
        }
    }
}
