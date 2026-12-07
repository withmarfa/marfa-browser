import BrowserCore
import BrowserDesign
import SwiftUI

/// A small sheet that asks for one line of text: a tag, a name, a web address.
///
/// The sheet, its text field and its buttons are the system's, set to the design's words and sizes. It registers its
/// text with `UnsavedText` while it is open.
struct NameSheet: View {
    let shell: ShellModel
    @State private var model: NameSheetModel?
    @FocusState private var focused: Bool

    init(shell: ShellModel, kind: NameSheetKind) {
        self.shell = shell
        _model = State(initialValue: shell.nameSheetModel(for: kind))
    }

    var body: some View {
        if let model {
            NameSheetForm(model: model, suggestions: suggestions(for: model), focused: $focused)
                .onAppear {
                    model.appear()
                    focused = true
                }
                .onDisappear { model.disappear() }
        }
    }

    /// The tags in use that the text so far could mean, for a tag.
    private func suggestions(for model: NameSheetModel) -> [String] {
        guard case .addTag = model.kind else { return [] }
        let needle = model.text.lowercased()
        return shell.tags.filter { needle.isEmpty || $0.name.lowercased().contains(needle) }.prefix(8).map(\.name)
    }
}

/// The layout of a small sheet over its model, so a picture can draw it without a window.
struct NameSheetForm: View {
    @Bindable var model: NameSheetModel
    var suggestions: [String] = []
    var focused: FocusState<Bool>.Binding

    var body: some View {
        SheetForm(
            Text(model.kind.title), message: model.kind.message.map { Text($0) },
            content: {
                BoxedTextField(Text(model.kind.placeholder), text: $model.text)
                    .focused(focused)
                    .disabled(model.isSaving)
                    .onSubmit { Task { await model.submit() } }
                if let message = model.message {
                    Text(message).textStyle(.callout).foregroundStyle(DesignColor.destructive)
                }
                if !suggestions.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: Spacing.step6) {
                            ForEach(suggestions, id: \.self) { name in
                                CommandButton(.standard, isSmall: true, minimumWidth: 0) {
                                    model.text = name
                                } label: {
                                    Text(name)
                                }
                            }
                        }
                    }
                }
            },
            foot: {
                CommandButton(.cancel) { model.cancel() }
                    .keyboardShortcut(.cancelAction)
                CommandButton(.main) {
                    Task { await model.submit() }
                } label: {
                    Text(model.kind.mainButton)
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!model.canSubmit)
            })
    }
}
