import BrowserDesign
import SwiftUI

/// The sheet that makes a type.
///
/// Create is off until the name and label are valid; Return creates and Escape cancels.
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
                    set: { types.newType.name = $0 }))
            BoxedTextField(
                Text(Words.typeNewLabel.string),
                text: Binding(
                    get: { types.newType.label },
                    set: { types.newType.label = $0 }))
            BoxedTextField(
                Text(Words.typeNewPlural.string),
                text: Binding(
                    get: { types.newType.plural },
                    set: { types.newType.plural = $0 }))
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
            CommandButton(.plain, action: { isPresented = false }) {
                Text(Words.typeCancel.string)
            }
            .keyboardShortcut(.cancelAction)
            CommandButton(.main, action: create) {
                Text(Words.typeNewCreate.string)
            }
            .disabled(!types.newType.isValid)
            .keyboardShortcut(.defaultAction)
        }
    }

    private func create() {
        Task {
            let types = surface.models.types
            let id = types.newType.type.id
            if let problem = await types.makeNewType() {
                failure = problem.message
                return
            }
            isPresented = false
            made(id)
        }
    }
}
