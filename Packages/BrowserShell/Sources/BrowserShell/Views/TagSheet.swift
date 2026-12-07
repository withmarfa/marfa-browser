import BrowserCore
import BrowserDesign
import SwiftUI

/// Add Tag for the selected items: the tag picker in a small sheet, which stays open while the person chooses.
struct TagSheet: View {
    let shell: ShellModel
    let target: TagSheetTarget
    @State private var model: TagPickerModel?

    var body: some View {
        TagSheetForm(model: model, count: target.ids.count) { shell.tagSheet = nil }
            .task {
                let picker = await shell.tagPickerModel(for: target)
                model = picker
                await shell.refreshTags()
                picker.update(use: shell.tags)
            }
    }
}

/// The layout of the Add Tag sheet over its picker, so a picture can draw it without a window.
struct TagSheetForm: View {
    /// The picker, or `nil` while the items' tags are read.
    let model: TagPickerModel?
    let count: Int
    let done: @MainActor () -> Void

    var body: some View {
        SheetForm(
            Text(verbatim: Words.addTag), message: Text(verbatim: Words.addTagTitle(count: count)),
            content: {
                if let model {
                    TagPickerHostView(model: model)
                } else {
                    ProgressView().frame(maxWidth: .infinity)
                }
            },
            foot: {
                CommandButton(.main) {
                    done()
                } label: {
                    Text(DesignWords.done)
                }
                .keyboardShortcut(.cancelAction)
            })
    }
}
