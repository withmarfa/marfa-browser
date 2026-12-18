import BrowserCore
import BrowserDesign
import SwiftUI

/// Add Tag for the selected items: the tag picker in a small sheet, which stays open while the person chooses.
struct TagSheet: View {
    let sheets: ShellSheets
    let target: TagSheetTarget
    @State private var model: TagPickerModel?

    /// What the sheet says under the picker for `count` items: that no tag is marked, where too many are selected to
    /// read their tags, or `nil`.
    static func note(count: Int) -> String? {
        count > ShellSheets.mostItemsReadForTags ? Words.tagsNotMarked(ShellSheets.mostItemsReadForTags) : nil
    }

    var body: some View {
        TagSheetForm(model: model, count: target.ids.count, note: Self.note(count: target.ids.count)) {
            sheets.tagSheet = nil
        }
        .task {
            let picker = await sheets.tagPickerModel(for: target)
            model = picker
        }
        .onDisappear { model?.disappear() }
        .quitEndsSheet()
    }
}

/// The layout of the Add Tag sheet over its picker, so a picture can draw it without a window.
struct TagSheetForm: View {
    /// The picker, or `nil` while the items' tags are read.
    let model: TagPickerModel?
    let count: Int
    /// What the sheet says under the picker, such as that no tag is marked.
    let note: String?
    let done: @MainActor () -> Void

    var body: some View {
        SheetForm(
            Text(verbatim: Words.addTag.string), message: Text(verbatim: Words.addTagTitle(count: count)),
            content: {
                VStack(alignment: .leading, spacing: Spacing.step8) {
                    if let model {
                        TagPickerHostView(model: model, placement: .sheet)
                    } else {
                        ProgressView().frame(maxWidth: .infinity)
                    }
                    if let note {
                        Text(verbatim: note)
                            .textStyle(.callout)
                            .foregroundStyle(DesignColor.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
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
