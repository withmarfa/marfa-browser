import BrowserCore
import BrowserDesign
import SwiftUI

/// The Change Type sheet: a pop-up of types that opens on the item's own, and a line for each field the chosen type
/// requires that the item lacks.
///
/// It registers its text with `UnsavedText` while it is open, and Escape cancels it as Cancel does.
struct ChangeTypeSheet: View {
    let sheets: ShellSheets
    @State private var model: ChangeTypeModel

    init(sheets: ShellSheets, target: ChangeTypeTarget) {
        self.sheets = sheets
        _model = State(initialValue: sheets.changeTypeModel(for: target))
    }

    var body: some View {
        ChangeTypeForm(model: model)
            .sheetText(model, shown: sheets.shownSheet, isSaving: model.isSaving)
    }
}

/// The layout of the Change Type sheet over its model, so a picture can draw it without a window.
struct ChangeTypeForm: View {
    @Bindable var model: ChangeTypeModel

    var body: some View {
        SheetForm(
            Text(Words.changeType.string), message: Text(Words.changeTypeMessage.string),
            content: {
                PopUp(Text(Words.type.string), selection: $model.selected, width: .full) {
                    ForEach(model.choices) { type in
                        Text(type.label).tag(type.id)
                    }
                }
                .disabled(model.isSaving)
                ForEach(model.fields) { field in
                    BoxedTextField(Text(Words.required(field.label)), text: value(of: field))
                        .disabled(model.isSaving)
                        .onSubmit { Task { await model.submit() } }
                }
                if let message = model.message {
                    Text(message).textStyle(.callout).foregroundStyle(DesignColor.destructive)
                }
            },
            foot: {
                CommandButton(.cancel) { model.cancel() }
                    .keyboardShortcut(.cancelAction)
                    .disabled(model.isSaving)
                CommandButton(.main) {
                    Task { await model.submit() }
                } label: {
                    Text(Words.changeType.string)
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!model.canSubmit)
            })
    }

    private func value(of field: RequiredField) -> Binding<String> {
        Binding(get: { model.values[field.name] ?? "" }, set: { model.values[field.name] = $0 })
    }
}
