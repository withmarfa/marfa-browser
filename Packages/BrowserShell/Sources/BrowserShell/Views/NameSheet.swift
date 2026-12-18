import BrowserCore
import BrowserDesign
import SwiftUI

/// A small sheet that asks for one line of text, a name or a web address, and for New View the view's conditions.
///
/// The sheet, its text field and its buttons are the system's, set to the design's words and sizes. It registers its
/// text with `UnsavedText` while it is open, and Escape cancels it as Cancel does.
struct NameSheet: View {
    let sheets: ShellSheets
    @State private var model: NameSheetModel
    @FocusState private var focused: Bool

    init(sheets: ShellSheets, kind: NameSheetKind) {
        self.sheets = sheets
        _model = State(initialValue: sheets.nameSheetModel(for: kind))
    }

    var body: some View {
        NameSheetForm(model: model, catalog: sheets.marfa.catalog, focused: $focused)
            .sheetText(model, shown: sheets.shownSheet, isSaving: model.isSaving)
            .onAppear { focused = true }
    }
}

/// The layout of a small sheet over its model, so a picture can draw it without a window.
struct NameSheetForm: View {
    @Bindable var model: NameSheetModel
    /// The tags and types a condition can name.
    let catalog: MarfaCatalog
    var focused: FocusState<Bool>.Binding

    var body: some View {
        SheetForm(
            Text(model.kind.title), message: model.kind.message.map { Text($0) },
            content: {
                BoxedTextField(Text(model.kind.placeholder), text: $model.text)
                    .focused(focused)
                    .disabled(model.isSaving)
                    .onSubmit { Task { await model.submit() } }
                if let conditions = Binding($model.conditions) {
                    FilterConditionsEditor(draft: conditions, catalog: catalog, placement: .sheet)
                        .disabled(model.isSaving)
                }
                if let message = model.message {
                    Text(message).textStyle(.callout).foregroundStyle(DesignColor.destructive)
                } else if let note = model.note {
                    Text(note).textStyle(.callout).foregroundStyle(DesignColor.textSecondary)
                }
            },
            foot: {
                CommandButton(.cancel) { model.cancel() }
                    .keyboardShortcut(.cancelAction)
                    .disabled(model.isSaving)
                if model.duplicate != nil {
                    CommandButton {
                        model.openDuplicate()
                    } label: {
                        Text(Words.openBookmark.string)
                    }
                    .disabled(model.isSaving)
                }
                CommandButton(.main) {
                    Task { await model.submit() }
                } label: {
                    Text(model.mainButton)
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!model.canSubmit)
            })
    }
}
